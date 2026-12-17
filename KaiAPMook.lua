local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local Stats = game:GetService("Stats")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()
local isMobile = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
local vim = Instance.new("VirtualInputManager")

-- ============================================================
-- CONFIG: EAGLE AUTO PARRY + ORIGINAL SCRIPT REMOTES & FEATURES
-- ============================================================
local ParryConfig = {
	Enabled = true,
	AutoCurveEnabled = true,
	TrainingFallbackKeypress = false,
	TrainingPerBallCooldown = 0,
	TrainingGlobalCooldown = 0,
	ParryMode = "Remote",             -- "Remote" | "Keypress" | "Both"
	Accuracy = 10,                    -- 1 - 100 (แบบ EAGLE)
	BlockKey = Enum.KeyCode.F,
	ParryMinInterval = 0,

	-- ระบบรับบอลตรงๆ และบอลพุ่งเร็วให้ไวแต่ไม่กดวืด
	DirectAimSnapDot = 0.90,
	DirectFastTriggerMult = 1.06,
	DirectMinFloor = 10.5,
	MinSafeParryDist = 28.0,
	RetryUnlockDist = 7.5,
	MaxImpactTimeSec = 0.24,

	-- ระบบแก้ตอนเผลอโดนจอแล้วบล็อกติดคูลดาวน์
	CooldownRecoverEnabled = true,
	CooldownRecoverMaxWait = 2.5,

	-- ระบบตอน "เรา" ใช้สกิล Slashes of Fury เอง
	SelfFuryAutoHitEnabled = true,
	SelfFuryContactRadius = 5,
	SelfFuryInterval = 0.05,
	SelfFuryTotalHits = 35,

	-- ระบบกันพลาดตอนตีใกล้ & สู้ลูกกลับหลัง
	CloseRangeBoostRadius = 8.0,
	CloseRangeLeadSec = 0,
	CurveSideAngle = 0.58,
	CurveLiftAngle = 0.86,
	CloseTargetSnapDist = 22,
	SnapWhenBallSpeedOver = 150,

	-- ระบบ Cooldown Protection (อิงแบบสคริปแรก + ใช้สกิลฉุกเฉินเมื่อบล็อกหมด/ติดคูลดาวน์แล้วบอลเข้า)
	CooldownProtectionEnabled = true,
	CooldownBlockThreshold = 0.40,
	PanicCloseDistance = 20.5,
	MissFollowupWindow = 0.12,
	CooldownAbilityDebounce = 0.35,
	CooldownAbilityKey = Enum.KeyCode.Q,

	-- ระบบกัน Phantom
	AntiPhantomDashEnabled = true,
	OnlyWhenPhantomInLobby = true,
	DashStuds = 4,
	MaxEngageDistance = 10,
	DashCooldown = 0,

	-- ระบบกัน Slashes of Fury ของศัตรู
	FuryTriggerEnabled = true,
	FuryTargetHitCount = 34,
	FuryMaxDistance = 20,
	FuryHitStep = 1,
	FuryHitCooldown = 0,
	FuryHoldSpeedOffset = 40,
	FuryBurstCount = 5,
	FuryBurstInterval = 0,
}

local EAGLE_COOLDOWN_ABILITIES = {
	"Raging Deflection",
	"Rapture",
	"Calming Deflection",
	"Aerodynamic Slash",
	"Fracture",
	"Death Slash",
  "Infinity",
  "Slashes of Fury",
  "Forcefield",
  "Ninja Dash",
  "Flash Counter",
  "Freeze",
  "Telekinesis",
  "Singularity",
  "Time Hole",
  "Dragon Spirit",
  "Invisibility",
  
}

local State = {
	divisorMultiplier = 1.1,
	parries = 0,
	lastParryClock = 0,
	lastParryAttemptClock = 0,
	lastTrainingFireClock = 0,
	lastCooldownAbilityClock = 0,
	waitingCooldownRecover = false,
	cooldownRecoverStarted = 0,
	tornadoTime = tick(),
	infinityActive = false,
	deathslashActive = false,
	timeholeActive = false,
	slashesoffuryActive = false,
	selfFuryContactTriggered = false,
	selfFuryBarrageActive = false,
	lerpRadians = 0,
	lastWarping = tick(),
	curving = tick(),
	lastDashTime = 0,
	lastPhantomScan = 0,
	phantomDetected = false,
	phantomPulseUntil = 0,
	phantomDashedInPulse = false,
	eagleParried = false,
	eagleTrainingParried = false,
	conn = nil,
	furyConn = nil,
	furyRemovingConn = nil,
}

local function getCharacterRoot(char)
	if not char then return nil end
	return char.PrimaryPart or char:FindFirstChild("HumanoidRootPart")
end

-- ============================================================
-- FLOATING TOGGLE BUTTON
-- ============================================================
task.spawn(function()
	local parentGui
	pcall(function()
		if gethui then
			parentGui = gethui()
		end
	end)
	if not parentGui then
		local ok = pcall(function()
			local probe = Instance.new("Folder")
			probe.Parent = CoreGui
			probe:Destroy()
		end)
		parentGui = ok and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
	end

	local oldGui = parentGui:FindFirstChild("ProParryToggleUI")
	if oldGui then
		oldGui:Destroy()
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "รักไข่APmook"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 10000
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = parentGui

	local btn = Instance.new("TextButton")
	btn.Name = "ToggleBtn"
	btn.Size = UDim2.fromOffset(58, 58)
	btn.Position = UDim2.new(0.03, 0, 0.5, 0)
	btn.AnchorPoint = Vector2.new(0, 0.5)
	btn.BackgroundColor3 = ParryConfig.Enabled and Color3.fromRGB(18, 38, 28) or Color3.fromRGB(36, 20, 24)
	btn.BackgroundTransparency = 0.65
	btn.Text = ParryConfig.Enabled and "ไข่" or "มุก"
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 15
	btn.TextColor3 = ParryConfig.Enabled and Color3.fromRGB(110, 255, 165) or Color3.fromRGB(255, 110, 130)
	btn.Active = true
	btn.Draggable = true
	btn.AutoButtonColor = true
	btn.Parent = gui

	Instance.new("UICorner", btn).CornerRadius = UDim.new(1, 0)

	local stroke = Instance.new("UIStroke")
	stroke.Color = ParryConfig.Enabled and Color3.fromRGB(110, 255, 165) or Color3.fromRGB(255, 110, 130)
	stroke.Thickness = 2.5
	stroke.Transparency = 0.65
	stroke.Parent = btn

	local function syncBtnVisual()
		if ParryConfig.Enabled then
			btn.Text = "ON"
			btn.TextColor3 = Color3.fromRGB(110, 255, 165)
			btn.BackgroundColor3 = Color3.fromRGB(18, 38, 28)
			stroke.Color = Color3.fromRGB(110, 255, 165)
		else
			btn.Text = "OFF"
			btn.TextColor3 = Color3.fromRGB(255, 110, 130)
			btn.BackgroundColor3 = Color3.fromRGB(36, 20, 24)
			stroke.Color = Color3.fromRGB(255, 110, 130)
		end
	end

	btn.MouseButton1Click:Connect(function()
		ParryConfig.Enabled = not ParryConfig.Enabled
		if not ParryConfig.Enabled then
			State.slashesoffuryActive = false
			State.selfFuryContactTriggered = false
			State.selfFuryBarrageActive = false
			State.waitingCooldownRecover = false
			State.phantomDashedInPulse = false
			State.eagleParried = false
			State.eagleTrainingParried = false
		end
		syncBtnVisual()
	end)
end)

local Alive = Workspace:FindFirstChild("Alive") or Workspace:WaitForChild("Alive")
local Runtime = Workspace:FindFirstChild("Runtime") or Workspace:WaitForChild("Runtime")

local cachedAliveTargets = {}
local lastAliveRefresh = 0

local function refreshAliveTargets()
	local now = os.clock()
	if (now - lastAliveRefresh) < 0.15 then
		return cachedAliveTargets
	end
	lastAliveRefresh = now

	local list = {}
	if Alive then
		for _, entity in ipairs(Alive:GetChildren()) do
			if entity:IsA("Model") and entity ~= LocalPlayer.Character then
				local hum = entity:FindFirstChildOfClass("Humanoid")
				if not hum or hum.Health > 0 then
					local part = entity.PrimaryPart or entity:FindFirstChild("HumanoidRootPart") or entity:FindFirstChild("Head")
					if part and part:IsA("BasePart") then
						table.insert(list, { name = entity.Name, part = part })
					end
				end
			end
		end
	end
	cachedAliveTargets = list
	return list
end

-- ============================================================
-- UNIFIED BALL 0/1 GATE
-- ============================================================
local BallGate = {}
local Fury_State = {}

local function getBallGate(ball)
	local entry = BallGate[ball]
	if not entry then
		entry = {
			flag = 0,
			lastTarget = ball and ball:GetAttribute("target") or nil,
			prevSpeed = 0,
			prevClosingSpeed = 0,
			retries = 0,
			lastTrainingParry = 0,
		}
		BallGate[ball] = entry
	end
	return entry
end

local function setBallGateLocked(ball, targetName)
	local entry = getBallGate(ball)
	entry.flag = 1
	entry.lastTarget = targetName
end

local function setBallGateReady(ball, newTarget)
	local entry = getBallGate(ball)
	entry.flag = 0
	entry.retries = 0
	entry.lastTarget = newTarget
end

local function resetAllBallGatesToReady()
	for ball, entry in pairs(BallGate) do
		entry.flag = 0
		entry.retries = 0
		if ball and ball.Parent then
			entry.lastTarget = ball:GetAttribute("target")
		end
	end
end

local function syncBallGateWithTarget(ball, currentTarget)
	local entry = getBallGate(ball)
	if entry.lastTarget ~= currentTarget then
		entry.lastTarget = currentTarget
		entry.flag = 0
		entry.retries = 0
	end
	return entry
end

local function hookBallGate(ball)
	if not ball or ball:GetAttribute("_GateHooked") then return end
	ball:SetAttribute("_GateHooked", true)

	ball:GetAttributeChangedSignal("target"):Connect(function()
		local newTarget = ball:GetAttribute("target")
		setBallGateReady(ball, newTarget)
	end)

	ball.Destroying:Connect(function()
		BallGate[ball] = nil
	end)
end

local function updateDivisor()
	State.divisorMultiplier = 0.7 + (math.clamp(ParryConfig.Accuracy, 1, 100) - 1) * (0.9 / 99)
end
updateDivisor()

-- ============================================================
-- COOLDOWN CHECK & RECOVER WATCHER
-- ============================================================
local function isBlockInCooldown()
	local threshold = tonumber(ParryConfig.CooldownBlockThreshold) or 0.40
	local ok, inCd = pcall(function()
		local hotbar = LocalPlayer:FindFirstChild("PlayerGui")
			and LocalPlayer.PlayerGui:FindFirstChild("Hotbar")
		local block = hotbar and hotbar:FindFirstChild("Block")
		local grad = block and block:FindFirstChildOfClass("UIGradient")
		if grad and typeof(grad.Offset) == "Vector2" then
			return grad.Offset.Y < threshold
		end
		return false
	end)
	return ok and inCd or false
end

local function markTouchOrBlockCooldownCheck()
	if not ParryConfig.Enabled or not ParryConfig.CooldownRecoverEnabled then
		return
	end
	if isBlockInCooldown() then
		State.waitingCooldownRecover = true
		State.cooldownRecoverStarted = os.clock()
	end
end

local function updateCooldownRecoverState()
	if not State.waitingCooldownRecover then
		return
	end
	if not ParryConfig.Enabled or not ParryConfig.CooldownRecoverEnabled then
		State.waitingCooldownRecover = false
		return
	end

	local now = os.clock()
	local maxWait = tonumber(ParryConfig.CooldownRecoverMaxWait) or 2.5
	if (now - (State.cooldownRecoverStarted or now)) > maxWait then
		State.waitingCooldownRecover = false
		resetAllBallGatesToReady()
		return
	end

	if not isBlockInCooldown() then
		State.waitingCooldownRecover = false
		State.lastParryClock = 0
		resetAllBallGatesToReady()
	end
end

UserInputService.TouchTap:Connect(function(_, gameProcessed)
	if gameProcessed then
		markTouchOrBlockCooldownCheck()
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if input.UserInputType == Enum.UserInputType.Touch then
		markTouchOrBlockCooldownCheck()
	elseif input.KeyCode == ParryConfig.BlockKey and not gameProcessed then
		markTouchOrBlockCooldownCheck()
	end
end)

-- ============================================================
-- PHANTOM SKILL SCANNER & SINGLE INSTANT DASH (4 STUDS WITHIN 10 STUDS)
-- ============================================================
local function looksLikePhantom(val)
	if type(val) ~= "string" then return false end
	return string.find(string.lower(val), "phantom", 1, true) ~= nil
end

local function triggerPhantomPulse()
	local now = os.clock()
	if now > (State.phantomPulseUntil or 0) then
		State.phantomDashedInPulse = false
	end
	State.phantomDetected = true
	State.phantomPulseUntil = now + 1.2
end

local function scanForPhantomInLobby()
	local nowClock = os.clock()
	if nowClock <= (State.phantomPulseUntil or 0) then
		State.phantomDetected = true
		return true
	elseif State.phantomDashedInPulse then
		State.phantomDashedInPulse = false
	end

	local now = tick()
	if (now - State.lastPhantomScan) < 0.25 then
		return State.phantomDetected
	end
	State.lastPhantomScan = now

	if Runtime then
		for _, obj in ipairs(Runtime:GetChildren()) do
			if obj.Name == "maxTransmission" or obj.Name == "transmissionpart" or looksLikePhantom(obj.Name) then
				State.phantomDetected = true
				return true
			end
		end
	end

	local attrKeys = { "EquippedAbility", "Ability", "ActiveAbility", "Skill", "CurrentAbility" }
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			for _, key in ipairs(attrKeys) do
				if looksLikePhantom(plr:GetAttribute(key)) then
					State.phantomDetected = true
					return true
				end
			end
			local char = plr.Character
			if char then
				for _, key in ipairs(attrKeys) do
					if looksLikePhantom(char:GetAttribute(key)) then
						State.phantomDetected = true
						return true
					end
				end
				local abilities = char:FindFirstChild("Abilities")
				if abilities then
					for _, ab in ipairs(abilities:GetChildren()) do
						if looksLikePhantom(ab.Name) then
							local enabledVal = ab:FindFirstChild("Enabled")
							if ab:GetAttribute("Active") == true or (enabledVal and enabledVal:IsA("BoolValue") and enabledVal.Value == true) or ab:GetAttribute("Equipped") == true then
								State.phantomDetected = true
								return true
							end
						end
					end
				end
			end
		end
	end

	if Alive then
		for _, entity in ipairs(Alive:GetChildren()) do
			if entity:IsA("Model") and entity ~= LocalPlayer.Character then
				for _, key in ipairs(attrKeys) do
					if looksLikePhantom(entity:GetAttribute(key)) then
						State.phantomDetected = true
						return true
					end
				end
			end
		end
	end

	State.phantomDetected = false
	return false
end

local function findNearestPhantomUser(rootPos)
	local nearestPart = nil
	local nearestDist = math.huge
	local pulseActive = os.clock() <= (State.phantomPulseUntil or 0)

	for _, item in ipairs(refreshAliveTargets()) do
		local part = item.part
		local entity = part and part.Parent
		if part and entity then
			local plr = Players:GetPlayerFromCharacter(entity)
			local abAttr = tostring(
				entity:GetAttribute("EquippedAbility")
				or entity:GetAttribute("Ability")
				or entity:GetAttribute("ActiveAbility")
				or (plr and (plr:GetAttribute("EquippedAbility") or plr:GetAttribute("Ability") or plr:GetAttribute("ActiveAbility")))
				or ""
			):lower()

			local hasPhantom = looksLikePhantom(abAttr)
			if not hasPhantom then
				local abilities = entity:FindFirstChild("Abilities")
				if abilities then
					for _, ab in ipairs(abilities:GetChildren()) do
						if looksLikePhantom(ab.Name) then
							local enabledVal = ab:FindFirstChild("Enabled")
							if ab:GetAttribute("Active") == true
								or (enabledVal and enabledVal:IsA("BoolValue") and enabledVal.Value == true)
								or ab:GetAttribute("Equipped") == true
								or pulseActive
							then
								hasPhantom = true
								break
							end
						end
					end
				end
			end

			if hasPhantom or pulseActive then
				local dist = (part.Position - rootPos).Magnitude
				if dist < nearestDist then
					nearestDist = dist
					nearestPart = part
				end
			end
		end
	end

	return nearestPart, nearestDist
end

local function runAntiPhantomCheck()
	if not ParryConfig.AntiPhantomDashEnabled or not ParryConfig.Enabled then return end
	if State.phantomDashedInPulse then return end
	if ParryConfig.OnlyWhenPhantomInLobby and not scanForPhantomInLobby() then return end

	local now = os.clock()
	if (now - State.lastDashTime) < ParryConfig.DashCooldown then return end

	local char = LocalPlayer.Character
	local root = getCharacterRoot(char)
	if not root then return end

	local targetPart, dist = findNearestPhantomUser(root.Position)
	if not targetPart then return end
	if dist <= 0.5 or dist > ParryConfig.MaxEngageDistance then return end

	local originPos = root.Position
	local delta = targetPart.Position - originPos
	if delta.Magnitude < 1e-4 then return end
	local dir = delta.Unit

	local stepDist = math.min(ParryConfig.DashStuds, dist)
	local nextPos = originPos + (dir * stepDist)
	local lookCF = CFrame.lookAt(nextPos, Vector3.new(targetPart.Position.X, nextPos.Y, targetPart.Position.Z))

	State.lastDashTime = now
	State.phantomDashedInPulse = true
	pcall(function()
		root.AssemblyLinearVelocity = Vector3.zero
		if char.PrimaryPart then
			char:PivotTo(lookCF)
		else
			root.CFrame = lookCF
		end
	end)
end

pcall(function()
	if Runtime then
		Runtime.ChildAdded:Connect(function(obj)
			if obj.Name == "maxTransmission" or obj.Name == "transmissionpart" or looksLikePhantom(obj.Name) then
				triggerPhantomPulse()
				runAntiPhantomCheck()
			end
		end)
	end

	local netFolder = ReplicatedStorage:FindFirstChild("Packages")
		and ReplicatedStorage.Packages:FindFirstChild("_Index")
		and ReplicatedStorage.Packages._Index:FindFirstChild("sleitnick_net@0.1.0")
		and ReplicatedStorage.Packages._Index["sleitnick_net@0.1.0"]:FindFirstChild("net")

	if netFolder then
		for _, child in ipairs(netFolder:GetChildren()) do
			if looksLikePhantom(child.Name) and child:IsA("RemoteEvent") then
				child.OnClientEvent:Connect(function()
					triggerPhantomPulse()
					runAntiPhantomCheck()
				end)
			end
		end
	end
end)

-- ============================================================
-- FAST PRY REMOTE SYSTEM
-- ============================================================
local PryRemote = {}
local cachedPry = nil

local function pryTypeOf(val)
	if typeof then
		local ok, t = pcall(typeof, val)
		if ok then return t end
	end
	return type(val)
end

local function pryIsBuffer(val)
	if val == nil then return false end
	if pryTypeOf(val) == "buffer" then return true end
	if buffer and buffer.len then
		local ok, len = pcall(buffer.len, val)
		return ok and type(len) == "number"
	end
	return false
end

local function pryReadBox(val)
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

local function pryGetUpvalues(fn)
	if type(fn) ~= "function" then return {} end
	if getupvalues then
		local ok, res = pcall(getupvalues, fn)
		if ok and type(res) == "table" then return res end
	end
	if debug and debug.getupvalues then
		local ok, res = pcall(debug.getupvalues, fn)
		if ok and type(res) == "table" then return res end
	end
	return {}
end

local function prySafeRequire(mod)
	if not mod or not mod:IsA("ModuleScript") then return false, nil end
	local ok, res = pcall(require, mod)
	if ok then return true, res end
	if getthreadidentity and setthreadidentity then
		local okId, oldId = pcall(getthreadidentity)
		if okId and type(oldId) == "number" and oldId < 7 then
			pcall(setthreadidentity, 8)
			local ok2, res2 = pcall(require, mod)
			pcall(setthreadidentity, oldId)
			if ok2 then return true, res2 end
		end
	end
	return false, res
end

local function pryIsU5Table(tbl)
	if type(tbl) ~= "table" then return false end
	local seq = pryReadBox(rawget(tbl, 1))
	local k1 = pryReadBox(rawget(tbl, 3))
	local k2 = pryReadBox(rawget(tbl, 4))
	local rem = pryReadBox(rawget(tbl, 13))
	return type(seq) == "number"
		and type(rawget(tbl, 2)) == "function"
		and pryIsBuffer(k1)
		and pryIsBuffer(k2)
		and type(rawget(tbl, 5)) == "function"
		and type(rawget(tbl, 6)) == "function"
		and type(rawget(tbl, 7)) == "function"
		and type(rawget(tbl, 8)) == "function"
		and type(rawget(tbl, 9)) == "function"
		and pryTypeOf(rem) == "Instance"
		and rem:IsA("RemoteEvent")
end

local function pryFindU5(u5Fn)
	if type(u5Fn) ~= "function" then return nil end
	local ups = pryGetUpvalues(u5Fn)
	if pryIsU5Table(ups[31]) then return ups[31] end
	for _, v in pairs(ups) do
		if pryIsU5Table(v) then return v end
	end
	return nil
end

local function pryFindTop(pryReq)
	if type(pryReq) ~= "function" then return nil, nil end
	local ups = pryGetUpvalues(pryReq)
	local primary = ups[31]
	if type(primary) == "table" and type(rawget(primary, 5)) == "function" then
		local u5 = pryFindU5(rawget(primary, 5))
		if u5 then return primary, u5 end
	end
	for _, v in pairs(ups) do
		if type(v) == "table" and type(rawget(v, 5)) == "function" then
			local u5 = pryFindU5(rawget(v, 5))
			if u5 then return v, u5 end
		end
	end
	return nil, nil
end

function PryRemote.resolve(force)
	if not force and cachedPry and cachedPry.u5 and cachedPry.pryMod and cachedPry.pryMod.Parent ~= nil then
		return cachedPry
	end

	local controllers = ReplicatedStorage:FindFirstChild("Controllers")
	local swordsController = nil
	if controllers then
		for _, child in ipairs(controllers:GetChildren()) do
			if string.match(child.Name, "^SwordsController") then
				swordsController = child
				break
			end
		end
	end

	local pryMod = swordsController and swordsController:FindFirstChild("PRY")
	local birMod = swordsController and swordsController:FindFirstChild("BlockInputReport")
	if not pryMod or not pryMod:IsA("ModuleScript") then
		return nil
	end

	local okReq, pryReq = prySafeRequire(pryMod)
	if not okReq or type(pryReq) ~= "function" then
		return nil
	end

	local _, u5 = pryFindTop(pryReq)
	if not u5 then
		return nil
	end

	cachedPry = {
		pryMod = pryMod,
		birMod = birMod,
		u5 = u5,
		boxSeq = rawget(u5, 1),
		xorBuf = rawget(u5, 2),
		boxK1 = rawget(u5, 3),
		boxK2 = rawget(u5, 4),
		serializeArgs = rawget(u5, 5),
		toBase32 = rawget(u5, 6),
		blake2sMac = rawget(u5, 7),
		fmtMsg = rawget(u5, 8),
		randBuf = rawget(u5, 9),
		reorder = rawget(u5, 10),
		remoteBox = rawget(u5, 13),
	}
	return cachedPry
end

local cachedBall2Flag = nil
local lastBall2Check = 0

local function pryUsesBall2()
	local now = os.clock()
	if cachedBall2Flag ~= nil and (now - lastBall2Check) < 2.0 then
		return cachedBall2Flag
	end
	lastBall2Check = now

	local sharedFolder = ReplicatedStorage:FindFirstChild("Shared")
	local mod = sharedFolder and sharedFolder:FindFirstChild("UseBall2")
	if not mod then
		cachedBall2Flag = false
		return false
	end
	local ok, res = prySafeRequire(mod)
	if not ok then
		cachedBall2Flag = false
		return false
	end
	if type(res) == "function" then
		local okC, flag = pcall(res)
		cachedBall2Flag = okC and flag == true
	elseif type(res) == "boolean" then
		cachedBall2Flag = res
	elseif type(res) == "table" and type(res.Enabled) == "boolean" then
		cachedBall2Flag = res.Enabled
	else
		cachedBall2Flag = res == true
	end
	return cachedBall2Flag
end

local function prySyncInputReport(birMod)
	if not birMod then return end
	local ok, bir = prySafeRequire(birMod)
	if not ok or type(bir) ~= "table" then return end
	if rawget(bir, "_lastSentInputType") ~= nil then return end
	if type(rawget(bir, "Send")) ~= "function" then return end

	local arg = isMobile and "Touch" or "Mouse"
	if type(rawget(bir, "GetLastInputTypeName")) == "function" then
		local okN, name = pcall(bir.GetLastInputTypeName, bir)
		if okN and type(name) == "string" and #name > 0 then
			arg = name
		end
	end

	pcall(function() bir:Send(arg) end)
end

local function pryPackHeader(reorderFn, nextSeq, ts, mac, ser)
	if type(reorderFn) == "function" then
		local packed = table.pack(pcall(reorderFn, nextSeq, ts, mac, ser))
		if packed[1] == true then
			local total = (packed.n or #packed) - 1
			local trimmed = 0
			for i = total, 1, -1 do
				if packed[i + 1] ~= nil then
					trimmed = i
					break
				end
			end
			if trimmed > 0 then
				local out = table.create(trimmed)
				for i = 1, trimmed do
					out[i] = packed[i + 1]
				end
				return out, trimmed
			end
		end
	end
	return { nextSeq, mac, ser, ts }, 4
end

function PryRemote.fire(curveCF)
	local refs = PryRemote.resolve(false)
	if not refs then return false end

	local _, seqIdx = pryReadBox(refs.boxSeq)
	local k1Buf, k1Idx = pryReadBox(refs.boxK1)
	local k2Buf, k2Idx = pryReadBox(refs.boxK2)
	local remoteRaw = pryReadBox(refs.remoteBox)

	if type(refs.boxSeq) ~= "table"
		or type(refs.boxK1) ~= "table"
		or type(refs.boxK2) ~= "table"
		or not pryIsBuffer(k1Buf)
		or not pryIsBuffer(k2Buf)
		or type(refs.xorBuf) ~= "function"
		or type(refs.serializeArgs) ~= "function"
		or type(refs.toBase32) ~= "function"
		or type(refs.blake2sMac) ~= "function"
		or type(refs.fmtMsg) ~= "function"
		or type(refs.randBuf) ~= "function"
		or pryTypeOf(remoteRaw) ~= "Instance"
		or not remoteRaw:IsA("RemoteEvent")
	then
		refs = PryRemote.resolve(true)
		if not refs then return false end
		_, seqIdx = pryReadBox(refs.boxSeq)
		k1Buf, k1Idx = pryReadBox(refs.boxK1)
		k2Buf, k2Idx = pryReadBox(refs.boxK2)
		remoteRaw = pryReadBox(refs.remoteBox)
		if not pryIsBuffer(k1Buf) or not pryIsBuffer(k2Buf) or not (pryTypeOf(remoteRaw) == "Instance" and remoteRaw:IsA("RemoteEvent")) then
			return false
		end
	end

	local cam = Workspace.CurrentCamera
	local camCF = curveCF or (cam and cam.CFrame) or CFrame.identity

	local mouseVec
	if isMobile then
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		mouseVec = { vp.X * 0.5, vp.Y * 0.5 }
	else
		local loc = UserInputService:GetMouseLocation()
		mouseVec = { loc.X, loc.Y }
	end

	local payloadArgs, payloadN
	if pryUsesBall2() then
		local lookRayCF = camCF
		if cam then
			local ray = cam:ScreenPointToRay(mouseVec[1], mouseVec[2], 0)
			lookRayCF = CFrame.lookAt(ray.Origin, ray.Origin + ray.Direction)
		end
		payloadArgs = { camCF, lookRayCF, false }
		payloadN = 3
	else
		local targets = {}
		local targetList = refreshAliveTargets()
		for i = 1, #targetList do
			local item = targetList[i]
			if item.part and item.part.Parent then
				targets[item.name] = item.part.Position
			end
		end
		payloadArgs = { 0.5, camCF, targets, mouseVec, false }
		payloadN = 5
	end

	local key32 = refs.xorBuf(k1Buf, k2Buf)
	if not pryIsBuffer(key32) then return false end

	local prevSeq = tonumber(rawget(refs.boxSeq, seqIdx or 4)) or 0
	local nextSeq = prevSeq + 1
	local ts = math.floor(Workspace:GetServerTimeNow() * 100)

	local ser = refs.serializeArgs(table.unpack(payloadArgs, 1, payloadN))
	if type(ser) ~= "string" then return false end

	local msg = refs.fmtMsg(nextSeq, ts, "OK", ser)
	if type(msg) ~= "string" then return false end

	local digest32 = refs.blake2sMac(key32, msg)
	if not pryIsBuffer(digest32) then return false end

	local mac = refs.toBase32(digest32)
	if type(mac) ~= "string" then return false end

	local r32 = refs.randBuf(32)
	if not pryIsBuffer(r32) then return false end

	local newK1 = refs.xorBuf(key32, r32)
	if not pryIsBuffer(newK1) then return false end

	local headerArgs, headerCount = pryPackHeader(refs.reorder, nextSeq, ts, mac, ser)
	local totalCount = headerCount + payloadN
	local fireArgs = table.create(totalCount)
	for i = 1, headerCount do
		fireArgs[i] = headerArgs[i]
	end
	for i = 1, payloadN do
		fireArgs[headerCount + i] = payloadArgs[i]
	end

	remoteRaw:FireServer(table.unpack(fireArgs, 1, totalCount))

	rawset(refs.boxSeq, seqIdx or 4, nextSeq)
	rawset(refs.boxK1, k1Idx or 4, newK1)
	rawset(refs.boxK2, k2Idx or 4, r32)
	prySyncInputReport(refs.birMod)
	return true
end

task.spawn(function()
	PryRemote.resolve(true)
end)

-- ============================================================
-- BALL & TRAINING & CURVE SYSTEM (EAGLE + CURVE LOCK)
-- ============================================================
local function getBallVelocityAndSpeed(ball)
	local zoomies = ball:FindFirstChild("zoomies")
	if zoomies and typeof(zoomies.VectorVelocity) == "Vector3" then
		local v = zoomies.VectorVelocity
		return v, v.Magnitude
	end
	if ball:IsA("BasePart") then
		local v = ball.AssemblyLinearVelocity
		return v, v.Magnitude
	end
	return Vector3.zero, 0
end

local function getAllRealBalls()
	local list = {}
	local balls = Workspace:FindFirstChild("Balls")
	if not balls then return list end
	for _, ball in ipairs(balls:GetChildren()) do
		if ball:GetAttribute("realBall") then
			ball.CanCollide = false
			table.insert(list, ball)
		end
	end
	return list
end

local function getOneRealBall()
	local balls = Workspace:FindFirstChild("Balls")
	if not balls then return nil end
	for _, ball in ipairs(balls:GetChildren()) do
		if ball:GetAttribute("realBall") then
			ball.CanCollide = false
			return ball
		end
	end
	return nil
end

local function findTrainingBall()
	local trainingFolder = Workspace:FindFirstChild("TrainingBalls")
	if not trainingFolder then return nil end

	for _, inst in ipairs(trainingFolder:GetChildren()) do
		if inst:IsA("BasePart") and inst:GetAttribute("realBall") then
			inst.CanCollide = false
			return inst
		end
	end
	return nil
end

local baitPattern = { true, true, false, true, false }
local baitStepIndex = 0
local baitSide = 1

local function getBestTargetInfo(cam, rootPos)
	local bestPart = nil
	local bestScore = math.huge
	local nearestDist = math.huge
	local nearestPart = nil
	local mouseLoc = (not isMobile) and UserInputService:GetMouseLocation() or nil
	local screenCenter = cam and Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y * 0.5) or Vector2.zero

	for _, item in ipairs(refreshAliveTargets()) do
		local part = item.part
		if part and part.Parent then
			local worldDist = (part.Position - rootPos).Magnitude
			if worldDist < nearestDist then
				nearestDist = worldDist
				nearestPart = part
			end

			if worldDist <= 280 then
				local score = worldDist
				if cam then
					local sp, onScreen = cam:WorldToScreenPoint(part.Position)
					if onScreen and sp.Z > 0 then
						local refPos = mouseLoc or screenCenter
						local pixelDist = (Vector2.new(sp.X, sp.Y) - refPos).Magnitude
						score = worldDist * 0.6 + (pixelDist * 0.08)
					else
						score = worldDist * 1.4
					end
				end
				if score < bestScore then
					bestScore = score
					bestPart = part
				end
			end
		end
	end

	if nearestPart and nearestDist <= (ParryConfig.CloseTargetSnapDist or 22) then
		local vel = nearestPart.AssemblyLinearVelocity
		local flatVel = Vector3.new(vel.X, 0, vel.Z)
		local leadTime = math.clamp(nearestDist / 180, 0.01, 0.12)
		return nearestPart.Position + (flatVel * leadTime), nearestDist, true, true
	end

	if bestPart then
		local vel = bestPart.AssemblyLinearVelocity
		local flatVel = Vector3.new(vel.X, 0, vel.Z)
		local dist = (bestPart.Position - rootPos).Magnitude
		local leadTime = math.clamp(dist / 170, 0.02, 0.2)
		return bestPart.Position + (flatVel * leadTime), dist, true, false
	end

	local fallbackPos = rootPos + ((cam and cam.CFrame.LookVector) or Vector3.zAxis) * 100
	return fallbackPos, (fallbackPos - rootPos).Magnitude, false, false
end

local function computeCurveCFrame(activeBallSpeed)
	local cam = Workspace.CurrentCamera
	local root = getCharacterRoot(LocalPlayer.Character)
	local rootPos = root and root.Position or (cam and cam.CFrame.Position) or Vector3.zero
	local originPos = rootPos

	local targetPos, targetDist, hasTarget, isCloseSnap = getBestTargetInfo(cam, rootPos)

	local aimDir = targetPos - originPos
	if aimDir.Magnitude < 1e-3 then
		aimDir = (root and root.CFrame.LookVector) or (cam and cam.CFrame.LookVector) or Vector3.zAxis
	else
		aimDir = aimDir.Unit
	end

	if not ParryConfig.AutoCurveEnabled then
		return CFrame.lookAt(originPos, originPos + aimDir * 140)
	end

	local ballSpeed = tonumber(activeBallSpeed) or 0

	if isCloseSnap or ballSpeed >= ParryConfig.SnapWhenBallSpeedOver then
		local snapDist = math.clamp(targetDist + 15, 30, 220)
		return CFrame.lookAt(originPos, originPos + aimDir * snapDist)
	end

	baitStepIndex += 1
	if baitStepIndex > #baitPattern then
		baitStepIndex = 1
	end
	local shouldCurve = baitPattern[baitStepIndex]

	if not shouldCurve then
		local straightDist = math.clamp(targetDist + 20, 45, 220)
		return CFrame.lookAt(originPos, originPos + aimDir * straightDist)
	end

	local flatDir = Vector3.new(aimDir.X, 0, aimDir.Z)
	if flatDir.Magnitude < 1e-3 then
		flatDir = (root and Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)) or Vector3.zAxis
	end
	flatDir = flatDir.Unit

	local rightVec = Vector3.yAxis:Cross(flatDir)
	if rightVec.Magnitude < 1e-3 then
		rightVec = Vector3.xAxis
	else
		rightVec = rightVec.Unit
	end

	local sideSign = baitSide
	baitSide = -baitSide

	local sideMag = math.clamp(ParryConfig.CurveSideAngle + (ballSpeed / 340), 0.30, 0.85)
	local liftMag = hasTarget and ParryConfig.CurveLiftAngle or (ParryConfig.CurveLiftAngle * 0.6)

	local curvedDir = (flatDir + (rightVec * (sideMag * sideSign)) + Vector3.new(0, liftMag, 0)).Unit
	return CFrame.lookAt(originPos, originPos + curvedDir * 140)
end

-- ============================================================
-- EAGLE PARRY RANGE, CURVE DETECTION & COOLDOWN PROTECTION
-- ============================================================
local function getPingMs()
	local ping = 50
	pcall(function()
		ping = tonumber(Stats.Network.ServerStatsItem["Data Ping"]:GetValue()) or 50
	end)
	return ping
end

local function computeEagleParryAccuracy(speed, minFloor)
	local ping = getPingMs() / 10
	local pingThreshold = math.clamp(ping / 10, 5, 17)
	local cappedSpeedDiff = math.min(math.max(speed - 9.5, 0), 650)
	local speedDivisor = (2.4 + cappedSpeedDiff * 0.002) * State.divisorMultiplier
	local floorVal = math.max(tonumber(minFloor) or 9.5, 9.5)
	return pingThreshold + math.max(speed / speedDivisor, floorVal)
end

local function isEagleBallCurved(ball, rootPos)
	if not ball then return false end
	local zoomies = ball:FindFirstChild("zoomies")
	if not zoomies then return false end

	local velocity = zoomies.VectorVelocity
	local speed = velocity.Magnitude
	if speed < 1 then return false end

	local ballDir = velocity.Unit
	if not rootPos then return false end

	local direction = (rootPos - ball.Position).Unit
	local dot = direction:Dot(ballDir)
	local ping = getPingMs() / 1000
	local distance = (rootPos - ball.Position).Magnitude
	local reachTime = (distance / speed) - ping
	local dotThreshold = math.clamp(0.55 - (ping * 0.75), -1, 0.45)
	local speedThreshold = math.min(speed / 100, 45)
	local ballDistanceThreshold = 15 - math.min(distance / 1000, 15) + speedThreshold
	local clampedDot = math.clamp(dot, -1, 1)
	local radians = math.asin(clampedDot)

	State.lerpRadians = State.lerpRadians + (radians - State.lerpRadians) * 0.85
	if State.lerpRadians < 0.016 then
		State.lastWarping = tick()
	end
	if distance < (ballDistanceThreshold * 0.85) then
		return false
	end
	if (tick() - State.lastWarping) < (reachTime / 1.4) then
		return true
	end
	if (tick() - State.curving) < (reachTime / 1.1) then
		return true
	end
	return dot < dotThreshold
end

local function fireEmergencyAbility()
	local now = os.clock()
	if (now - (State.lastCooldownAbilityClock or 0)) < (tonumber(ParryConfig.CooldownAbilityDebounce) or 0.35) then
		return false
	end
	State.lastCooldownAbilityClock = now

	local used = false
	pcall(function()
		local remotes = ReplicatedStorage:FindFirstChild("Remotes")
		local abRemote = remotes and remotes:FindFirstChild("AbilityButtonPress")
		if abRemote then
			if abRemote:IsA("RemoteEvent") then
				abRemote:FireServer()
				used = true
			elseif abRemote:IsA("BindableEvent") then
				abRemote:Fire()
				used = true
			end
		end
	end)

	if not used then
		pcall(function()
			local key = ParryConfig.CooldownAbilityKey or Enum.KeyCode.Q
			vim:SendKeyEvent(true, key, false, game)
			task.delay(0.02, function()
				pcall(function()
					vim:SendKeyEvent(false, key, false, game)
				end)
			end)
			used = true
		end)
	end

	return used
end

local function hasEagleAbilityReady()
	local ok, ready = pcall(function()
		local hotbar = LocalPlayer:FindFirstChild("PlayerGui")
			and LocalPlayer.PlayerGui:FindFirstChild("Hotbar")
		local abilitySlot = hotbar and hotbar:FindFirstChild("Ability")
		local grad = abilitySlot and abilitySlot:FindFirstChildOfClass("UIGradient")
		if not grad or grad.Offset.Y ~= 0.5 then
			return false
		end

		local char = LocalPlayer.Character
		local abilities = char and char:FindFirstChild("Abilities")
		if not abilities then
			return true
		end

		for _, name in ipairs(EAGLE_COOLDOWN_ABILITIES) do
			local ab = abilities:FindFirstChild(name)
			if ab and ab.Enabled then
				return true
			end
		end
		return false
	end)
	return ok and ready or false
end

local function runCooldownProtection(ball, distance, parryAccuracy)
	if not ParryConfig.Enabled or not ParryConfig.CooldownProtectionEnabled then
		return false
	end
	if not ball or ball:GetAttribute("target") ~= LocalPlayer.Name then
		return false
	end

	local effectiveRange = math.max(tonumber(parryAccuracy) or 0, tonumber(ParryConfig.PanicCloseDistance) or 20.5)
	if distance > effectiveRange then
		return false
	end

	-- แบบสคริปแรก: ถ้าสกิลที่รองรับพร้อมใช้งาน (UIGradient.Offset.Y == 0.5) ให้กดใช้สกิล
	if hasEagleAbilityReady() then
		State.eagleParried = true
		local fired = fireEmergencyAbility()
		if fired then
			local abilities = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("Abilities")
			local dsEnabled = abilities and abilities:FindFirstChild("Death Slash") and abilities["Death Slash"].Enabled
			if dsEnabled then
				task.delay(2.432, function()
					local dsRemote = ReplicatedStorage:FindFirstChild("Remotes")
						and ReplicatedStorage.Remotes:FindFirstChild("DeathSlashShootActivation")
					if dsRemote then
						pcall(function()
							dsRemote:FireServer(true)
						end)
					end
				end)
			end
			return true
		end
	end

	-- เงื่อนไขเพิ่มเติมที่ขอ: เฉพาะตอนที่บล็อกหมด/โล่ขาวติดคูลดาวน์ แล้วบอลเข้ามาในระยะ parry ให้กดใช้สกิลอะไรก็ได้ไป 1 ครั้ง
	if isBlockInCooldown() then
		return fireEmergencyAbility()
	end

	return false
end

local function pressKeyFallback()
	if isMobile then
		local cam = Workspace.CurrentCamera
		local vp = cam and cam.ViewportSize
		if vp then
			vim:SendTouchEvent(10, 0, vp.X * 0.5, vp.Y * 0.5)
			vim:SendTouchEvent(10, 2, vp.X * 0.5, vp.Y * 0.5)
			return true
		end
	end
	vim:SendKeyEvent(true, ParryConfig.BlockKey, false, game)
	vim:SendKeyEvent(false, ParryConfig.BlockKey, false, game)
	return true
end

local function fireParryAction(customCF, ballSpeed)
	local now = os.clock()
	local minGap = tonumber(ParryConfig.ParryMinInterval) or 0
	if minGap > 0 and (now - (State.lastParryClock or 0)) < minGap then
		return false
	end

	State.lastParryClock = now
	State.lastParryAttemptClock = now

	local curveCF = customCF or computeCurveCFrame(ballSpeed or 0)
	local mode = ParryConfig.ParryMode
	local fired = false

	if mode == "Remote" or mode == "Both" then
		fired = PryRemote.fire(curveCF) or fired
	end
	if mode == "Keypress" or mode == "Both" then
		fired = pressKeyFallback() or fired
	end
	if not fired and mode == "Remote" then
		fired = pressKeyFallback()
	end

	return fired
end

-- ============================================================
-- SELF SLASHES OF FURY
-- ============================================================
local function stopSelfFuryState()
	State.slashesoffuryActive = false
	State.selfFuryContactTriggered = false
	State.selfFuryBarrageActive = false
end

local function isSelfFuryStillActive()
	if not ParryConfig.Enabled or not ParryConfig.SelfFuryAutoHitEnabled then
		return false
	end
	if not State.slashesoffuryActive then
		return false
	end
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not hum or hum.Health <= 0 then
		return false
	end
	if char:GetAttribute("AbilityActive") == false then
		return false
	end
	return true
end

local function startSelfFuryBarrage35()
	if State.selfFuryBarrageActive or State.selfFuryContactTriggered then
		return
	end
	if not isSelfFuryStillActive() then
		return
	end

	State.selfFuryContactTriggered = true
	State.selfFuryBarrageActive = true

	task.spawn(function()
		local totalHits = math.max(1, tonumber(ParryConfig.SelfFuryTotalHits) or 35)
		local interval = math.max(0.01, tonumber(ParryConfig.SelfFuryInterval) or 0.05)

		for i = 1, totalHits do
			if not isSelfFuryStillActive() then
				break
			end

			pcall(fireParryAction, computeCurveCFrame(0), 0)

			if i < totalHits then
				local elapsed = 0
				while elapsed < interval do
					if not isSelfFuryStillActive() then
						break
					end
					local step = math.min(0.01, interval - elapsed)
					task.wait(step)
					elapsed += step
				end

				if not isSelfFuryStillActive() then
					break
				end
			end
		end

		State.selfFuryBarrageActive = false
	end)
-- ============================================================
-- IMPROVED SELF SLASHES OF FURY (แม่นยำและหยุดไวเมื่อสกิลหมด)
-- ============================================================
local function stopSelfFuryState()
	State.slashesoffuryActive = false
	State.selfFuryContactTriggered = false
	State.selfFuryBarrageActive = false
end

local function hasSlashesOfFuryEquipped(char)
	if not char then return false end
	if isSlashesOfFury(LocalPlayer, char) then
		return true
	end
	local abilities = char:FindFirstChild("Abilities")
	if abilities then
		for _, child in ipairs(abilities:GetChildren()) do
			local nameLower = tostring(child.Name):lower()
			if nameLower:find("slashes of fury", 1, true)
				or nameLower:find("slashes_of_fury", 1, true)
				or nameLower:find("slashesoffury", 1, true)
			then
				return true
			end
		end
	end
	return false
end

local function isSelfFuryStillActive()
	if not ParryConfig.Enabled or not ParryConfig.SelfFuryAutoHitEnabled then
		return false
	end
	if not State.slashesoffuryActive then
		return false
	end

	local char = LocalPlayer.Character
	local root = getCharacterRoot(char)
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not char.Parent or not root or not hum or hum.Health <= 0 then
		return false
	end

	-- ถ้า AbilityActive ถูกตั้งเป็น false ชัดเจน แปลว่าสกิลจบแล้ว
	if char:GetAttribute("AbilityActive") == false then
		return false
	end

	-- หากสกิลไม่อยู่ในตัวละครแล้ว ให้หยุดทันทีกันกดวืด
	if not hasSlashesOfFuryEquipped(char) then
		return false
	end

	return true
end

local function hasAnyBallNearby(root, maxRadius)
	if not root then return false end
	local balls = getAllRealBalls()
	local tBall = findTrainingBall()
	if tBall then
		table.insert(balls, tBall)
	end

	for _, ball in ipairs(balls) do
		if ball and ball.Parent then
			local _, speed = getBallVelocityAndSpeed(ball)
			local dist = (root.Position - ball.Position).Magnitude
			-- เผื่อระยะตามความเร็วบอลเล็กน้อย เพื่อไม่ตีลมตอนบอลอยู่ไกลเกินไป
			local dynamicRadius = math.max(maxRadius, math.min(speed * 0.08, maxRadius + 14))
			if dist <= dynamicRadius then
				return true
			end
		end
	end
	return false
end

local function startSelfFuryBarrage35()
	if State.selfFuryBarrageActive or State.selfFuryContactTriggered then
		return
	end
	if not isSelfFuryStillActive() then
		stopSelfFuryState()
		return
	end

	State.selfFuryContactTriggered = true
	State.selfFuryBarrageActive = true

	task.spawn(function()
		local totalHits = math.max(1, math.floor(tonumber(ParryConfig.SelfFuryTotalHits) or 35))
		local interval = math.max(0.01, tonumber(ParryConfig.SelfFuryInterval) or 0.05)
		local contactRadius = tonumber(ParryConfig.SelfFuryContactRadius) or 5

		for i = 1, totalHits do
			if not isSelfFuryStillActive() then
				break
			end

			local char = LocalPlayer.Character
			local root = getCharacterRoot(char)
			if not root then
				break
			end

			-- ยิงเฉพาะเมื่อสกิลยังแอคทีฟและยังมีบอลอยู่ในระยะปะทะ
			if hasAnyBallNearby(root, contactRadius + 4) then
				pcall(fireParryAction, computeCurveCFrame(0), 0)
			end

			if i < totalHits then
				local elapsed = 0
				while elapsed < interval do
					if not isSelfFuryStillActive() then
						break
					end
					local step = math.min(0.005, interval - elapsed)
					task.wait(step)
					elapsed += step
				end

				if not isSelfFuryStillActive() then
					break
				end
			end
		end

		State.selfFuryBarrageActive = false
		if not isSelfFuryStillActive() then
			stopSelfFuryState()
		end
	end)
end

local function checkSelfFuryBallContact(root)
	if not isSelfFuryStillActive() then
		if not State.slashesoffuryActive then
			State.selfFuryContactTriggered = false
		end
		return
	end
	if State.selfFuryContactTriggered or State.selfFuryBarrageActive then
		return
	end

	local contactRadius = tonumber(ParryConfig.SelfFuryContactRadius) or 5
	local balls = getAllRealBalls()
	local tBall = findTrainingBall()
	if tBall then
		table.insert(balls, tBall)
	end

	for _, ball in ipairs(balls) do
		if ball and ball.Parent then
			local dist = (root.Position - ball.Position).Magnitude
			if dist <= contactRadius then
				startSelfFuryBarrage35()
				break
			end
		end
	end
end


-- ============================================================
-- EAGLE AUTO PARRY EXECUTION (BALLS + TRAINING)
-- ============================================================
local function tryParrySingleBall(ball, root, minFloor, isTraining)
	if not ball or not ball.Parent or not root then return end
	if State.parries > 10000 or not LocalPlayer.Character then return end

	hookBallGate(ball)

	local zoomies = ball:FindFirstChild("zoomies")
	if not zoomies then return end

	ball:GetAttributeChangedSignal("target"):Once(function()
		if isTraining then
			State.eagleTrainingParried = false
		else
			State.eagleParried = false
		end
	end)

	if isTraining then
		if State.eagleTrainingParried then return end
	else
		if State.eagleParried then return end
	end

	local ballTarget = ball:GetAttribute("target")
	local velocity, speed = getBallVelocityAndSpeed(ball)
	local distance = (root.Position - ball.Position).Magnitude
	local parryAccuracy = computeEagleParryAccuracy(speed, minFloor)
	local curved = isEagleBallCurved(ball, root.Position)

	if ball:FindFirstChild("AeroDynamicSlashVFX") then
		ball.AeroDynamicSlashVFX:Destroy()
		State.tornadoTime = tick()
	end
	if Runtime:FindFirstChild("Tornado") then
		if (tick() - State.tornadoTime) < ((Runtime.Tornado:GetAttribute("TornadoTime") or 1) + 0.314159) then
			return
		end
	end

	if not isTraining then
		local oneBall = getOneRealBall()
		if oneBall and oneBall:GetAttribute("target") == LocalPlayer.Name and curved then
			return
		end
	end

	if ball:FindFirstChild("ComboCounter") then return end
	if root:FindFirstChild("SingularityCape") then return end
	if State.infinityActive or State.deathslashActive or State.timeholeActive then return end

	if not isTraining then
		runCooldownProtection(ball, distance, parryAccuracy)
	end

	if ballTarget == LocalPlayer.Name and distance <= parryAccuracy then
		if isTraining then
			local now = os.clock()
			local trainCd = tonumber(ParryConfig.TrainingPerBallCooldown) or 0.1
			local globalTrainCd = tonumber(ParryConfig.TrainingGlobalCooldown) or 0.1
			if (now - (State.lastTrainingFireClock or 0)) < math.min(trainCd, globalTrainCd) then
				return
			end
			State.lastTrainingFireClock = now
		end

		fireParryAction(computeCurveCFrame(speed), speed)
		if isTraining and ParryConfig.TrainingFallbackKeypress and ParryConfig.ParryMode == "Remote" then
			pressKeyFallback()
		end

		if isTraining then
			State.eagleTrainingParried = true
		else
			State.eagleParried = true
		end

		State.parries += 1
		task.delay(0.5, function()
			if State.parries > 0 then
				State.parries -= 1
			end
		end)

		local lastParrys = tick()
		repeat
			RunService.Stepped:Wait()
		until (tick() - lastParrys) >= 1 or (isTraining and not State.eagleTrainingParried or (not isTraining and not State.eagleParried))

		if isTraining then
			State.eagleTrainingParried = false
		else
			State.eagleParried = false
		end
	end
end

-- ============================================================
-- SLASHES OF FURY DETECTION (ทั้งฝั่งเราและฝั่งศัตรู)
-- ============================================================
local function isSlashesOfFury(plr, char)
	local a1 = plr and tostring(plr:GetAttribute("EquippedAbility") or plr:GetAttribute("Ability") or plr:GetAttribute("ActiveAbility") or "") or ""
	local a2 = char and tostring(char:GetAttribute("EquippedAbility") or char:GetAttribute("Ability") or char:GetAttribute("ActiveAbility") or "") or ""
	local s = (a1 .. " " .. a2):lower()
	return s:find("slashes of fury", 1, true) ~= nil
		or s:find("slashes_of_fury", 1, true) ~= nil
		or s:find("slashesoffury", 1, true) ~= nil
end

local function getServerParryCount(plr, char)
	local v = (char and char:GetAttribute("ServerParryCount"))
		or (plr and plr:GetAttribute("ServerParryCount"))
	return tonumber(v)
end

local function isFuryActuallyActive(plr, char, st)
	if not plr or plr == LocalPlayer or not char or not char.Parent then
		return false
	end
	if not isSlashesOfFury(plr, char) then
		return false
	end
	local abActive = char:GetAttribute("AbilityActive") == true
	local speedOffset = tonumber(char:GetAttribute("SpeedModifiersServerOffset")) or 0
	local remoteActive = (st and st.RemoteActive) == true
	return abActive or remoteActive or (speedOffset >= ParryConfig.FuryHoldSpeedOffset)
end

local function getDistanceToPlayer(plr)
	local myRoot = getCharacterRoot(LocalPlayer.Character)
	local targetRoot = getCharacterRoot(plr and plr.Character)
	if not myRoot or not targetRoot then
		return math.huge
	end
	return (myRoot.Position - targetRoot.Position).Magnitude
end

local function resolveFuryPlayer(ref)
	if typeof(ref) == "Instance" then
		if ref:IsA("Player") then
			return ref
		elseif ref:IsA("Model") then
			return Players:GetPlayerFromCharacter(ref)
		else
			local char = ref:FindFirstAncestorOfClass("Model")
			if char then
				return Players:GetPlayerFromCharacter(char)
			end
		end
	elseif type(ref) == "string" and ref ~= "" then
		local p = Players:FindFirstChild(ref)
		if p then return p end
		for _, v in ipairs(Players:GetPlayers()) do
			if v.Name == ref or v.DisplayName == ref then
				return v
			end
		end
	elseif type(ref) == "table" then
		if ref.Player and typeof(ref.Player) == "Instance" and ref.Player:IsA("Player") then
			return ref.Player
		elseif ref.Character and typeof(ref.Character) == "Instance" then
			return Players:GetPlayerFromCharacter(ref.Character)
		elseif ref.From then
			return resolveFuryPlayer(ref.From)
		elseif ref.from then
			return resolveFuryPlayer(ref.from)
		elseif ref.Attacker then
			return resolveFuryPlayer(ref.Attacker)
		elseif ref.Name then
			return resolveFuryPlayer(ref.Name)
		end
	end
	return nil
end

local function extractFuryAttacker(a1, a2, a3, a4, a5, a6)
	local candidates = { a4, a1, a2, a3, a5, a6 }
	for _, arg in ipairs(candidates) do
		local p = resolveFuryPlayer(arg)
		if p then
			return p
		end
	end
	for _, arg in ipairs(candidates) do
		if type(arg) == "string" and arg ~= "" then
			for _, plr in ipairs(Players:GetPlayers()) do
				if arg:find(plr.Name, 1, true) or (plr.DisplayName ~= "" and arg:find(plr.DisplayName, 1, true)) then
					return plr
				end
			end
		end
	end
	return nil
end

local function startFuryTracker(plr, fromRemote)
	if not plr or plr == LocalPlayer then return end
	local char = plr.Character
	if not char then return end
	if not fromRemote and not isSlashesOfFury(plr, char) then return end

	Fury_State[plr] = {
		Active = true,
		RemoteActive = fromRemote == true,
		Hits = 0,
		LastHit = 0,
		LastServerCount = getServerParryCount(plr, char),
		Triggered34 = false,
	}
end

local function stopFuryTracker(plr, fromRemote)
	local st = Fury_State[plr]
	if not st then return end
	if fromRemote then
		st.RemoteActive = false
	end
	st.Active = false
	st.Triggered34 = false
end

local function checkAndFireFuryAt34(plr, st)
	if not ParryConfig.Enabled or not ParryConfig.FuryTriggerEnabled then return end
	if not st or st.Triggered34 then return end
	if st.Hits < ParryConfig.FuryTargetHitCount then return end

	local dist = getDistanceToPlayer(plr)
	if dist <= ParryConfig.FuryMaxDistance then
		st.Triggered34 = true
		PryRemote.fire(computeCurveCFrame(0))

		local burstCount = math.max(1, tonumber(ParryConfig.FuryBurstCount) or 2)
		local interval = math.max(0.008, tonumber(ParryConfig.FuryBurstInterval) or 0.015)
		if burstCount > 1 then
			task.spawn(function()
				for i = 2, burstCount do
					task.wait(interval)
					if not ParryConfig.Enabled or not ParryConfig.FuryTriggerEnabled then break end
					if getDistanceToPlayer(plr) > (ParryConfig.FuryMaxDistance + 3) then break end
					PryRemote.fire(computeCurveCFrame(0))
				end
			end)
		end
	end
end

local function addFuryHits(plr, st, amount, bypassCooldown)
	if not plr or not st or not st.Active then return end
	local now = os.clock()
	if not bypassCooldown then
		local minGap = tonumber(ParryConfig.FuryHitCooldown) or 0.002
		if (now - (st.LastHit or 0)) < minGap then
			return
		end
	end
	st.LastHit = now
	st.Hits += math.max(1, tonumber(amount) or 1)
	checkAndFireFuryAt34(plr, st)
end

local function recordFuryHit(plr)
	if not ParryConfig.Enabled or not ParryConfig.FuryTriggerEnabled then return end
	if not plr or plr == LocalPlayer then return end

	local char = plr.Character
	local st = Fury_State[plr]
	if not st or not st.Active then return end

	if not isFuryActuallyActive(plr, char, st) then
		stopFuryTracker(plr, false)
		return
	end

	local curServerCount = getServerParryCount(plr, char)
	if curServerCount ~= nil then
		if st.LastServerCount ~= nil and curServerCount > st.LastServerCount then
			local delta = curServerCount - st.LastServerCount
			st.LastServerCount = curServerCount
			addFuryHits(plr, st, delta, true)
			return
		end
		st.LastServerCount = curServerCount
	end

	addFuryHits(plr, st, ParryConfig.FuryHitStep, false)
end

local function pollFuryServerCount(plr, char, st)
	if not st or not st.Active then return end
	local curServerCount = getServerParryCount(plr, char)
	if curServerCount ~= nil then
		if st.LastServerCount ~= nil and curServerCount > st.LastServerCount then
			local delta = curServerCount - st.LastServerCount
			st.LastServerCount = curServerCount
			addFuryHits(plr, st, delta, true)
		else
			st.LastServerCount = curServerCount
		end
	end
end

-- ============================================================
-- DETECTION SIGNALS
-- ============================================================
pcall(function()
	ReplicatedStorage.Remotes.DeathBall.OnClientEvent:Connect(function(_, d)
		State.deathslashActive = d or false
	end)
	ReplicatedStorage.Remotes.InfinityBall.OnClientEvent:Connect(function(_, b)
		State.infinityActive = b or false
	end)
	ReplicatedStorage.Packages._Index["sleitnick_net@0.1.0"].net["RE/TimeHoleActivate"].OnClientEvent:Connect(function(player)
		if player == LocalPlayer or player == LocalPlayer.Name or (type(player) == "table" and player.Name == LocalPlayer.Name) or (typeof(player) == "Instance" and player.Name == LocalPlayer.Name) then
			State.timeholeActive = true
		end
	end)
	ReplicatedStorage.Packages._Index["sleitnick_net@0.1.0"].net["RE/TimeHoleDeactivate"].OnClientEvent:Connect(function()
		State.timeholeActive = false
	end)

	ReplicatedStorage.Packages._Index["sleitnick_net@0.1.0"].net["RE/SlashesOfFuryActivate"].OnClientEvent:Connect(function(player)
		local resolved = resolveFuryPlayer(player)
		if resolved == LocalPlayer or player == LocalPlayer or player == LocalPlayer.Name or (type(player) == "table" and player.Name == LocalPlayer.Name) or (typeof(player) == "Instance" and player.Name == LocalPlayer.Name) then
			State.slashesoffuryActive = true
			State.selfFuryContactTriggered = false
			State.selfFuryBarrageActive = false
			return
		end

		local targetPlr = resolved or extractFuryAttacker(player)
		if targetPlr then
			startFuryTracker(targetPlr, true)
		else
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= LocalPlayer and isSlashesOfFury(p, p.Character) then
					local c = p.Character
					if c and c:GetAttribute("AbilityActive") == true then
						startFuryTracker(p, true)
					end
				end
			end
		end
	end)

	ReplicatedStorage.Packages._Index["sleitnick_net@0.1.0"].net["RE/SlashesOfFuryEnd"].OnClientEvent:Connect(function(player)
		local resolved = resolveFuryPlayer(player)
		if not player or resolved == LocalPlayer or player == LocalPlayer or player == LocalPlayer.Name or (type(player) == "table" and player.Name == LocalPlayer.Name) or (typeof(player) == "Instance" and player.Name == LocalPlayer.Name) then
			stopSelfFuryState()
		end
		local targetPlr = resolved or extractFuryAttacker(player)
		if targetPlr then
			stopFuryTracker(targetPlr, true)
		else
			for p, st in pairs(Fury_State) do
				if st and st.Active then
					stopFuryTracker(p, true)
				end
			end
		end
	end)

	local parryEv = ReplicatedStorage.Remotes:FindFirstChild("ParrySuccessAll") or ReplicatedStorage.Remotes:FindFirstChild("ParrySuccess")
	if parryEv and parryEv:IsA("RemoteEvent") then
		parryEv.OnClientEvent:Connect(function(a1, a2, a3, a4, a5, a6)
			if not ParryConfig.Enabled then return end
			for _, arg in ipairs({ a1, a2, a3, a4, a5, a6 }) do
				local p = resolveFuryPlayer(arg)
				if p and p ~= LocalPlayer then
					resetAllBallGatesToReady()
				end
			end

			if not ParryConfig.FuryTriggerEnabled then return end
			local matched = false
			for _, arg in ipairs({ a1, a2, a3, a4, a5, a6 }) do
				local p = resolveFuryPlayer(arg)
				if p and p ~= LocalPlayer and Fury_State[p] and Fury_State[p].Active then
					recordFuryHit(p)
					matched = true
				end
			end
			if not matched then
				local attacker = extractFuryAttacker(a1, a2, a3, a4, a5, a6)
				if attacker and attacker ~= LocalPlayer and Fury_State[attacker] and Fury_State[attacker].Active then
					recordFuryHit(attacker)
				end
			end
		end)
	end
end)

if State.furyRemovingConn then
	State.furyRemovingConn:Disconnect()
end
State.furyRemovingConn = Players.PlayerRemoving:Connect(function(plr)
	Fury_State[plr] = nil
end)

if State.furyConn then
	State.furyConn:Disconnect()
end
State.furyConn = RunService.Heartbeat:Connect(function()
	if not ParryConfig.Enabled then return end

	updateCooldownRecoverState()
	runAntiPhantomCheck()

	local myChar = LocalPlayer.Character
	if myChar and isSlashesOfFury(LocalPlayer, myChar) then
		local myActive = myChar:GetAttribute("AbilityActive") == true
		if myActive and not State.slashesoffuryActive then
			State.slashesoffuryActive = true
			State.selfFuryContactTriggered = false
			State.selfFuryBarrageActive = false
		elseif not myActive and State.slashesoffuryActive then
			stopSelfFuryState()
		end
	elseif State.slashesoffuryActive then
		stopSelfFuryState()
	end

	if not ParryConfig.FuryTriggerEnabled then return end
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer then
			local char = p.Character
			local st = Fury_State[p]
			local activeNow = isFuryActuallyActive(p, char, st)

			if activeNow then
				if not st or not st.Active then
					startFuryTracker(p, false)
					st = Fury_State[p]
				end
				pollFuryServerCount(p, char, st)
				if st and st.Hits >= ParryConfig.FuryTargetHitCount and not st.Triggered34 then
					checkAndFireFuryAt34(p, st)
				end
			elseif st and st.Active then
				stopFuryTracker(p, false)
			end
		end
	end
end)

-- ============================================================
-- AUTO PARRY LOOP (EAGLE LOGIC ON PRESIMULATION)
-- ============================================================
local function startAutoParry()
	if State.conn then
		State.conn:Disconnect()
		State.conn = nil
	end

	State.conn = RunService.PreSimulation:Connect(function()
		if not ParryConfig.Enabled then
			return
		end
		local char = LocalPlayer.Character
		local root = getCharacterRoot(char)
		if not root then return end

		if State.slashesoffuryActive or State.selfFuryBarrageActive then
			if not isSelfFuryStillActive() then
				stopSelfFuryState()
			else
				checkSelfFuryBallContact(root)
				return
			end
		end

		for _, ball in ipairs(getAllRealBalls()) do
			tryParrySingleBall(ball, root, 9.5, false)
		end

		local trainingBall = findTrainingBall()
		if trainingBall then
			tryParrySingleBall(trainingBall, root, 9.5, true)
		end
	end)
end

startAutoParry()
