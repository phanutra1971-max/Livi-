if not game:IsLoaded() then
	game.Loaded:Wait()
end

local env = (getgenv and getgenv()) or _G

do
	local prev = rawget(env, "UnifiedParryHub")
	if type(prev) == "table" and type(prev.Destroy) == "function" then
		pcall(prev.Destroy)
	end
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local Stats = game:GetService("Stats")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

-- ==========================================
-- CONFIG & STATE (อิงจากสคริปต์หลักของคุณ)
-- ==========================================
local DEFAULT_TOKEN = "OK"
local DEFAULT_DURATION = 0.5
local SPAM_INTERVAL = 0
local FURY_FIRST_BURST = 30
local FURY_MAX_TOTAL_COUNT = 35
local FURY_BURST_DELAY = 0.012
local FURY_SYNC_WAIT = 0.1
local FURY_STEP_DELAY = 0.1
local FURY_CATCH_RADIUS = 2
local SPAM_BURST_WINDOW = 0.125
local SPAM_ENEMY_RANGE = 35
local SPAM_BALL_RANGE = 50

local AIM_MODES = { "Camera", "Straight", "Up", "Back", "Left", "Right", "Random" }
local DEVICE_PROFILES = {
	"Default",
	"PC (Windows)",
	"Mobile (Touch)",
	"Console (Gamepad)",
	"VR",
}

local config = {
	autoParry = true,
	autoSpam = true,
	autoFury = false,
	aimModeIndex = 1,
	boostFps = false,
	parryCooldown = 0.025,
	parryAccuracy = 1.04,
	spamEnemyRange = SPAM_ENEMY_RANGE,
	spamBallRange = SPAM_BALL_RANGE,
	deviceSpoofEnabled = false,
	deviceProfileIndex = 1,
}

local state = {
	manualSpamActive = false, -- ปุ่ม SPAM แบบ Toggle เปิด/ปิดได้จริง
	triggerBotActive = false, -- ปุ่ม TI แบบ Toggle เปิด/ปิดได้จริง
	furyBurstRunning = false,
	furyHoldingForCatch = false,
	furyFiredThisCatch = false,
	lastFuryCatch = false,
	lastFuryActive = false,
	furyStartParryCount = nil,
	destroyed = false,
	lastParryClock = 0,
	lastTriggerClock = 0,
	lastFallbackBallScan = 0,
	cachedFallbackBallInst = nil,
	cachedFallbackBallPart = nil,
	parryTimestamps = {},
	parriedThisTurn = false,
	triggeredThisTurn = false,
	lastApproachSpeed = 0,
	lastVelMag = 0,
	lastVelDir = nil,
	lastDist = math.huge,
	lastBallPos = nil,
	lastBallRef = nil,
	cachedRefs = nil,
	lastRefCheck = 0,
	fpsBackup = nil,
	activeTab = "Combat",
}

local connections = {}
local function trackConn(conn)
	if conn then
		table.insert(connections, conn)
	end
	return conn
end

local function resetParryTracking()
	state.parriedThisTurn = false
	state.triggeredThisTurn = false
	state.lastApproachSpeed = 0
	state.lastVelMag = 0
	state.lastVelDir = nil
	state.lastDist = math.huge
	state.lastBallPos = nil
	state.lastParryClock = os.clock()
end

local function resetFuryCycleState()
	state.furyHoldingForCatch = false
	state.furyFiredThisCatch = false
	state.lastFuryCatch = false
	state.lastFuryActive = false
	state.furyStartParryCount = nil
end

local function isSlashesOfFuryPausingParry()
	return config.autoFury and (
		state.furyBurstRunning
		or state.furyHoldingForCatch
		or state.lastFuryActive
		or state.lastFuryCatch
	)
end

local function recordParryEvent()
	local now = os.clock()
	table.insert(state.parryTimestamps, now)
	local kept = {}
	for i = 1, #state.parryTimestamps do
		local t = state.parryTimestamps[i]
		if (now - t) <= SPAM_BURST_WINDOW then
			kept[#kept + 1] = t
		end
	end
	state.parryTimestamps = kept
end

local function hasRapidParryExchange()
	local now = os.clock()
	local count = 0
	for i = 1, #state.parryTimestamps do
		local t = state.parryTimestamps[i]
		if (now - t) <= SPAM_BURST_WINDOW then
			count += 1
			if count >= 2 then
				return true
			end
		end
	end
	return false
end

local function getAimMode()
	return AIM_MODES[config.aimModeIndex] or "Camera"
end

local function getDeviceProfileName()
	return DEVICE_PROFILES[config.deviceProfileIndex] or "Default"
end

-- ==========================================
-- DEVICE SPOOF (ปลอดภัย & ใช้งานได้จริงใน Luau)
-- ==========================================
local function getSpoofedInputFlags()
	local profile = getDeviceProfileName()
	if not config.deviceSpoofEnabled or profile == "Default" then
		local touch, kbd, mouse, gamepad, vr = false, false, false, false, false
		pcall(function() touch = UserInputService.TouchEnabled end)
		pcall(function() kbd = UserInputService.KeyboardEnabled end)
		pcall(function() mouse = UserInputService.MouseEnabled end)
		pcall(function() gamepad = UserInputService.GamepadEnabled end)
		pcall(function() vr = UserInputService.VREnabled end)
		return touch, kbd, mouse, gamepad, vr, "Mouse"
	end

	if profile == "PC (Windows)" then
		return false, true, true, false, false, "Mouse"
	elseif profile == "Mobile (Touch)" then
		return true, false, false, false, false, "Touch"
	elseif profile == "Console (Gamepad)" then
		return false, false, false, true, false, "Gamepad"
	elseif profile == "VR" then
		return false, false, false, false, true, "Mouse"
	end

	return false, true, true, false, false, "Mouse"
end

local function applyDeviceSpoof()
	local touch, kbd, mouse, gamepad, vr, inputArg = getSpoofedInputFlags()
	env.SpoofedDeviceProfile = config.deviceSpoofEnabled and getDeviceProfileName() or "Off"
	env.SpoofedInputType = inputArg

	-- พยายาม override property บน UserInputService หาก executor รองรับ
	local targets = { UserInputService }
	if cloneref then
		pcall(function()
			table.insert(targets, cloneref(UserInputService))
		end)
	end

	for _, uis in ipairs(targets) do
		pcall(function() uis.TouchEnabled = touch end)
		pcall(function() uis.KeyboardEnabled = kbd end)
		pcall(function() uis.MouseEnabled = mouse end)
		pcall(function() uis.GamepadEnabled = gamepad end)
		pcall(function() uis.VREnabled = vr end)
	end
end

-- ==========================================
-- PARRY REMOTE & CRYPTO SYSTEM (สคริปต์หลัก)
-- ==========================================
local function typeSafe(v)
	if typeof then
		local ok, t = pcall(typeof, v)
		if ok then
			return t
		end
	end
	return type(v)
end

local function isBuffer(v)
	if v == nil then
		return false
	end
	if typeSafe(v) == "buffer" then
		return true
	end
	if buffer and buffer.len then
		local ok, len = pcall(buffer.len, v)
		return ok and type(len) == "number"
	end
	return false
end

local function xorPure(a, b)
	if not (isBuffer(a) and isBuffer(b)) then
		return nil
	end
	if not (buffer and buffer.len and buffer.readu8 and buffer.create and buffer.writeu8 and bit32 and bit32.bxor) then
		return nil
	end
	local okA, lenA = pcall(buffer.len, a)
	local okB, lenB = pcall(buffer.len, b)
	if not okA or not okB or lenA ~= lenB or lenA <= 0 then
		return nil
	end
	local out = buffer.create(lenA)
	for i = 0, lenA - 1 do
		buffer.writeu8(out, i, bit32.bxor(buffer.readu8(a, i), buffer.readu8(b, i)))
	end
	return out
end

local function readBox(val)
	if type(val) ~= "table" then
		return val, nil, false
	end
	local s4 = rawget(val, 4)
	if s4 ~= nil then
		return s4, 4, true
	end
	for k, v in pairs(val) do
		if v ~= nil then
			return v, k, true
		end
	end
	return nil, 4, true
end

local function getUpvaluesSafe(fn)
	if type(fn) ~= "function" then
		return {}
	end
	if getupvalues then
		local ok, res = pcall(getupvalues, fn)
		if ok and type(res) == "table" then
			return res
		end
	end
	if debug and debug.getupvalues then
		local ok, res = pcall(debug.getupvalues, fn)
		if ok and type(res) == "table" then
			return res
		end
	end
	return {}
end

local function safeRequire(mod)
	if not mod or not mod:IsA("ModuleScript") then
		return false, "not ModuleScript"
	end
	local ok, res = pcall(require, mod)
	if ok then
		return true, res
	end
	if getthreadidentity and setthreadidentity then
		local okId, prevId = pcall(getthreadidentity)
		if okId and type(prevId) == "number" and prevId < 7 then
			pcall(setthreadidentity, 8)
			local ok2, res2 = pcall(require, mod)
			pcall(setthreadidentity, prevId)
			if ok2 then
				return true, res2
			end
			return false, tostring(res2)
		end
	end
	return false, tostring(res)
end

local function isU5Table(tbl)
	if type(tbl) ~= "table" then
		return false
	end
	local seqVal = readBox(rawget(tbl, 1))
	local k1Val = readBox(rawget(tbl, 3))
	local k2Val = readBox(rawget(tbl, 4))
	local remoteVal = readBox(rawget(tbl, 13))
	return type(seqVal) == "number"
		and type(rawget(tbl, 2)) == "function"
		and isBuffer(k1Val)
		and isBuffer(k2Val)
		and type(rawget(tbl, 5)) == "function"
		and type(rawget(tbl, 6)) == "function"
		and type(rawget(tbl, 7)) == "function"
		and type(rawget(tbl, 8)) == "function"
		and type(rawget(tbl, 9)) == "function"
		and typeSafe(remoteVal) == "Instance"
		and remoteVal:IsA("RemoteEvent")
end

local function findU5Table(u5Fn)
	if type(u5Fn) ~= "function" then
		return nil
	end
	local ups = getUpvaluesSafe(u5Fn)
	if isU5Table(ups[31]) then
		return ups[31]
	end
	for _, v in pairs(ups) do
		if isU5Table(v) then
			return v
		end
	end
	return nil
end

local function resolveRefs(force)
	local now = os.clock()
	if not force and state.cachedRefs then
		local c = state.cachedRefs
		if c.u5Tbl and c.pryMod and c.pryMod.Parent ~= nil then
			if (now - state.lastRefCheck) > 2.5 then
				state.lastRefCheck = now
				local _, seqIdx = readBox(c.boxSeq)
				local k1Buf = readBox(c.boxK1)
				local k2Buf = readBox(c.boxK2)
				if type(rawget(c.boxSeq, seqIdx or 4)) ~= "number" or not isBuffer(k1Buf) or not isBuffer(k2Buf) then
					force = true
				end
			else
				return c
			end
		else
			force = true
		end
	end

	local controllers = ReplicatedStorage:FindFirstChild("Controllers")
	local swordsCtrl = nil
	if controllers then
		for _, child in ipairs(controllers:GetChildren()) do
			if string.match(child.Name, "^SwordsController") then
				swordsCtrl = child
				break
			end
		end
	end

	local pryMod = swordsCtrl and swordsCtrl:FindFirstChild("PRY") or nil
	local birMod = swordsCtrl and swordsCtrl:FindFirstChild("BlockInputReport") or nil
	if not pryMod then
		return nil
	end

	local okReq, pryReq = safeRequire(pryMod)
	if not okReq or type(pryReq) ~= "function" then
		return nil
	end

	local topUps = getUpvaluesSafe(pryReq)
	local u5Tbl = nil

	if type(topUps[31]) == "table" and type(rawget(topUps[31], 5)) == "function" then
		u5Tbl = findU5Table(rawget(topUps[31], 5))
	end
	if not u5Tbl then
		for _, v in pairs(topUps) do
			if type(v) == "table" and type(rawget(v, 5)) == "function" then
				u5Tbl = findU5Table(rawget(v, 5))
				if u5Tbl then
					break
				end
			end
		end
	end
	if not u5Tbl then
		return nil
	end

	local refs = {
		swordsCtrl = swordsCtrl,
		pryMod = pryMod,
		birMod = birMod,
		u5Tbl = u5Tbl,
		boxSeq = rawget(u5Tbl, 1),
		xorBuf = rawget(u5Tbl, 2),
		boxK1 = rawget(u5Tbl, 3),
		boxK2 = rawget(u5Tbl, 4),
		serializeArgs = rawget(u5Tbl, 5),
		toBase32 = rawget(u5Tbl, 6),
		blake2sMac = rawget(u5Tbl, 7),
		fmtMsg = rawget(u5Tbl, 8),
		randBuf = rawget(u5Tbl, 9),
		reorder = rawget(u5Tbl, 10),
		remoteBox = rawget(u5Tbl, 13),
	}

	state.cachedRefs = refs
	state.lastRefCheck = now
	return refs
end

local function usesBall2()
	local sharedFolder = ReplicatedStorage:FindFirstChild("Shared")
	local mod = sharedFolder and sharedFolder:FindFirstChild("UseBall2") or nil
	if not mod then
		return false
	end
	local ok, res = safeRequire(mod)
	if not ok then
		return false
	end
	if type(res) == "function" then
		local okCall, flag = pcall(res)
		return okCall and flag == true
	end
	if type(res) == "boolean" then
		return res
	end
	if type(res) == "table" and type(res.Enabled) == "boolean" then
		return res.Enabled
	end
	return res == true
end

local function getMouseVec(camera)
	local ok, loc = pcall(function()
		return UserInputService:GetMouseLocation()
	end)
	if ok and loc then
		return { loc.X, loc.Y }
	end
	if camera then
		local vp = camera.ViewportSize
		return { vp.X * 0.5, vp.Y * 0.5 }
	end
	return { 0, 0 }
end

local function getMyHRP()
	local char = localPlayer.Character
	if not char then
		return nil
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hrp and hrp:IsA("BasePart") and (not hum or hum.Health > 0) then
		return hrp
	end
	return nil
end

local function getNearestAliveTargetPart()
	local myHrp = getMyHRP()
	local originPos = myHrp and myHrp.Position or (Workspace.CurrentCamera and Workspace.CurrentCamera.CFrame.Position)
	if not originPos then
		return nil
	end

	local alive = Workspace:FindFirstChild("Alive")
	if not alive then
		return nil
	end

	local nearestPart = nil
	local minDist = math.huge

	local children = alive:GetChildren()
	for i = 1, #children do
		local model = children[i]
		if model:IsA("Model") and model.Name ~= localPlayer.Name then
			local hum = model:FindFirstChildOfClass("Humanoid")
			if not hum or hum.Health > 0 then
				local part = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Head")
				if part and part:IsA("BasePart") then
					local dist = (part.Position - originPos).Magnitude
					if dist < minDist then
						minDist = dist
						nearestPart = part
					end
				end
			end
		end
	end

	return nearestPart
end

local function getDeflectedCamCFrame(baseCF)
	local mode = getAimMode()
	if mode == "Camera" then
		return baseCF
	end

	if mode == "Straight" then
		local targetPart = getNearestAliveTargetPart()
		if targetPart then
			local originPos = baseCF.Position
			local goalPos = targetPart.Position
			if (goalPos - originPos).Magnitude > 0.05 then
				return CFrame.lookAt(originPos, goalPos)
			end
		end
		return baseCF
	end

	local chosen = mode
	if chosen == "Random" then
		local pool = { "Straight", "Up", "Back", "Left", "Right" }
		chosen = pool[math.random(1, #pool)]
		if chosen == "Straight" then
			local targetPart = getNearestAliveTargetPart()
			if targetPart and (targetPart.Position - baseCF.Position).Magnitude > 0.05 then
				return CFrame.lookAt(baseCF.Position, targetPart.Position)
			end
			return baseCF
		end
	end

	local pos = baseCF.Position
	if chosen == "Up" then
		local dir = (baseCF.LookVector + Vector3.new(0, 0.72, 0)).Unit
		return CFrame.lookAt(pos, pos + dir)
	elseif chosen == "Back" then
		return baseCF * CFrame.Angles(0, math.rad(180), 0)
	elseif chosen == "Left" then
		local dir = (baseCF.LookVector - baseCF.RightVector * 0.85).Unit
		return CFrame.lookAt(pos, pos + dir)
	elseif chosen == "Right" then
		local dir = (baseCF.LookVector + baseCF.RightVector * 0.85).Unit
		return CFrame.lookAt(pos, pos + dir)
	end
	return baseCF
end

local function collectAliveTargets(camera)
	local targets = {}
	local alive = Workspace:FindFirstChild("Alive")
	if not alive or not camera then
		return targets
	end
	local children = alive:GetChildren()
	for i = 1, #children do
		local child = children[i]
		if child:IsA("Model") then
			local hrp = child:FindFirstChild("HumanoidRootPart")
			if hrp and hrp:IsA("BasePart") then
				local okSp, sp = pcall(function()
					return camera:WorldToScreenPoint(hrp.Position)
				end)
				if okSp and typeSafe(sp) == "Vector3" then
					targets[child.Name] = sp
				end
			end
		end
	end
	return targets
end

local function syncBir(refs)
	if not refs or not refs.birMod then
		return
	end
	local okReq, bir = safeRequire(refs.birMod)
	if not okReq or type(bir) ~= "table" then
		return
	end
	if rawget(bir, "_lastSentInputType") ~= nil or type(rawget(bir, "Send")) ~= "function" then
		return
	end
	local _, _, _, _, _, argName = getSpoofedInputFlags()
	if not config.deviceSpoofEnabled or getDeviceProfileName() == "Default" then
		local okIn, lastIn = pcall(function()
			return UserInputService:GetLastInputType()
		end)
		if okIn then
			if lastIn == Enum.UserInputType.Touch then
				argName = "Touch"
			elseif lastIn == Enum.UserInputType.Keyboard then
				argName = "Keyboard"
			elseif typeSafe(lastIn) == "EnumItem" and string.find(lastIn.Name, "Gamepad", 1, true) then
				argName = "Gamepad"
			end
		end
	end
	pcall(function()
		bir:Send(argName)
	end)
end

local function fireParryOnce(modeLabel, countAsParryEvent)
	if modeLabel == "PARRY" and isSlashesOfFuryPausingParry() then
		return false
	end

	local refs = resolveRefs(false) or resolveRefs(true)
	if not refs then
		return false
	end

	local _, seqIdx = readBox(refs.boxSeq)
	local k1Buf, k1Idx = readBox(refs.boxK1)
	local k2Buf, k2Idx = readBox(refs.boxK2)
	local remoteRaw = readBox(refs.remoteBox)

	if type(refs.boxSeq) ~= "table"
		or type(refs.boxK1) ~= "table"
		or type(refs.boxK2) ~= "table"
		or not isBuffer(k1Buf)
		or not isBuffer(k2Buf)
		or type(refs.xorBuf) ~= "function"
		or type(refs.serializeArgs) ~= "function"
		or type(refs.toBase32) ~= "function"
		or type(refs.blake2sMac) ~= "function"
		or type(refs.fmtMsg) ~= "function"
		or type(refs.randBuf) ~= "function"
		or typeSafe(remoteRaw) ~= "Instance"
		or not remoteRaw:IsA("RemoteEvent")
	then
		refs = resolveRefs(true)
		if not refs then
			return false
		end
		_, seqIdx = readBox(refs.boxSeq)
		k1Buf, k1Idx = readBox(refs.boxK1)
		k2Buf, k2Idx = readBox(refs.boxK2)
		remoteRaw = readBox(refs.remoteBox)
	end

	local camera = Workspace.CurrentCamera
	local rawCamCF = camera and camera.CFrame or CFrame.identity
	local camCF = getDeflectedCamCFrame(rawCamCF)
	local mouseVec = getMouseVec(camera)
	local _, _, _, _, isVR = getSpoofedInputFlags()

	local payloadArgs, payloadN
	if usesBall2() then
		local lookRayCF = camCF
		if camera then
			local ray = camera:ScreenPointToRay(mouseVec[1], mouseVec[2], 0)
			local dir = (camCF.LookVector).Unit
			lookRayCF = CFrame.lookAt(ray.Origin, ray.Origin + dir)
		end
		payloadArgs = { camCF, lookRayCF, isVR }
		payloadN = 3
	else
		payloadArgs = { DEFAULT_DURATION, camCF, collectAliveTargets(camera), mouseVec, isVR }
		payloadN = 5
	end

	local okKey, key32 = pcall(refs.xorBuf, k1Buf, k2Buf)
	if not okKey or not isBuffer(key32) then
		key32 = xorPure(k1Buf, k2Buf)
	end
	if not isBuffer(key32) then
		return false
	end

	local prevSeq = tonumber(rawget(refs.boxSeq, seqIdx or 4)) or 0
	local nextSeq = prevSeq + 1
	local ts = math.floor(Workspace:GetServerTimeNow() * 100)

	local okSer, ser = pcall(refs.serializeArgs, table.unpack(payloadArgs, 1, payloadN))
	if not okSer or type(ser) ~= "string" then
		return false
	end

	local okMsg, msg = pcall(refs.fmtMsg, nextSeq, ts, DEFAULT_TOKEN, ser)
	if not okMsg or type(msg) ~= "string" then
		return false
	end

	local okMac, digest = pcall(refs.blake2sMac, key32, msg)
	if not okMac or not isBuffer(digest) then
		return false
	end

	local okB32, mac = pcall(refs.toBase32, digest)
	if not okB32 or type(mac) ~= "string" then
		return false
	end

	local okRand, r32 = pcall(refs.randBuf, 32)
	if not okRand or not isBuffer(r32) then
		return false
	end

	local okNewK1, newK1 = pcall(refs.xorBuf, key32, r32)
	if not okNewK1 or not isBuffer(newK1) then
		newK1 = xorPure(key32, r32)
	end
	if not isBuffer(newK1) then
		return false
	end

	local headerArgs = { nextSeq, mac, ser, ts }
	local headerCount = 4
	if type(refs.reorder) == "function" then
		local okRe, r1, r2, r3, r4 = pcall(refs.reorder, nextSeq, ts, mac, ser)
		if okRe and r1 ~= nil then
			if r2 == nil then
				headerArgs = { r1 }
				headerCount = 1
			else
				local tmp = { r1, r2, r3, r4 }
				local trimmed = {}
				for i = 4, 1, -1 do
					if tmp[i] ~= nil then
						for j = 1, i do
							trimmed[j] = tmp[j]
						end
						break
					end
				end
				if #trimmed > 0 then
					headerArgs = trimmed
					headerCount = #trimmed
				end
			end
		end
	end

	local fireArgs = table.create(headerCount + payloadN)
	for i = 1, headerCount do
		fireArgs[i] = headerArgs[i]
	end
	for i = 1, payloadN do
		fireArgs[headerCount + i] = payloadArgs[i]
	end

	local fireOk = pcall(function()
		remoteRaw:FireServer(table.unpack(fireArgs, 1, headerCount + payloadN))
	end)

	if fireOk then
		rawset(refs.boxSeq, seqIdx or 4, nextSeq)
		rawset(refs.boxK1, k1Idx or 4, newK1)
		rawset(refs.boxK2, k2Idx or 4, r32)
		if countAsParryEvent ~= false then
			state.lastParryClock = os.clock()
			recordParryEvent()
		end
		syncBir(refs)
		return true
	end

	return false
end

local function getCharAttrOrValue(char, names)
	if not char then
		return nil
	end
	for _, name in ipairs(names) do
		local attr = char:GetAttribute(name)
		if attr ~= nil then
			return attr
		end
	end
	for _, name in ipairs(names) do
		local child = char:FindFirstChild(name, true)
		if child and child:IsA("ValueBase") then
			return child.Value
		end
	end
	return nil
end

local function computeRemainingFuryCount(curChar, startCount, firedCount, maxCap)
	local remainingByFired = math.max(0, maxCap - firedCount)
	if remainingByFired <= 0 then
		return 0
	end
	if startCount ~= nil and curChar then
		local curCount = tonumber(getCharAttrOrValue(curChar, { "ServerParryCount" }))
		if curCount ~= nil then
			local gained = math.max(0, curCount - startCount)
			if gained >= maxCap then
				return 0
			end
			return math.min(remainingByFired, maxCap - gained)
		end
	end
	return remainingByFired
end

local function runSlashedOfFuryBurst(customMax)
	if state.destroyed or state.furyBurstRunning then
		return
	end

	local maxCap = tonumber(customMax) or FURY_MAX_TOTAL_COUNT
	if maxCap < 1 then
		maxCap = 1
	end
	local firstBatch = math.min(FURY_FIRST_BURST, maxCap)

	state.furyBurstRunning = true
	state.furyHoldingForCatch = true
	resolveRefs(true)

	local char = localPlayer.Character
	local startCount = tonumber(getCharAttrOrValue(char, { "ServerParryCount" }))
	local firedInCycle = 0

	task.spawn(function()
		for _ = 1, firstBatch do
			if state.destroyed or not config.autoFury or firedInCycle >= maxCap then
				break
			end
			local okFire = pcall(fireParryOnce, "FURY_RUSH_25", false)
			if not okFire then
				resolveRefs(true)
				okFire = pcall(fireParryOnce, "FURY_RUSH_25", false)
			end
			if okFire then
				firedInCycle += 1
			end
			if firedInCycle >= maxCap then
				break
			end
			if FURY_BURST_DELAY and FURY_BURST_DELAY > 0 then
				task.wait(FURY_BURST_DELAY)
			end
		end

		if FURY_SYNC_WAIT and FURY_SYNC_WAIT > 0 then
			task.wait(FURY_SYNC_WAIT)
		end

		local safetyGuard = 0
		while not state.destroyed and config.autoFury and firedInCycle < maxCap and safetyGuard < (maxCap * 2) do
			safetyGuard += 1
			local curChar = localPlayer.Character
			if not curChar then
				break
			end

			local remaining = computeRemainingFuryCount(curChar, startCount, firedInCycle, maxCap)
			if remaining <= 0 then
				break
			end

			local okStep = pcall(fireParryOnce, "FURY_STEP_25", false)
			if okStep then
				firedInCycle += 1
			end

			if firedInCycle >= maxCap then
				break
			end

			local afterRemaining = computeRemainingFuryCount(localPlayer.Character, startCount, firedInCycle, maxCap)
			if afterRemaining <= 0 then
				break
			end

			if FURY_STEP_DELAY and FURY_STEP_DELAY > 0 then
				task.wait(FURY_STEP_DELAY)
			end
		end

		state.furyBurstRunning = false
		resetFuryCycleState()
		resetParryTracking()
	end)
end

local function isBallNearlyTouchingMe(myPos, ballPart)
	if not myPos or not ballPart or ballPart.Parent == nil then
		return false
	end
	local toMe = myPos - ballPart.Position
	local dist = toMe.Magnitude
	if dist <= FURY_CATCH_RADIUS then
		return true
	end
	local vel = ballPart.AssemblyLinearVelocity
	local speed = vel.Magnitude
	if speed > 1 and dist > 0.01 then
		local approach = vel.Unit:Dot(toMe.Unit)
		if approach > 0.25 then
			local nextDist = dist - (speed * approach * 0.03)
			return nextDist <= FURY_CATCH_RADIUS
		end
	end
	return false
end

local function getSlashesOfFuryState(char, myPos, ballPart)
	local abilityActive = getCharAttrOrValue(char, { "AbilityActive", "SlashesOfFuryActive", "FuryActive" }) == true
	local furyCatch = getCharAttrOrValue(char, { "FuryCatch", "SlashesOfFuryCatch", "FuryCaught", "CaughtBall" }) == true
	local serverParryCount = tonumber(getCharAttrOrValue(char, { "ServerParryCount" }))

	if furyCatch then
		state.furyHoldingForCatch = true
		return true, true
	end

	if abilityActive then
		state.furyHoldingForCatch = true
		if state.furyStartParryCount == nil and serverParryCount ~= nil then
			state.furyStartParryCount = serverParryCount
		end

		if serverParryCount ~= nil and state.furyStartParryCount ~= nil and serverParryCount > state.furyStartParryCount then
			return true, true
		end

		if isBallNearlyTouchingMe(myPos, ballPart) then
			return true, true
		end

		return true, false
	end

	if isBallNearlyTouchingMe(myPos, ballPart) then
		local ballInst = ballPart.Parent
		local targetName = ballInst and (ballInst:GetAttribute("target") or ballInst:GetAttribute("Target") or ballPart:GetAttribute("target") or ballPart:GetAttribute("Target"))
		if targetName == nil or tostring(targetName) == "" or tostring(targetName) == localPlayer.Name then
			state.furyHoldingForCatch = true
			return true, true
		end
	end

	if not state.furyBurstRunning then
		state.furyHoldingForCatch = false
	end
	state.furyStartParryCount = nil
	return false, false
end

local function extractBallPart(inst)
	if not inst then
		return nil
	end
	if inst:IsA("BasePart") then
		return inst
	elseif inst:IsA("Model") then
		return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
	end
	return nil
end

local function isPartInsideCharacter(part)
	local model = part:FindFirstAncestorOfClass("Model")
	if not model then
		return false
	end
	return model:FindFirstChildOfClass("Humanoid") ~= nil
end

local function getRealBall(myPos)
	local ballsFolder = Workspace:FindFirstChild("Balls")
	local bestFolderInst, bestFolderPart = nil, nil
	local bestFolderScore = math.huge

	if ballsFolder then
		local ballChildren = ballsFolder:GetChildren()
		for i = 1, #ballChildren do
			local inst = ballChildren[i]
			local part = extractBallPart(inst)
			if part and not part.Anchored then
				local realAttr = inst:GetAttribute("realBall")
				if realAttr == nil then
					realAttr = part:GetAttribute("realBall")
				end
				local dist = myPos and (part.Position - myPos).Magnitude or 0
				local score = dist - (realAttr == true and 1000 or 0)
				if score < bestFolderScore then
					bestFolderScore = score
					bestFolderInst = inst
					bestFolderPart = part
				end
			end
		end
	end

	if bestFolderPart then
		return bestFolderInst, bestFolderPart
	end

	local trainingFolder = Workspace:FindFirstChild("TrainingBalls")
	if trainingFolder then
		local tChildren = trainingFolder:GetChildren()
		for i = 1, #tChildren do
			local inst = tChildren[i]
			local part = extractBallPart(inst)
			if part and not part.Anchored then
				local realAttr = inst:GetAttribute("realBall")
				if realAttr == nil then
					realAttr = part:GetAttribute("realBall")
				end
				local dist = myPos and (part.Position - myPos).Magnitude or 0
				local score = dist - (realAttr == true and 1000 or 0)
				if score < bestFolderScore then
					bestFolderScore = score
					bestFolderInst = inst
					bestFolderPart = part
				end
			end
		end
		if bestFolderPart then
			return bestFolderInst, bestFolderPart
		end
	end

	if state.cachedFallbackBallPart and state.cachedFallbackBallPart.Parent ~= nil and not state.cachedFallbackBallPart.Anchored then
		return state.cachedFallbackBallInst, state.cachedFallbackBallPart
	end

	local now = os.clock()
	if (now - state.lastFallbackBallScan) < 0.25 then
		return nil, nil
	end
	state.lastFallbackBallScan = now

	local bestInst, bestPart = nil, nil
	local bestScore = math.huge

	local descendants = Workspace:GetDescendants()
	for i = 1, #descendants do
		local desc = descendants[i]
		if desc:IsA("BasePart") and not desc.Anchored and not isPartInsideCharacter(desc) and desc.Size.Magnitude <= 20 then
			local parentObj = desc.Parent
			local hasRealFlag = (desc:GetAttribute("realBall") == true) or (parentObj and parentObj:GetAttribute("realBall") == true)
			local hasTargetFlag = (desc:GetAttribute("target") ~= nil or desc:GetAttribute("Target") ~= nil)
				or (parentObj and (parentObj:GetAttribute("target") ~= nil or parentObj:GetAttribute("Target") ~= nil))

			if hasRealFlag or hasTargetFlag then
				local dist = myPos and (desc.Position - myPos).Magnitude or 0
				if dist < 160 then
					local score = dist - (hasRealFlag and 800 or 0) - (hasTargetFlag and 250 or 0)
					if score < bestScore then
						bestScore = score
						bestPart = desc
						bestInst = (parentObj and parentObj:IsA("Model") and parentObj ~= Workspace) and parentObj or desc
					end
				end
			end
		end
	end

	state.cachedFallbackBallInst = bestInst
	state.cachedFallbackBallPart = bestPart
	return bestInst, bestPart
end

local function getBallTargetName(ballInst, ballPart)
	for _, obj in ipairs({ ballInst, ballPart }) do
		if obj then
			for _, attrName in ipairs({ "target", "Target", "ballTarget" }) do
				local attrVal = obj:GetAttribute(attrName)
				if attrVal ~= nil and tostring(attrVal) ~= "" then
					return tostring(attrVal)
				end
			end
			for _, childName in ipairs({ "Target", "target", "BallTarget" }) do
				local valObj = obj:FindFirstChild(childName)
				if valObj then
					if valObj:IsA("StringValue") and valObj.Value ~= "" then
						return valObj.Value
					elseif valObj:IsA("ObjectValue") and valObj.Value then
						return valObj.Value.Name
					end
				end
			end
		end
	end
	return nil
end

local function isTargetingMe(ballInst, ballPart, ballPos, vel, myPos, isHighDrop)
	local targetName = getBallTargetName(ballInst, ballPart)
	if targetName ~= nil and targetName ~= "" then
		if targetName == localPlayer.Name then
			return true
		end
	end

	local speed = vel.Magnitude
	local toMe = myPos - ballPos
	local dist = toMe.Magnitude
	if dist <= 0.01 then
		return false
	end

	if isHighDrop then
		local horizOffset = Vector3.new(toMe.X, 0, toMe.Z).Magnitude
		return horizOffset <= 26
	end

	if speed < 3.0 then
		return false
	end

	local dot = vel.Unit:Dot(toMe.Unit)
	return dot >= 0.36
end

local function getNearestEnemyDistance(myPos)
	local alive = Workspace:FindFirstChild("Alive")
	if not alive then
		return math.huge
	end
	local minDist = math.huge
	local children = alive:GetChildren()
	for i = 1, #children do
		local model = children[i]
		if model:IsA("Model") and model.Name ~= localPlayer.Name then
			local hrp = model:FindFirstChild("HumanoidRootPart")
			local hum = model:FindFirstChildOfClass("Humanoid")
			if hrp and hrp:IsA("BasePart") and (not hum or hum.Health > 0) then
				local d = (hrp.Position - myPos).Magnitude
				if d < minDist then
					minDist = d
				end
			end
		end
	end
	return minDist
end

local function getLegacyPingMs()
	local ok, v = pcall(function()
		return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	if ok and tonumber(v) then
		return math.max(0, tonumber(v))
	end
	local pingSec = 0.05
	pcall(function()
		pingSec = localPlayer:GetNetworkPing()
	end)
	return math.max(0, (tonumber(pingSec) or 0.05) * 1000)
end

local function computeLegacyParryRadius(speed, pingMs, isHighDrop, dropSpeed, enemyDist, isCurvingToMe)
	local liveSpeed = math.max(speed, isHighDrop and (dropSpeed * 0.95) or speed)
	if liveSpeed <= 1.5 and not isHighDrop then
		return 0
	end

	local baseDiv = 2.4 + math.min(math.max(liveSpeed - 2.4, 0), 650) * 0.002 * config.parryAccuracy
	local legacyRadius = (pingMs / 10) + math.max(liveSpeed / math.max(baseDiv, 0.1), 2.4)

	if enemyDist <= 22 then
		legacyRadius += 2.2
	end
	if isHighDrop then
		legacyRadius += 3.5
	end
	if isCurvingToMe then
		legacyRadius += 2.0
	end

	return math.clamp(legacyRadius, 8.0, 66.0)
end

local function shouldRunAutoSpam(dist, effectiveSpeed, enemyDist, speedSurge)
	if not config.autoSpam then
		return false
	end
	if enemyDist > config.spamEnemyRange then
		return false
	end
	if dist > config.spamBallRange then
		return false
	end
	if effectiveSpeed < 12 then
		return false
	end
	if hasRapidParryExchange() then
		return true
	end
	if speedSurge and dist <= 22 then
		return true
	end
	if dist <= 11.5 and effectiveSpeed >= 24 then
		return true
	end
	return false
end

local function applyBoostFps(enabled)
	config.boostFps = (enabled == true)

	if config.boostFps then
		local backup = {
			lighting = {
				GlobalShadows = Lighting.GlobalShadows,
				Brightness = Lighting.Brightness,
				EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale,
				EnvironmentDiffuseScale = Lighting.EnvironmentDiffuseScale,
			},
			savedQuality = nil,
			effects = {},
			surfaces = {},
		}

		pcall(function()
			if UserSettings then
				local gs = UserSettings():GetService("UserGameSettings")
				if gs then
					backup.savedQuality = gs.SavedQualityLevel
					gs.SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel1
				end
			end
		end)

		pcall(function()
			Lighting.GlobalShadows = false
			Lighting.EnvironmentSpecularScale = 0
			Lighting.EnvironmentDiffuseScale = 0
		end)

		local desc = Workspace:GetDescendants()
		for i = 1, #desc do
			local obj = desc[i]
			if obj:IsA("ParticleEmitter") or obj:IsA("Trail") or obj:IsA("Beam") then
				local okEn, wasEn = pcall(function()
					return obj.Enabled
				end)
				if okEn then
					backup.effects[#backup.effects + 1] = { inst = obj, enabled = wasEn }
					pcall(function()
						obj.Enabled = false
					end)
				end
			elseif obj:IsA("Decal") or obj:IsA("Texture") then
				local okTr, wasTr = pcall(function()
					return obj.Transparency
				end)
				if okTr then
					backup.surfaces[#backup.surfaces + 1] = { inst = obj, transparency = wasTr }
					pcall(function()
						obj.Transparency = 1
					end)
				end
			elseif obj:IsA("Explosion") then
				pcall(function()
					obj.BlastPressure = 0
				end)
			end
		end

		state.fpsBackup = backup
	else
		local backup = state.fpsBackup
		if backup then
			if backup.lighting then
				pcall(function()
					Lighting.GlobalShadows = backup.lighting.GlobalShadows
					Lighting.Brightness = backup.lighting.Brightness
					Lighting.EnvironmentSpecularScale = backup.lighting.EnvironmentSpecularScale
					Lighting.EnvironmentDiffuseScale = backup.lighting.EnvironmentDiffuseScale
				end)
			end

			if backup.savedQuality ~= nil then
				pcall(function()
					if UserSettings then
						local gs = UserSettings():GetService("UserGameSettings")
						if gs then
							gs.SavedQualityLevel = backup.savedQuality
						end
					end
				end)
			end

			for i = 1, #backup.effects do
				local item = backup.effects[i]
				if item.inst and item.inst.Parent ~= nil then
					pcall(function()
						item.inst.Enabled = item.enabled
					end)
				end
			end

			for i = 1, #backup.surfaces do
				local item = backup.surfaces[i]
				if item.inst and item.inst.Parent ~= nil then
					pcall(function()
						item.inst.Transparency = item.transparency
					end)
				end
			end
		end
		state.fpsBackup = nil
	end
end

-- ==========================================
-- DRAG & TOGGLE BUTTONS (SPAM & TI เปิด/ปิดได้จริง)
-- ==========================================
local function applyGradient(target, c1, c2, angle)
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(c1, c2)
	grad.Rotation = angle or 90
	grad.Parent = target
	return grad
end

local function makeFrameDraggable(dragHandle, moveTarget, ignoreButtons)
	local activeInput = nil
	local dragStart = nil
	local startPos = nil
	local blocked = false

	local function isIgnored(inst)
		if not ignoreButtons then
			return false
		end
		for i = 1, #ignoreButtons do
			local b = ignoreButtons[i]
			if b and (inst == b or inst:IsDescendantOf(b)) then
				return true
			end
		end
		return false
	end

	trackConn(dragHandle.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			if isIgnored(input.Target) then
				blocked = true
				return
			end
			blocked = false
			activeInput = input
			dragStart = input.Position
			startPos = moveTarget.Position

			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
					if activeInput == input then
						activeInput = nil
					end
					blocked = false
				end
			end)
		end
	end))

	trackConn(UserInputService.InputChanged:Connect(function(input)
		if blocked or not activeInput or input ~= activeInput then
			return
		end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
			local delta = input.Position - dragStart
			moveTarget.Position = UDim2.new(
				startPos.X.Scale,
				startPos.X.Offset + delta.X,
				startPos.Y.Scale,
				startPos.Y.Offset + delta.Y
			)
		end
	end))
end

-- แก้บั๊กปุ่มกดเปิด-ปิด: แยกการลากกับการคลิกให้ชัดเจน และรับประกันว่าคลิกซ้ำจะสลับ ON/OFF ได้เสมอ
local function attachToggleButton(btn, getActiveFn, setActiveFn, labelPrefix)
	local activeInput = nil
	local pressPos = nil
	local basePos = nil
	local dragged = false
	local DRAG_THRESHOLD = 7

	local function syncVisual()
		local isOn = getActiveFn() == true
		local grad = btn:FindFirstChildOfClass("UIGradient")
		if isOn then
			btn.Text = string.format("%s: ON", labelPrefix)
			btn.BackgroundColor3 = Color3.fromRGB(28, 168, 92)
			if grad then
				grad.Color = ColorSequence.new(Color3.fromRGB(46, 208, 118), Color3.fromRGB(20, 126, 66))
			end
		else
			btn.Text = string.format("%s: OFF", labelPrefix)
			btn.BackgroundColor3 = Color3.fromRGB(178, 42, 56)
			if grad then
				grad.Color = ColorSequence.new(Color3.fromRGB(212, 58, 74), Color3.fromRGB(130, 24, 38))
			end
		end
	end

	trackConn(btn.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			activeInput = input
			pressPos = input.Position
			basePos = btn.Position
			dragged = false
		end
	end))

	trackConn(UserInputService.InputChanged:Connect(function(input)
		if not activeInput or input ~= activeInput then
			return
		end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
			local delta = input.Position - pressPos
			if delta.Magnitude >= DRAG_THRESHOLD then
				dragged = true
				btn.Position = UDim2.new(
					basePos.X.Scale,
					basePos.X.Offset + delta.X,
					basePos.Y.Scale,
					basePos.Y.Offset + delta.Y
				)
			end
		end
	end))

	trackConn(UserInputService.InputEnded:Connect(function(input)
		if activeInput and input == activeInput then
			local wasDrag = dragged
			activeInput = nil
			dragged = false
			if not wasDrag then
				setActiveFn(not getActiveFn())
				syncVisual()
			end
		end
	end))

	syncVisual()
	return syncVisual
end

for _, name in ipairs({ "UnifiedParryHubGui", "SpamSeparateGui", "TiSeparateGui", "HubToggleQuickGui" }) do
	local old = playerGui:FindFirstChild(name)
	if old then
		old:Destroy()
	end
end

local spamGui, spamBtn, syncSpamBtn = nil, nil, nil
local tiGui, tiBtn, syncTiBtn = nil, nil, nil

local function setManualSpamEnabled(v)
	state.manualSpamActive = (v == true)
	if syncSpamBtn then
		syncSpamBtn()
	end
end

local function setTriggerBotEnabled(v)
	state.triggerBotActive = (v == true)
	state.triggeredThisTurn = false
	if syncTiBtn then
		syncTiBtn()
	end
end

local function createSpamUi()
	if spamGui then
		spamGui.Enabled = true
		if syncSpamBtn then syncSpamBtn() end
		return
	end
	local sg = Instance.new("ScreenGui")
	sg.Name = "SpamSeparateGui"
	sg.ResetOnSpawn = false
	sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	sg.Parent = playerGui

	local btn = Instance.new("TextButton")
	btn.Name = "SpamToggleBtn"
	btn.Size = UDim2.fromOffset(146, 56)
	btn.Position = UDim2.new(0.14, 0, 0.44, 0)
	btn.BorderSizePixel = 0
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 14
	btn.AutoButtonColor = false
	btn.Parent = sg

	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 12)
	applyGradient(btn, Color3.fromRGB(212, 58, 74), Color3.fromRGB(130, 24, 38), 90)
	local st = Instance.new("UIStroke", btn)
	st.Color = Color3.fromRGB(130, 210, 255)
	st.Transparency = 0.45
	st.Thickness = 1.5

	spamGui = sg
	spamBtn = btn
	syncSpamBtn = attachToggleButton(btn, function()
		return state.manualSpamActive
	end, setManualSpamEnabled, "SPAM")
end

local function createTiUi()
	if tiGui then
		tiGui.Enabled = true
		if syncTiBtn then syncTiBtn() end
		return
	end
	local sg = Instance.new("ScreenGui")
	sg.Name = "TiSeparateGui"
	sg.ResetOnSpawn = false
	sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	sg.Parent = playerGui

	local btn = Instance.new("TextButton")
	btn.Name = "TiToggleBtn"
	btn.Size = UDim2.fromOffset(146, 56)
	btn.Position = UDim2.new(0.86, -146, 0.44, 0)
	btn.BorderSizePixel = 0
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 14
	btn.AutoButtonColor = false
	btn.Parent = sg

	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 12)
	applyGradient(btn, Color3.fromRGB(212, 58, 74), Color3.fromRGB(130, 24, 38), 90)
	local st = Instance.new("UIStroke", btn)
	st.Color = Color3.fromRGB(130, 210, 255)
	st.Transparency = 0.45
	st.Thickness = 1.5

	tiGui = sg
	tiBtn = btn
	syncTiBtn = attachToggleButton(btn, function()
		return state.triggerBotActive
	end, setTriggerBotEnabled, "TRIGGERBOT")
end

-- ==========================================
-- TOP-MENU HUB UI (เมนูด้านบนสลับหน้าได้)
-- ==========================================
local hubGui = Instance.new("ScreenGui")
hubGui.Name = "UnifiedParryHubGui"
hubGui.ResetOnSpawn = false
hubGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
hubGui.Parent = playerGui

local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.fromOffset(330, 326)
mainFrame.Position = UDim2.new(0.5, -165, 0.1, 0)
mainFrame.BackgroundColor3 = Color3.fromRGB(16, 19, 28)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Parent = hubGui
Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 14)
applyGradient(mainFrame, Color3.fromRGB(24, 29, 43), Color3.fromRGB(14, 17, 25), 135)

local hubStroke = Instance.new("UIStroke", mainFrame)
hubStroke.Color = Color3.fromRGB(95, 118, 168)
hubStroke.Transparency = 0.35
hubStroke.Thickness = 1.4

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.Size = UDim2.new(1, 0, 0, 36)
topBar.BackgroundColor3 = Color3.fromRGB(28, 34, 50)
topBar.BorderSizePixel = 0
topBar.Active = true
topBar.Parent = mainFrame
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 14)

local titleLbl = Instance.new("TextLabel")
titleLbl.Size = UDim2.new(1, -90, 1, 0)
titleLbl.Position = UDim2.fromOffset(14, 0)
titleLbl.BackgroundTransparency = 1
titleLbl.Text = "PARRY HUB // TOP MENU"
titleLbl.TextColor3 = Color3.fromRGB(242, 246, 255)
titleLbl.Font = Enum.Font.GothamBlack
titleLbl.TextSize = 13
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = topBar

local hideBtn = Instance.new("TextButton")
hideBtn.Size = UDim2.fromOffset(64, 24)
hideBtn.Position = UDim2.new(1, -74, 0.5, -12)
hideBtn.BackgroundColor3 = Color3.fromRGB(48, 58, 84)
hideBtn.Text = "Hide"
hideBtn.TextColor3 = Color3.fromRGB(235, 240, 255)
hideBtn.Font = Enum.Font.GothamBold
hideBtn.TextSize = 11
hideBtn.Parent = topBar
Instance.new("UICorner", hideBtn).CornerRadius = UDim.new(0, 7)

makeFrameDraggable(topBar, mainFrame, { hideBtn })

-- แถบเมนูด้านบน (Top Menu Tabs)
local topMenuBar = Instance.new("Frame")
topMenuBar.Name = "TopMenuBar"
topMenuBar.Size = UDim2.new(1, -16, 0, 30)
topMenuBar.Position = UDim2.fromOffset(8, 42)
topMenuBar.BackgroundColor3 = Color3.fromRGB(12, 15, 22)
topMenuBar.BorderSizePixel = 0
topMenuBar.Parent = mainFrame
Instance.new("UICorner", topMenuBar).CornerRadius = UDim.new(0, 9)

local menuLayout = Instance.new("UIListLayout")
menuLayout.FillDirection = Enum.FillDirection.Horizontal
menuLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
menuLayout.VerticalAlignment = Enum.VerticalAlignment.Center
menuLayout.Padding = UDim.new(0, 6)
menuLayout.Parent = topMenuBar

local pages = {}
local tabButtons = {}

local function switchMenuTab(tabName)
	state.activeTab = tabName
	for name, page in pairs(pages) do
		page.Visible = (name == tabName)
	end
	for name, btn in pairs(tabButtons) do
		local active = (name == tabName)
		btn.BackgroundColor3 = active and Color3.fromRGB(224, 48, 66) or Color3.fromRGB(28, 34, 48)
		btn.TextColor3 = active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(165, 175, 198)
	end
end

local function createTopTabButton(tabName)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(72, 22)
	btn.BackgroundColor3 = Color3.fromRGB(28, 34, 48)
	btn.Text = tabName
	btn.TextColor3 = Color3.fromRGB(165, 175, 198)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.BorderSizePixel = 0
	btn.Parent = topMenuBar
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 7)

	local page = Instance.new("ScrollingFrame")
	page.Name = tabName .. "Page"
	page.Size = UDim2.new(1, -16, 1, -82)
	page.Position = UDim2.fromOffset(8, 78)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.ScrollBarThickness = 3
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.CanvasSize = UDim2.fromOffset(0, 0)
	page.Visible = false
	page.Parent = mainFrame

	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 6)
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = page

	pages[tabName] = page
	tabButtons[tabName] = btn

	btn.MouseButton1Click:Connect(function()
		switchMenuTab(tabName)
	end)

	return page
end

local combatPage = createTopTabButton("Combat")
local parryTunePage = createTopTabButton("Parry")
local devicePage = createTopTabButton("Device")
local miscPage = createTopTabButton("Misc")

local function addActionRow(parent, text, onClick, isOnFn)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -4, 0, 30)
	btn.BorderSizePixel = 0
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 12
	btn.Parent = parent
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)

	local function refresh()
		local labelText = type(text) == "function" and text() or text
		btn.Text = labelText
		if type(isOnFn) == "function" then
			local on = isOnFn() == true
			btn.BackgroundColor3 = on and Color3.fromRGB(32, 168, 92) or Color3.fromRGB(168, 42, 56)
		else
			btn.BackgroundColor3 = Color3.fromRGB(54, 68, 102)
		end
	end

	btn.MouseButton1Click:Connect(function()
		onClick()
		refresh()
	end)

	refresh()
	return refresh
end

local function addAdjustRow(parent, getLabel, onMinus, onPlus)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -4, 0, 30)
	row.BackgroundColor3 = Color3.fromRGB(26, 31, 45)
	row.BorderSizePixel = 0
	row.Parent = parent
	Instance.new("UICorner", row).CornerRadius = UDim.new(0, 8)

	local minusBtn = Instance.new("TextButton")
	minusBtn.Size = UDim2.fromOffset(36, 24)
	minusBtn.Position = UDim2.fromOffset(4, 3)
	minusBtn.BackgroundColor3 = Color3.fromRGB(45, 54, 76)
	minusBtn.Text = "-"
	minusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	minusBtn.Font = Enum.Font.GothamBold
	minusBtn.TextSize = 14
	minusBtn.Parent = row
	Instance.new("UICorner", minusBtn).CornerRadius = UDim.new(0, 6)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -88, 1, 0)
	lbl.Position = UDim2.fromOffset(44, 0)
	lbl.BackgroundTransparency = 1
	lbl.TextColor3 = Color3.fromRGB(238, 242, 255)
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 11
	lbl.Parent = row

	local plusBtn = Instance.new("TextButton")
	plusBtn.Size = UDim2.fromOffset(36, 24)
	plusBtn.Position = UDim2.new(1, -40, 0, 3)
	plusBtn.BackgroundColor3 = Color3.fromRGB(45, 54, 76)
	plusBtn.Text = "+"
	plusBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	plusBtn.Font = Enum.Font.GothamBold
	plusBtn.TextSize = 14
	plusBtn.Parent = row
	Instance.new("UICorner", plusBtn).CornerRadius = UDim.new(0, 6)

	local function refresh()
		lbl.Text = getLabel()
	end

	minusBtn.MouseButton1Click:Connect(function()
		onMinus()
		refresh()
	end)
	plusBtn.MouseButton1Click:Connect(function()
		onPlus()
		refresh()
	end)

	refresh()
	return refresh
end

local refreshAllHubRows = {}

table.insert(refreshAllHubRows, addActionRow(combatPage, function()
	return "Auto Parry: " .. (config.autoParry and "ON" or "OFF")
end, function()
	config.autoParry = not config.autoParry
	resetParryTracking()
end, function()
	return config.autoParry
end))

table.insert(refreshAllHubRows, addActionRow(combatPage, function()
	return "Auto Spam: " .. (config.autoSpam and "ON" or "OFF")
end, function()
	config.autoSpam = not config.autoSpam
end, function()
	return config.autoSpam
end))

table.insert(refreshAllHubRows, addActionRow(combatPage, function()
	return "Slashes of Fury 25x: " .. (config.autoFury and "ON" or "OFF")
end, function()
	config.autoFury = not config.autoFury
	if not config.autoFury then
		state.furyBurstRunning = false
		resetFuryCycleState()
		resetParryTracking()
	end
end, function()
	return config.autoFury
end))

table.insert(refreshAllHubRows, addActionRow(combatPage, function()
	return "Aim / Curve: " .. getAimMode()
end, function()
	config.aimModeIndex += 1
	if config.aimModeIndex > #AIM_MODES then
		config.aimModeIndex = 1
	end
end, nil))

table.insert(refreshAllHubRows, addActionRow(combatPage, function()
	return "Toggle Floating SPAM Button"
end, function()
	createSpamUi()
	setManualSpamEnabled(not state.manualSpamActive)
end, function()
	return state.manualSpamActive
end))

table.insert(refreshAllHubRows, addActionRow(combatPage, function()
	return "Toggle Floating TI (TriggerBot) Button"
end, function()
	createTiUi()
	setTriggerBotEnabled(not state.triggerBotActive)
end, function()
	return state.triggerBotActive
end))

-- หน้า Parry Tune
table.insert(refreshAllHubRows, addAdjustRow(parryTunePage, function()
	return string.format("Accuracy: %.2f", config.parryAccuracy)
end, function()
	config.parryAccuracy = math.max(0.50, config.parryAccuracy - 0.02)
end, function()
	config.parryAccuracy = math.min(2.00, config.parryAccuracy + 0.02)
end))

table.insert(refreshAllHubRows, addAdjustRow(parryTunePage, function()
	return string.format("Cooldown: %.3fs", config.parryCooldown)
end, function()
	config.parryCooldown = math.max(0.005, config.parryCooldown - 0.005)
end, function()
	config.parryCooldown = math.min(0.250, config.parryCooldown + 0.005)
end))

table.insert(refreshAllHubRows, addAdjustRow(parryTunePage, function()
	return string.format("Spam Ball Range: %d", config.spamBallRange)
end, function()
	config.spamBallRange = math.max(15, config.spamBallRange - 5)
end, function()
	config.spamBallRange = math.min(100, config.spamBallRange + 5)
end))

table.insert(refreshAllHubRows, addAdjustRow(parryTunePage, function()
	return string.format("Spam Enemy Range: %d", config.spamEnemyRange)
end, function()
	config.spamEnemyRange = math.max(10, config.spamEnemyRange - 5)
end, function()
	config.spamEnemyRange = math.min(80, config.spamEnemyRange + 5)
end))

-- หน้า Device Spoof
table.insert(refreshAllHubRows, addActionRow(devicePage, function()
	return "Device Spoof: " .. (config.deviceSpoofEnabled and "ON" or "OFF")
end, function()
	config.deviceSpoofEnabled = not config.deviceSpoofEnabled
	applyDeviceSpoof()
end, function()
	return config.deviceSpoofEnabled
end))

table.insert(refreshAllHubRows, addActionRow(devicePage, function()
	return "Profile: " .. getDeviceProfileName()
end, function()
	config.deviceProfileIndex += 1
	if config.deviceProfileIndex > #DEVICE_PROFILES then
		config.deviceProfileIndex = 1
	end
	applyDeviceSpoof()
end, nil))

-- หน้า Misc
table.insert(refreshAllHubRows, addActionRow(miscPage, function()
	return "Boost FPS: " .. (config.boostFps and "ON" or "OFF")
end, function()
	applyBoostFps(not config.boostFps)
end, function()
	return config.boostFps
end))

table.insert(refreshAllHubRows, addActionRow(miscPage, function()
	return "Re-Resolve Parry Remote"
end, function()
	resolveRefs(true)
end, nil))

table.insert(refreshAllHubRows, addActionRow(miscPage, function()
	return "Destroy Hub"
end, function()
	if env.UnifiedParryHub and env.UnifiedParryHub.Destroy then
		env.UnifiedParryHub.Destroy()
	end
end, nil))

local quickOpenBtn = Instance.new("TextButton")
quickOpenBtn.Name = "QuickOpenHubBtn"
quickOpenBtn.Size = UDim2.fromOffset(92, 30)
quickOpenBtn.Position = UDim2.new(0.02, 0, 0.04, 0)
quickOpenBtn.BackgroundColor3 = Color3.fromRGB(26, 32, 46)
quickOpenBtn.Text = "Show Hub"
quickOpenBtn.TextColor3 = Color3.fromRGB(240, 245, 255)
quickOpenBtn.Font = Enum.Font.GothamBold
quickOpenBtn.TextSize = 11
quickOpenBtn.Visible = false
quickOpenBtn.Parent = hubGui
Instance.new("UICorner", quickOpenBtn).CornerRadius = UDim.new(0, 8)
makeFrameDraggable(quickOpenBtn, quickOpenBtn)

hideBtn.MouseButton1Click:Connect(function()
	mainFrame.Visible = false
	quickOpenBtn.Visible = true
end)

quickOpenBtn.MouseButton1Click:Connect(function()
	mainFrame.Visible = true
	quickOpenBtn.Visible = false
end)

switchMenuTab("Combat")

-- สร้างปุ่มลอย SPAM และ TI ให้พร้อมใช้งานและกดเปิด-ปิดได้ทันที
createSpamUi()
createTiUi()

-- ==========================================
-- MAIN LOOP (Auto Parry + Auto Spam + TriggerBot + Fury)
-- ==========================================
local clashSpamAcc = 0
local manualSpamAcc = 0
local wasTargeted = false
local wasFuryActiveOrRunning = false

trackConn(RunService.Heartbeat:Connect(function(dt)
	if state.destroyed then
		return
	end
	if not config.autoParry and not config.autoSpam and not config.autoFury and not state.manualSpamActive and not state.triggerBotActive and not state.furyBurstRunning and not state.furyHoldingForCatch then
		clashSpamAcc = 0
		manualSpamAcc = 0
		wasFuryActiveOrRunning = false
		return
	end

	if state.manualSpamActive then
		manualSpamAcc += dt
		if manualSpamAcc >= SPAM_INTERVAL then
			manualSpamAcc -= SPAM_INTERVAL
			if manualSpamAcc >= SPAM_INTERVAL then
				manualSpamAcc = 0
			end
			pcall(fireParryOnce, "MSPAM", false)
		end
	else
		manualSpamAcc = 0
	end

	local myHrp = getMyHRP()
	if not myHrp then
		clashSpamAcc = 0
		wasTargeted = false
		wasFuryActiveOrRunning = false
		resetFuryCycleState()
		resetParryTracking()
		return
	end

	local myPos = myHrp.Position
	local ballInst, ballPart = getRealBall(myPos)

	local furyBusyNow = false
	if config.autoFury then
		local abilityActive, furyCatch = getSlashesOfFuryState(localPlayer.Character, myPos, ballPart)

		if furyCatch then
			if not state.lastFuryCatch then
				state.furyFiredThisCatch = false
			end
			state.lastFuryCatch = true
			state.lastFuryActive = true
			state.furyHoldingForCatch = true
			clashSpamAcc = 0
			furyBusyNow = true
			wasFuryActiveOrRunning = true

			if not state.furyFiredThisCatch and not state.furyBurstRunning then
				state.furyFiredThisCatch = true
				runSlashedOfFuryBurst(FURY_MAX_TOTAL_COUNT)
			end
		else
			state.lastFuryCatch = false
		end

		if abilityActive then
			if not state.lastFuryActive then
				state.furyFiredThisCatch = false
			end
			state.lastFuryActive = true
			state.furyHoldingForCatch = true
			clashSpamAcc = 0
			furyBusyNow = true
			wasFuryActiveOrRunning = true
		elseif not state.furyBurstRunning then
			resetFuryCycleState()
		end
	else
		resetFuryCycleState()
	end

	if state.furyBurstRunning or state.furyHoldingForCatch then
		furyBusyNow = true
		wasFuryActiveOrRunning = true
	end

	if furyBusyNow or isSlashesOfFuryPausingParry() then
		return
	end

	if wasFuryActiveOrRunning then
		wasFuryActiveOrRunning = false
		wasTargeted = false
		clashSpamAcc = 0
		resetParryTracking()
	end

	if not ballPart then
		clashSpamAcc = 0
		wasTargeted = false
		state.parriedThisTurn = false
		state.triggeredThisTurn = false
		state.lastApproachSpeed = 0
		state.lastVelMag = 0
		state.lastVelDir = nil
		state.lastDist = math.huge
		state.lastBallPos = nil
		state.lastBallRef = nil
		return
	end

	if state.lastBallRef ~= ballPart then
		state.lastBallRef = ballPart
		wasTargeted = false
		state.parriedThisTurn = false
		state.triggeredThisTurn = false
		state.lastApproachSpeed = 0
		state.lastVelMag = 0
		state.lastVelDir = nil
		state.lastDist = math.huge
		state.lastBallPos = ballPart.Position
	end

	local ballPos = ballPart.Position
	local vel = ballPart.AssemblyLinearVelocity
	local speed = vel.Magnitude

	if dt > 0 and state.lastBallPos then
		local movedVec = ballPos - state.lastBallPos
		local movedDelta = movedVec.Magnitude / dt
		if speed < 2.0 and movedDelta > speed then
			if movedVec.Magnitude > 0.0001 then
				vel = movedVec.Unit * movedDelta
				speed = movedDelta
			end
		end
	end
	state.lastBallPos = ballPos

	local velDir = (speed > 0.05) and vel.Unit or nil
	local toMe = myPos - ballPos
	local dist = toMe.Magnitude
	local dirToMe = (dist > 0.001) and toMe.Unit or nil

	local dropSpeed = math.max(0, -vel.Y)
	local isHighDrop = (ballPos.Y > myPos.Y + 6.5) and (vel.Y < -5) and (dist < 45)

	local isCurvingToMe = false
	local isBackDeflectOrFake = false
	if velDir and dirToMe then
		local alignNow = velDir:Dot(dirToMe)
		if state.lastVelDir then
			local turnDot = math.clamp(state.lastVelDir:Dot(velDir), -1, 1)
			local turnAngleDeg = math.deg(math.acos(turnDot))
			if turnAngleDeg >= 52 or turnDot < 0.25 then
				isBackDeflectOrFake = true
			end
			if alignNow > 0.42 and turnAngleDeg >= 14 then
				isCurvingToMe = true
			end
		end
		if alignNow > 0.35 and speed > 10 then
			local sideSpeed = (vel - (velDir:Dot(dirToMe) * speed * dirToMe)).Magnitude
			if sideSpeed > 8 then
				isCurvingToMe = true
			end
		end
	end

	local targeted = isTargetingMe(ballInst, ballPart, ballPos, vel, myPos, isHighDrop) or isCurvingToMe
	if not targeted then
		clashSpamAcc = 0
		wasTargeted = false
		state.parriedThisTurn = false
		state.triggeredThisTurn = false
		state.lastApproachSpeed = 0
		state.lastVelMag = speed
		state.lastVelDir = velDir
		state.lastDist = dist
		return
	end

	if not wasTargeted then
		wasTargeted = true
		state.parriedThisTurn = false
		state.triggeredThisTurn = false
		state.lastApproachSpeed = 0
		state.lastDist = dist
	end

	local approachSpeed = 0
	if dist > 0.001 and speed > 0.05 then
		approachSpeed = math.max(0, vel:Dot(toMe.Unit))
	end

	local realtimeSpeed = math.max(approachSpeed, isHighDrop and (dropSpeed * 0.92) or approachSpeed)

	local speedSurge = (state.lastApproachSpeed > 4 and realtimeSpeed > state.lastApproachSpeed * 1.38 + 12)
		or (state.lastVelMag > 4 and speed > state.lastVelMag * 1.45 + 14)

	if state.parriedThisTurn and (speedSurge or isBackDeflectOrFake) and dist < 32 then
		state.parriedThisTurn = false
	end

	if state.triggerBotActive and not state.triggeredThisTurn and (realtimeSpeed > 6.5 or speed > 14) then
		if (os.clock() - state.lastTriggerClock) >= 0.032 then
			local fired = pcall(fireParryOnce, "TI", true)
			if fired then
				state.triggeredThisTurn = true
				state.parriedThisTurn = true
				state.lastTriggerClock = os.clock()
			end
		end
	end

	state.lastApproachSpeed = realtimeSpeed
	state.lastVelMag = speed
	state.lastVelDir = velDir
	state.lastDist = dist

	local pingMs = getLegacyPingMs()
	local pingSec = math.clamp(pingMs / 1000, 0.005, 0.22)
	local enemyDist = getNearestEnemyDistance(myPos)
	local legacyRadius = computeLegacyParryRadius(
		math.max(speed, realtimeSpeed),
		pingMs,
		isHighDrop,
		dropSpeed,
		enemyDist,
		isCurvingToMe
	)

	if shouldRunAutoSpam(dist, realtimeSpeed, enemyDist, speedSurge) then
		clashSpamAcc += dt
		if clashSpamAcc >= SPAM_INTERVAL then
			clashSpamAcc -= SPAM_INTERVAL
			if clashSpamAcc >= SPAM_INTERVAL then
				clashSpamAcc = 0
			end
			pcall(fireParryOnce, "SPAM", false)
		end
		return
	else
		clashSpamAcc = 0
	end

	if config.autoParry and not isSlashesOfFuryPausingParry() and not state.parriedThisTurn and legacyRadius > 0 and (speed > 2.5 or isHighDrop) then
		local leadFactor = isHighDrop and 0.96 or (isCurvingToMe and 0.92 or 0.86)
		local pingLead = math.clamp(pingSec * leadFactor, 0.004, 0.20) + math.clamp(dt, 0, 0.025)
		local predictedDist = math.max(0, dist - (realtimeSpeed * pingLead))
		local dropTrigger = isHighDrop and (dist <= math.max(legacyRadius, 15))
		local curveTrigger = isCurvingToMe and (dist <= legacyRadius * 0.96) and (approachSpeed > 6)

		if dist <= legacyRadius or predictedDist <= (legacyRadius * 0.93) or dropTrigger or curveTrigger then
			local cooldownPassed = (os.clock() - state.lastParryClock) >= config.parryCooldown
			if cooldownPassed then
				local fired = pcall(fireParryOnce, "PARRY", true)
				if fired then
					state.parriedThisTurn = true
				end
			end
		end
	end
end))

local function destroyAll()
	if state.destroyed then
		return
	end
	state.destroyed = true
	config.autoParry = false
	config.autoSpam = false
	config.autoFury = false
	state.manualSpamActive = false
	state.triggerBotActive = false
	state.furyBurstRunning = false
	resetFuryCycleState()
	if config.boostFps then
		applyBoostFps(false)
	end
	for _, conn in ipairs(connections) do
		pcall(function()
			conn:Disconnect()
		end)
	end
	table.clear(connections)
	if hubGui then hubGui:Destroy() end
	if spamGui then spamGui:Destroy() end
	if tiGui then tiGui:Destroy() end
	if rawget(env, "UnifiedParryHub") == env.UnifiedParryHub then
		rawset(env, "UnifiedParryHub", nil)
	end
end

env.UnifiedParryHub = {
	SetManualSpam = setManualSpamEnabled,
	SetTriggerBot = setTriggerBotEnabled,
	Destroy = destroyAll,
}

resolveRefs(true)
applyDeviceSpoof()
for _, fn in ipairs(refreshAllHubRows) do
	pcall(fn)
end
return env.UnifiedParryHub
