local function GetChar() return LocalPlayer.Character end
local function GetHRP(c) return c and (c.PrimaryPart or c:FindFirstChild("HumanoidRootPart")) end
local function GetHum(c) return c and c:FindFirstChildOfClass("Humanoid") end

local function GetPing()
	local ok, v = pcall(function()
		return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	if ok and type(v) == "number" and v > 0 then
		return math.clamp(v, 1, 999)
	end
	local okNet, netPing = pcall(function()
		return LocalPlayer:GetNetworkPing() * 1000
	end)
	if okNet and type(netPing) == "number" and netPing > 0 then
		return math.clamp(netPing, 1, 999)
	end
	return 35
end

-- คำนวณระยะวง Stall ตามความเร็วบอลและปิง
local function GetStallCircleRadius(speed, ping_ms, playingSide)
	local pingBuf = math.clamp((ping_ms or 35) * 0.032, 0.8, 5.0)
	local sideBonus = playingSide and 1.5 or 2.5
	local radius = (Cfg.StallMinRadius or 15.0)
		+ sideBonus
		+ math.max(speed or 0, 0) * (Cfg.StallSpeedFactor or 0.028)
		+ pingBuf
	return math.clamp(radius, Cfg.StallMinRadius or 15.0, Cfg.StallMaxRadius or 34.0)
end

-- คำนวณระยะตีในโหมด Training ให้สอดคล้องกับความเร็วบอลและปิง
local function GetTrainingHitZone(speed, ping_ms)
	local safeSpeed = math.max(speed or 0, 0)
	local baseZone = Cfg.TrainingBaseDist or 8.5
	local speedComp = safeSpeed * 0.032
	local pingComp = math.clamp((ping_ms or 35) * 0.035, 0.4, 4.5)
	local zone = baseZone + speedComp + pingComp
	return math.clamp(zone, baseZone, Cfg.TrainingMaxZone or 16.5)
end

-- ปรับโปรไฟล์ความเร็วบอลและระยะดักตามฝั่ง (Playing vs Waiting/Training)
local function GetSideSpeedProfile(speed, ping_ms, playingSide)
	local safeSpeed = math.max(speed or 0, 0)
	local pingSec = (ping_ms or 35) / 1000

	if playingSide then
		local nearDist = math.clamp((Cfg.NearCatchBase or 9.5) + safeSpeed * 0.022 + pingSec * 35, 9.5, 22.0)
		local accBoost = safeSpeed >= 500 and 4 or (safeSpeed >= 240 and 2 or (safeSpeed < 75 and -2 or 0))
		return {
			effectiveSpeed = safeSpeed,
			nearDist       = nearDist,
			accBoost       = accBoost,
		}
	else
		local scaledSpeed = math.clamp(safeSpeed * (Cfg.TrainingSpeedScale or 0.85), 10, 650)
		local nearDist = math.clamp((Cfg.TrainingBaseDist or 8.5) + scaledSpeed * 0.025 + pingSec * 25, 8.5, 15.5)
		local accBoost = scaledSpeed >= 280 and 2 or (scaledSpeed < 65 and -2 or 0)
		return {
			effectiveSpeed = scaledSpeed,
			nearDist       = nearDist,
			accBoost       = accBoost,
		}
	end
end

-- ปรับ Accuracy อัตโนมัติตามความเร็วบอล ปิง และฝั่ง
local function GetAutoAccuracy(speed, ping_ms, playingSide)
	if not Cfg.AutoAccuracy then
		return math.clamp(Cfg.BaseAccuracy or 88, 1, 100)
	end
	local profile = GetSideSpeedProfile(speed, ping_ms, playingSide)
	local acc = (Cfg.BaseAccuracy or 88) + profile.accBoost
	if ping_ms >= 140 then
		acc += 5
	elseif ping_ms >= 80 then
		acc += 3
	end
	return math.clamp(math.floor(acc + 0.5), 75, 98)
end

local parryLocked        = {}
local lockTime           = {}
local lastHitTick        = {}
local lastDistToBall     = {}
local stallEnterTime     = {}
local trainingLockedBall = nil
local trainingLockUntil  = 0
local lastParryTime      = 0
local activeParryTasks   = {}
local Det_State = {
	Infinity_Active   = false,
	DeathSlash_Active = false,
	TimeHole_Active   = false,
	Pull_Active       = false,
	Forcefield_Active = false,
}
local LastSingularityActiveTime = 0
local LastFrameTarget = {}
local Tornado_Time = nil
local StatusText = "Ready"

-- ================================================================
-- PRY RESOLVED PARRY ENGINE
-- ================================================================
local sendParry = nil
local _PryEngine = {}

do
	local Services = setmetatable({}, {
		__index = function(self, name)
			local svc = cloneref(game:GetService(name))
			rawset(self, name, svc)
			return svc
		end,
	})

	local table_unpack = table.unpack or unpack
	local table_create = table.create or function() return {} end
	local table_pack   = table.pack or function(...) return { n = select("#", ...), ... } end

	local PryState = {
		destroyed = false,
		parry_count = 0,
		cached_refs = nil,
	}

	local function type_of_safe(v)
		if typeof then
			local ok, r = pcall(typeof, v)
			if ok then return r end
		end
		return type(v)
	end

	local function is_buffer(v)
		if v == nil then return false end
		if type_of_safe(v) == "buffer" then return true end
		if buffer and buffer.len then
			local ok, len = pcall(buffer.len, v)
			return ok and type(len) == "number"
		end
		return false
	end

	local function xor_bufs_pure(a, b)
		if not (is_buffer(a) and is_buffer(b)) then return nil end
		if not (buffer and buffer.len and buffer.readu8 and buffer.create and buffer.writeu8 and bit32 and bit32.bxor) then
			return nil
		end
		local okA, lenA = pcall(buffer.len, a)
		local okB, lenB = pcall(buffer.len, b)
		if not okA or not okB or lenA ~= lenB or lenA <= 0 then return nil end
		local out = buffer.create(lenA)
		for i = 0, lenA - 1 do
			buffer.writeu8(out, i, bit32.bxor(buffer.readu8(a, i), buffer.readu8(b, i)))
		end
		return out
	end

	local function read_box(v)
		if type(v) ~= "table" then return v, nil, false end
		local s4 = rawget(v, 4)
		if s4 ~= nil then return s4, 4, true end
		for k, item in pairs(v) do
			if item ~= nil then return item, k, true end
		end
		return nil, 4, true
	end

	local function get_ups(fn)
		if type(fn) ~= "function" then return {} end
		if getupvalues then
			local ok, r = pcall(getupvalues, fn)
			if ok and type(r) == "table" then return r end
		end
		if debug and debug.getupvalues then
			local ok, r = pcall(debug.getupvalues, fn)
			if ok and type(r) == "table" then return r end
		end
		return {}
	end

	local function safe_require(mod)
		if not mod or not mod:IsA("ModuleScript") then return false, "missing or not ModuleScript" end
		local ok, res = pcall(require, mod)
		if ok then return true, res end
		if getthreadidentity and setthreadidentity then
			local okId, prevId = pcall(getthreadidentity)
			if okId and type(prevId) == "number" and prevId < 7 then
				pcall(setthreadidentity, 8)
				local ok2, res2 = pcall(require, mod)
				pcall(setthreadidentity, prevId)
				if ok2 then return true, res2 end
				return false, tostring(res2)
			end
		end
		return false, tostring(res)
	end

	local function find_swords_controller()
		local ctrl = Services.ReplicatedStorage:FindFirstChild("Controllers")
		if not ctrl then return nil end
		for _, ch in ipairs(ctrl:GetChildren()) do
			if string.match(ch.Name, "^SwordsController") then return ch end
		end
		return nil
	end

	local function is_u5(tbl)
		if type(tbl) ~= "table" then return false end
		local seq_v = read_box(rawget(tbl, 1))
		local k1_v  = read_box(rawget(tbl, 3))
		local k2_v  = read_box(rawget(tbl, 4))
		local rem_v = read_box(rawget(tbl, 13))
		return type(seq_v) == "number"
			and type(rawget(tbl, 2)) == "function"
			and is_buffer(k1_v) and is_buffer(k2_v)
			and type(rawget(tbl, 5)) == "function"
			and type(rawget(tbl, 6)) == "function"
			and type(rawget(tbl, 7)) == "function"
			and type(rawget(tbl, 8)) == "function"
			and type(rawget(tbl, 9)) == "function"
			and type_of_safe(rem_v) == "Instance" and rem_v:IsA("RemoteEvent")
	end

	local function find_u5_table(u5_fn)
		if type(u5_fn) ~= "function" then return nil end
		local ups = get_ups(u5_fn)
		if is_u5(ups[31]) then return ups[31] end
		for _, val in pairs(ups) do
			if is_u5(val) then return val end
		end
		return nil
	end

	local function find_top_table(pry_req)
		if type(pry_req) ~= "function" then return nil end
		local ups = get_ups(pry_req)
		local p31 = ups[31]
		if type(p31) == "table" and type(rawget(p31, 5)) == "function" then
			local u5t = find_u5_table(rawget(p31, 5))
			if u5t then return u5t end
		end
		for _, val in pairs(ups) do
			if type(val) == "table" and type(rawget(val, 5)) == "function" then
				local u5t = find_u5_table(rawget(val, 5))
				if u5t then return u5t end
			end
		end
		return nil
	end

	function _PryEngine.resolve_refs(force)
		if not force and PryState.cached_refs then
			local c = PryState.cached_refs
			if c.u5_31 and c.pryMod and c.pryMod.Parent ~= nil then return c end
		end

		local sc = find_swords_controller()
		local pry_mod = sc and sc:FindFirstChild("PRY")
		local bir_mod = sc and sc:FindFirstChild("BlockInputReport")

		local refs = {
			pryMod = pry_mod,
			birMod = bir_mod,
			u5_31 = nil,
		}

		if pry_mod and pry_mod:IsA("ModuleScript") then
			local ok, reqFn = safe_require(pry_mod)
			if ok and type(reqFn) == "function" then
				refs.u5_31 = find_top_table(reqFn)
			end
		end

		if type(refs.u5_31) == "table" then
			local u5t = refs.u5_31
			refs.boxSeq = rawget(u5t, 1)
			refs.xorBuf = rawget(u5t, 2)
			refs.boxK1 = rawget(u5t, 3)
			refs.boxK2 = rawget(u5t, 4)
			refs.serializeArgs = rawget(u5t, 5)
			refs.toBase32 = rawget(u5t, 6)
			refs.blake2sMac = rawget(u5t, 7)
			refs.fmtMsg = rawget(u5t, 8)
			refs.randBuf = rawget(u5t, 9)
			refs.reorder = rawget(u5t, 10)
			refs.remoteBox = rawget(u5t, 13)
		end

		PryState.cached_refs = refs
		return refs
	end

	local function uses_ball2()
		local sf = Services.ReplicatedStorage:FindFirstChild("Shared")
		local m = sf and sf:FindFirstChild("UseBall2")
		if not m then return false end
		local ok, r = safe_require(m)
		if not ok then return false end
		if type(r) == "function" then
			local okC, flag = pcall(r)
			return okC and flag == true
		elseif type(r) == "boolean" then
			return r
		elseif type(r) == "table" and type(r.Enabled) == "boolean" then
			return r.Enabled
		end
		return r == true
	end

	local function sync_bir(refs)
		if not refs or not refs.birMod then return end
		local ok, bir = safe_require(refs.birMod)
		if not ok or type(bir) ~= "table" then return end
		if rawget(bir, "_lastSentInputType") ~= nil then return end
		if type(rawget(bir, "Send")) ~= "function" then return end

		local arg = "Mouse"
		pcall(function()
			local li = Services.UserInputService:GetLastInputType()
			if li == Enum.UserInputType.Touch then arg = "Touch"
			elseif li == Enum.UserInputType.Keyboard then arg = "Keyboard"
			elseif tostring(li):find("Gamepad") then arg = "Gamepad"
			end
		end)
		pcall(function() bir:Send(arg) end)
	end

	local function pack_header(reorder_fn, next_seq, ts, mac, ser)
		local fallback = { next_seq, mac, ser, ts }
		if type(reorder_fn) ~= "function" then return fallback, 4 end
		local packed = table_pack(pcall(reorder_fn, next_seq, ts, mac, ser))
		if packed[1] ~= true then return fallback, 4 end
		local total = (packed.n or #packed) - 1
		local trimmed = 0
		for i = total, 1, -1 do
			if packed[i + 1] ~= nil then trimmed = i; break end
		end
		if trimmed <= 0 then return fallback, 4 end
		local out = table_create(trimmed)
		for i = 1, trimmed do out[i] = packed[i + 1] end
		return out, trimmed
	end

	function _PryEngine.parry(opts)
		opts = type(opts) == "table" and opts or {}
		if PryState.destroyed then return { ok = false, error = "destroyed" } end

		local refs = _PryEngine.resolve_refs(false)
		if not refs.u5_31 then
			refs = _PryEngine.resolve_refs(true)
		end
		if not refs.u5_31 then
			return { ok = false, error = "PRY u5_31 not found" }
		end

		local _, seq_idx = read_box(refs.boxSeq)
		local k1_buf, k1_idx = read_box(refs.boxK1)
		local k2_buf, k2_idx = read_box(refs.boxK2)
		local rem_raw = read_box(refs.remoteBox)

		if type(refs.boxSeq) ~= "table"
			or type(refs.boxK1) ~= "table"
			or type(refs.boxK2) ~= "table"
			or not is_buffer(k1_buf)
			or not is_buffer(k2_buf)
			or type(refs.xorBuf) ~= "function"
			or type(refs.serializeArgs) ~= "function"
			or type(refs.toBase32) ~= "function"
			or type(refs.blake2sMac) ~= "function"
			or type(refs.fmtMsg) ~= "function"
			or type(refs.randBuf) ~= "function"
			or type_of_safe(rem_raw) ~= "Instance"
			or not rem_raw:IsA("RemoteEvent")
		then
			return { ok = false, error = "incomplete PRY slots" }
		end

		local camera = Services.Workspace.CurrentCamera
		local cam_cf = opts.camCF or (camera and camera.CFrame or CFrame.identity)
		local mouse_vec = { 0, 0 }
		if type(opts.mouseVec) == "table" then
			mouse_vec = { tonumber(opts.mouseVec[1]) or 0, tonumber(opts.mouseVec[2]) or 0 }
		else
			local okM, loc = pcall(function() return Services.UserInputService:GetMouseLocation() end)
			if okM and loc then
				mouse_vec = { loc.X, loc.Y }
			elseif camera then
				mouse_vec = { camera.ViewportSize.X * 0.5, camera.ViewportSize.Y * 0.5 }
			end
		end

		local payload_args, payload_n
		if uses_ball2() then
			local look_ray_cf = cam_cf
			if camera then
				local ray = camera:ScreenPointToRay(mouse_vec[1], mouse_vec[2], 0)
				look_ray_cf = CFrame.lookAt(ray.Origin, ray.Origin + ray.Direction)
			end
			payload_args = { cam_cf, look_ray_cf, false }
			payload_n = 3
		else
			local dur = tonumber(opts.parryDuration) or 0.5
			local targets = type(opts.targets) == "table" and opts.targets or {}
			payload_args = { dur, cam_cf, targets, mouse_vec, false }
			payload_n = 5
		end

		local okKey, key32 = pcall(refs.xorBuf, k1_buf, k2_buf)
		if not okKey or not is_buffer(key32) then
			key32 = xor_bufs_pure(k1_buf, k2_buf)
		end
		if not is_buffer(key32) then
			return { ok = false, error = "xorBuf failed" }
		end

		local prev_seq = tonumber(rawget(refs.boxSeq, seq_idx or 4)) or 0
		local next_seq = prev_seq + 1
		local ts = math.floor(Services.Workspace:GetServerTimeNow() * 100)

		local okSer, ser = pcall(refs.serializeArgs, table_unpack(payload_args, 1, payload_n))
		if not okSer or type(ser) ~= "string" then
			return { ok = false, error = "serializeArgs failed" }
		end

		local okMsg, msg = pcall(refs.fmtMsg, next_seq, ts, "OK", ser)
		if not okMsg or type(msg) ~= "string" then
			return { ok = false, error = "fmtMsg failed" }
		end

		local okDig, digest32 = pcall(refs.blake2sMac, key32, msg)
		if not okDig or not is_buffer(digest32) then
			return { ok = false, error = "blake2sMac failed" }
		end

		local okMac, mac = pcall(refs.toBase32, digest32)
		if not okMac or type(mac) ~= "string" then
			return { ok = false, error = "toBase32 failed" }
		end

		local okRand, r32 = pcall(refs.randBuf, 32)
		if not okRand or not is_buffer(r32) then
			return { ok = false, error = "randBuf failed" }
		end

		local okNewK1, new_k1 = pcall(refs.xorBuf, key32, r32)
		if not okNewK1 or not is_buffer(new_k1) then
			return { ok = false, error = "k1 rotation failed" }
		end

		local header_args, header_count = pack_header(refs.reorder, next_seq, ts, mac, ser)
		local total = header_count + payload_n
		local fire_args = table_create(total)
		for i = 1, header_count do fire_args[i] = header_args[i] end
		for i = 1, payload_n do fire_args[header_count + i] = payload_args[i] end

		local fire_ok, fire_err = pcall(function()
			rem_raw:FireServer(table_unpack(fire_args, 1, total))
		end)

		if fire_ok then
			rawset(refs.boxSeq, seq_idx or 4, next_seq)
			rawset(refs.boxK1, k1_idx or 4, new_k1)
			rawset(refs.boxK2, k2_idx or 4, r32)
			PryState.parry_count += 1
			sync_bir(refs)
		end

		return { ok = fire_ok, error = fire_err and tostring(fire_err) or nil }
	end

	_G._KAIMOOK_PRY_DESTROY = function()
		PryState.destroyed = true
	end
end

sendParry = function(directionCF, targetsMap, aimVec, duration)
	local r = _PryEngine.parry({
		camCF = directionCF,
		targets = targetsMap,
		mouseVec = aimVec,
		parryDuration = duration or 0.5,
	})
	return r and r.ok == true
end

-- ================================================================
-- BALL SYSTEM: SEPARATED PLAYING VS WAITING/TRAINING + AIM CHECK
-- ================================================================
local Real_Ball_Position, Tracked_Ball = nil, nil
local Is_Curved_Data = {}

local function isTrainingBall(ball)
	if not ball or not ball.Parent then return false end
	local parent = ball.Parent
	return parent and (parent.Name == "TrainingBalls" or tostring(parent.Name):find("Training") ~= nil)
end

-- ฝั่ง Playing: อยู่ในโฟลเดอร์ Alive หรือมีโฟลเดอร์ Balls โดยไม่มี TrainingBalls
local function isInPlayingSide(char)
	local alive = Workspace:FindFirstChild("Alive")
	if alive and char and char:IsDescendantOf(alive) then
		return true
	end
	local ballsFolder = Workspace:FindFirstChild("Balls")
	if ballsFolder and #ballsFolder:GetChildren() > 0 and not Workspace:FindFirstChild("TrainingBalls") then
		return true
	end
	return false
end

local function clearBallState(child)
	if trainingLockedBall == child then
		trainingLockedBall = nil
		trainingLockUntil = 0
	end
	parryLocked[child] = nil
	lockTime[child] = nil
	lastHitTick[child] = nil
	lastDistToBall[child] = nil
	stallEnterTime[child] = nil
	LastFrameTarget[child] = nil
	local d = Is_Curved_Data[child]
	if d and d.TargetConn then
		pcall(function() d.TargetConn:Disconnect() end)
	end
	Is_Curved_Data[child] = nil
	if activeParryTasks[child] then
		pcall(function() task.cancel(activeParryTasks[child]) end)
		activeParryTasks[child] = nil
	end
end

local function setupFolderListener(folder)
	if not folder then return end

	connect(folder.ChildAdded, function(child)
		if child:IsA("BasePart") then
			parryLocked[child] = true
			lockTime[child] = os.clock()
			lastHitTick[child] = 0
			lastDistToBall[child] = nil
			stallEnterTime[child] = nil
			Is_Curved_Data[child] = nil

			task.delay(0.03, function()
				if Running and child and child.Parent and parryLocked[child] == true then
					parryLocked[child] = false
				end
			end)
		end
	end)

	connect(folder.ChildRemoved, function(child)
		if child:IsA("BasePart") then
			clearBallState(child)
		end
	end)
end

setupFolderListener(Workspace:FindFirstChild("Balls"))
setupFolderListener(Workspace:FindFirstChild("TrainingBalls"))

connect(Workspace.ChildAdded, function(child)
	if child.Name == "Balls" or child.Name == "TrainingBalls" then
		setupFolderListener(child)
	end
end)

pcall(function()
	local net = ReplicatedStorage:FindFirstChild("Packages")
	net = net and net:FindFirstChild("_Index")
	net = net and net:FindFirstChild("sleitnick_net@0.1.0")
	net = net and net:FindFirstChild("net")
	if net then
		for _, child in ipairs(net:GetChildren()) do
			if child:IsA("UnreliableRemoteEvent") and child.Name ~= "URE/ReplicateBallPosition" then
				connect(child.OnClientEvent, function(arg, arg2)
					if not arg or not arg.Parent then
						if arg == Tracked_Ball then Tracked_Ball = nil; Real_Ball_Position = nil end
						return
					end
					Tracked_Ball = arg; Real_Ball_Position = arg2
				end)
				break
			end
		end
	end
end)

local function GetBallPos(ball)
	if not ball or not ball.Parent then return Vector3.zero end
	if ball == Tracked_Ball and Real_Ball_Position then
		return Real_Ball_Position
	end
	return ball.Position
end

local function GetBallVel(ball)
	if not ball or not ball.Parent then return Vector3.zero end
	local zoomiesInstance = ball:FindFirstChildOfClass("LinearVelocity") or ball:FindFirstChild("zoomies")
	if zoomiesInstance then
		return zoomiesInstance.VectorVelocity or zoomiesInstance.Velocity or Vector3.zero
	end
	return ball.AssemblyLinearVelocity or Vector3.zero
end

-- ตรวจจับว่าลูกบอลกำลัง "เล็งเข้าหาเรา" หรือไม่
local function IsBallAimingAtMe(ball, playingSide, myPos)
	if not ball or not ball.Parent or not myPos then return false end

	local targetAttr = tostring(ball:GetAttribute("target") or ball:GetAttribute("Target") or "")
	local bPos = GetBallPos(ball)
	local bVel = GetBallVel(ball)
	local speed = bVel.Magnitude
	local dist = (myPos - bPos).Magnitude

	if playingSide then
		return targetAttr == LocalPlayer.Name
	end

	if targetAttr ~= "" and targetAttr ~= LocalPlayer.Name then
		return false
	end
	if targetAttr == LocalPlayer.Name then
		return true
	end

	if speed <= 2 then
		return false
	end
	local toMe = myPos - bPos
	if toMe.Magnitude < 0.01 then return false end
	local aimDot = bVel.Unit:Dot(toMe.Unit)
	return aimDot >= (Cfg.TrainingAimDotMin or 0.30) and dist <= (Cfg.TrainingMaxDist or 70)
end

-- แยกดึงบอลตามฝั่ง: Playing ดูบอลจริงใน Balls / Waiting ดูบอลใน TrainingBalls
local function GetBallsForSide(playingSide)
	local out = {}
	local folder = playingSide
		and Workspace:FindFirstChild("Balls")
		or (Cfg.AllowTraining and Workspace:FindFirstChild("TrainingBalls") or nil)

	if not folder then return out end

	local myChar = GetChar()
	local myHRP = GetHRP(myChar)
	local myPos = myHRP and myHRP.Position

	for _, v in ipairs(folder:GetChildren()) do
		if v:IsA("BasePart") then
			v.CanCollide = false
			if not myPos or IsBallAimingAtMe(v, playingSide, myPos) then
				table.insert(out, v)
			end
		end
	end

	if myPos and #out > 1 then
		table.sort(out, function(a, b)
			local aPos = GetBallPos(a)
			local bPos = GetBallPos(b)
			local aVel = GetBallVel(a)
			local bVel = GetBallVel(b)

			local aToMe = myPos - aPos
			local bToMe = myPos - bPos
			local aDot = aVel.Magnitude > 1 and aVel.Unit:Dot(aToMe.Unit) or -1
			local bDot = bVel.Magnitude > 1 and bVel.Unit:Dot(bToMe.Unit) or -1

			if math.abs(aDot - bDot) > 0.15 then
				return aDot > bDot
			end
			return aToMe.Magnitude < bToMe.Magnitude
		end)
	end

	return out
end

local function GetBall()
	local char = GetChar()
	local balls = GetBallsForSide(isInPlayingSide(char))
	return balls[1]
end

local function GetCurveData(ball)
	if Is_Curved_Data[ball] then return Is_Curved_Data[ball] end
	local data = {
		LastDot = 1,
		FlipCount = 0,
		LastFlipTime = 0,
		CurveHoldUntil = 0,
	}
	Is_Curved_Data[ball] = data

	data.TargetConn = ball:GetAttributeChangedSignal("target"):Connect(function()
		local currentTarget = tostring(ball:GetAttribute("target") or ball:GetAttribute("Target") or "")
		if currentTarget ~= LocalPlayer.Name and not isTrainingBall(ball) then
			parryLocked[ball] = false
			lockTime[ball] = 0
			stallEnterTime[ball] = nil
			data.FlipCount = 0
			data.CurveHoldUntil = 0
		end
	end)
	return data
end

local function IsBallCurving(ball, dist, speed, vel, ballPos, myPos)
	if not Cfg.AntiCurve then return false end
	if not ball or not ball.Parent then return false end
	if isTrainingBall(ball) then return false end

	local targetName = tostring(ball:GetAttribute("target") or ball:GetAttribute("Target") or "")
	if targetName ~= LocalPlayer.Name then return false end
	if speed < 8 or dist < 1 then return false end

	local pingSec = (GetPing() or 30) / 1000
	local safeCloseDist = math.max(15, speed * (pingSec + 0.085))
	if dist <= safeCloseDist then
		return false
	end

	local toMeVec = myPos - ballPos
	local ballDir = vel.Unit
	local dirToMe = toMeVec.Unit
	local dot = ballDir:Dot(dirToMe)

	if dot < 0.12 then
		return true
	end

	local data = GetCurveData(ball)
	local now = os.clock()

	if dist > 24 then
		local dotDelta = math.abs(dot - data.LastDot)
		if dotDelta > 0.16 then
			if (now - data.LastFlipTime) < 0.20 then
				data.FlipCount += 1
			else
				data.FlipCount = 1
			end
			data.LastFlipTime = now
			if data.FlipCount >= 2 then
				data.CurveHoldUntil = now + 0.10
			end
		end
	end
	data.LastDot = dot

	if now < data.CurveHoldUntil and dist > safeCloseDist then
		return true
	end

	if (ballPos.Y - myPos.Y) > 12 and dot < 0.40 and dist > 22 then
		return true
	end

	return false
end

pcall(function()
	connect(ReplicatedStorage.Remotes.ParrySuccessAll.OnClientEvent, function(_, b)
		local char = GetChar()
		local primary = GetHRP(char)
		local ball = GetBall()
		if ball and primary and b ~= primary then
			local data = GetCurveData(ball)
			local dist = (primary.Position - GetBallPos(ball)).Magnitude
			if dist > 24 then
				data.CurveHoldUntil = math.max(data.CurveHoldUntil, os.clock() + 0.09)
			end
		end
	end)
end)

local function GetModelPos(model)
	if not model then return nil end
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
	return root and root.Position
end

local function CalcCurveDir(ball, target)
	local camera = Workspace.CurrentCamera
	local char = GetChar()
	local hrp = GetHRP(char)
	local currentMode = Cfg.CurveMode or "Camera"
	local lookV = camera and camera.CFrame.LookVector or Vector3.new(0, 0, -1)
	local upV = camera and camera.CFrame.UpVector or Vector3.new(0, 1, 0)
	local rightV = camera and camera.CFrame.RightVector or Vector3.new(1, 0, 0)

	if currentMode == "Camera" then
		return lookV
	elseif currentMode == "Left" then
		return (-rightV * 150000 + (lookV * 0.001)).Unit
	elseif currentMode == "Right" then
		return (rightV * 150000 + (lookV * 0.001)).Unit
	elseif currentMode == "Up" then
		return (upV * 85000 + (lookV * 0.001)).Unit
	elseif currentMode == "Down" then
		return (-upV * 85000 + (lookV * 0.001)).Unit
	elseif currentMode == "Straight" then
		return hrp and hrp.CFrame.LookVector.Unit or lookV
	elseif currentMode == "Random" then
		local spread = Vector3.new(math.random(-50000, 50000), math.random(-25000, 75000), math.random(-50000, 50000))
		return (lookV * 200000 + spread).Unit
	elseif currentMode == "Super Curve Random" then
		local choices = { -rightV * 450000, rightV * 450000, upV * 250000, -upV * 250000 }
		return (choices[math.random(1, #choices)] + (lookV * 0.001)).Unit
	end

	return lookV
end

local function ComputeAimCFAndScreen(ball)
	local cam = Workspace.CurrentCamera
	if not cam then return nil, {}, { 0, 0 } end

	local char = GetChar()
	local hrp = GetHRP(char)
	local target = nil
	if Cfg.ClashTarget then
		local alive = Workspace:FindFirstChild("Alive")
		if alive and hrp then
			local best, bestD = nil, math.huge
			for _, m in ipairs(alive:GetChildren()) do
				if m:IsA("Model") and m ~= char then
					local p = GetModelPos(m)
					if p then
						local d = (hrp.Position - p).Magnitude
						if d < bestD then bestD = d; best = m end
					end
				end
			end
			target = best
		end
	end

	local dirVec = CalcCurveDir(ball, target)
	if dirVec.Magnitude < 1e-4 then
		dirVec = cam.CFrame.LookVector
	else
		dirVec = dirVec.Unit
	end

	local finalCF = CFrame.lookAt(cam.CFrame.Position, cam.CFrame.Position + dirVec)
	local targetsMap = {}
	local alive = Workspace:FindFirstChild("Alive")
	if alive then
		for _, character in ipairs(alive:GetChildren()) do
			if character:IsA("Model") then
				local pPos = GetModelPos(character)
				if pPos then
					local sp, onScreen = cam:WorldToScreenPoint(pPos)
					if onScreen and sp.Z > 0 then
						targetsMap[character.Name] = Vector3.new(sp.X, sp.Y, sp.Z)
					end
				end
			end
		end
	end

	local aimPoint = { cam.ViewportSize.X * 0.5, cam.ViewportSize.Y * 0.5 }
	pcall(function()
		local li = UserInputService:GetLastInputType()
		if li == Enum.UserInputType.MouseButton1 or li == Enum.UserInputType.MouseButton2 or li == Enum.UserInputType.MouseMovement then
			if Mouse then
				aimPoint = { Mouse.X, Mouse.Y }
			end
		end
	end)

	return finalCF, targetsMap, aimPoint
end

local function FireParry(ball)
	local finalCF, targetsMap, aimPoint = ComputeAimCFAndScreen(ball)
	if not finalCF then return false end

	if sendParry then
		local ok, sent = pcall(sendParry, finalCF, targetsMap, aimPoint, 0.5)
		if ok and sent then
			StatusText = isTrainingBall(ball) and ("Train #" .. tostring(ball.Name)) or "PRY Sent"
			return true
		end
	end

	pcall(function()
		if mouse1click then
			mouse1click()
		end
	end)
	StatusText = "Click Sent"
	return true
end

-- ================================================================
-- TIMING FORMULAS & DETECTION HOOKS
-- ================================================================
local function ParryNormal(distance, speed, ping_ms, playingSide)
	local acc = GetAutoAccuracy(speed, ping_ms, playingSide)
	local endPosition   = 101 - math.clamp(acc, 1, 100)
	local maximumValue  = math.clamp((endPosition - 1) / 99, 0, 1)
	local openError     = math.clamp(ping_ms / 10, 10, 16.7)
	local step          = math.clamp(ping_ms / 1000 * 0.5 - 0.05, 0, 0.04)
	local clampedY      = math.clamp(Cfg.ParryRange or 0, 0, 10)

	local newDenom  = 2.4 + math.clamp(speed - 9.5, 0, 990.5) * 0.002
	local center    = speed / newDenom * (0.75 + maximumValue * 0.43)
	local isInside  = center <= 9.5
	local clampedX  = isInside
		and math.min(openError, speed * (ping_ms / 1000))
		or  openError + math.min(speed * step, 30)
	local zone = clampedX + math.max(center, 9.5) + clampedY

	if endPosition > 70 then
		local maxLen      = math.clamp((endPosition - 44) / 30, 0, 1)
		local index35     = maxLen * maxLen * (3 - 2 * maxLen)
		local index37     = (isInside and math.min(openError, speed * (ping_ms / 1000)) or openError) + math.max(speed / newDenom * (0.75 + maximumValue * 0.2), 9.5)
		local index38     = openError + speed / newDenom * (1.4 + maximumValue * 0.2)
		local clampedDist = math.clamp((speed - 1000) / 800, 0, 1)
		local index39     = index38 + math.max(index37 - index38, 0) * clampedDist
		zone = zone + (index39 + (index37 - index39) * 0 - zone) * index35
	end

	return distance <= zone
end

local function ParryPro(distance, speed, ping_ms, playingSide)
	local acc = GetAutoAccuracy(speed, ping_ms, playingSide)
	local SDM = (acc <= 50)
		and (0.8 + (acc - 1) * 0.024747474747474751)
		or  (0.8 + (acc - 1) * 0.0030303030303030303)
	local zone = math.clamp(ping_ms / 10, 10, 16) + speed / (2.3497562749127492 + math.clamp(speed, 0, 425) * 0.002) * SDM
	zone = zone + (Cfg.ParryRange or 0)
	return distance <= zone
end

local function ParryAdvance(distance, speed, ping_ms, playingSide)
	local acc = GetAutoAccuracy(speed, ping_ms, playingSide)
	local cap = math.min(math.max(speed - 9.5, 0), 650)
	local div = (2.4 + cap * 0.002) * (0.7 + (acc - 1) * (0.9 / 99))
	local zone = math.clamp(ping_ms / 10, 6, 18) + math.max(speed / div, 9.5)
	if speed >= 450 then
		zone = zone + (speed / 500) * math.clamp(ping_ms / 10, 4, 12)
	end
	zone = zone + (Cfg.ParryRange or 0)
	return distance <= math.max(15, zone)
end

pcall(function()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotes then return end

	if remotes:FindFirstChild("VisualCD") then
		connect(remotes.VisualCD.OnClientEvent, function(block, active, duration)
			if not Running then return end
			local ball = GetBall()
			if not ball then return end
			local cooldownp = math.max(0.05, (Cfg.cooldowng or 5) * 0.01)

			if block == true and active == true then
				if activeParryTasks[ball] then
					pcall(function() task.cancel(activeParryTasks[ball]) end)
					activeParryTasks[ball] = nil
				end
				parryLocked[ball] = true
				lockTime[ball] = os.clock()
			elseif block == true and active == nil and duration == nil then
				if activeParryTasks[ball] then
					pcall(function() task.cancel(activeParryTasks[ball]) end)
					activeParryTasks[ball] = nil
				end
				activeParryTasks[ball] = task.delay(cooldownp, function()
					if Running and ball and ball.Parent then
						parryLocked[ball] = false
						lockTime[ball] = 0
					end
					activeParryTasks[ball] = nil
				end)
			end
		end)
	end

	if remotes:FindFirstChild("InfinityBall") then
		connect(remotes.InfinityBall.OnClientEvent, function(Ball, Status)
			Det_State.Infinity_Active = (Status == true)
			if Ball then parryLocked[Ball] = (Status == true) end
		end)
	end

	if remotes:FindFirstChild("DeathBall") then
		connect(remotes.DeathBall.OnClientEvent, function(Ball, Status)
			Det_State.DeathSlash_Active = (Status == true)
			if Ball then parryLocked[Ball] = (Status == true) end
		end)
	end

	if remotes:FindFirstChild("PlrPulled") then
		connect(remotes.PlrPulled.OnClientEvent, function(A, B)
			Det_State.Pull_Active = (type(A) == "boolean" and A) or (type(B) == "boolean" and B) or true
			local b = GetBall()
			if b then
				parryLocked[b] = true
				task.delay(0.65, function()
					Det_State.Pull_Active = false
					if b and b.Parent then parryLocked[b] = false; lockTime[b] = 0 end
				end)
			end
		end)
	end
end)

local charAttrConn = nil
local function hookChar(char)
	if charAttrConn then
		pcall(function() charAttrConn:Disconnect() end)
		charAttrConn = nil
	end
	Det_State.Forcefield_Active = char and (char:GetAttribute("PassiveLock_ForceField") == true) or false
	if char then
		charAttrConn = connect(char.AttributeChanged, function(attr)
			if attr == "PassiveLock_ForceField" then
				Det_State.Forcefield_Active = (char:GetAttribute("PassiveLock_ForceField") == true)
			end
		end)
	end
end

connect(LocalPlayer.CharacterAdded, hookChar)
if LocalPlayer.Character then
	hookChar(LocalPlayer.Character)
end

-- ================================================================
-- MAIN AUTO PARRY LOOP
-- ================================================================
local _parryConn = nil

local function StartParryLoop()
	if _parryConn then _parryConn:Disconnect(); _parryConn = nil end

	local function step()
		if not Running or not Cfg.AutoParry then
			StatusText = Cfg.AutoParry and "Stopped" or "OFF"
			return
		end

		local char = GetChar()
		local hrp = GetHRP(char)
		local hum = GetHum(char)
		if not hrp or not hum or hum.Health <= 0 then
			StatusText = "No Char"
			return
		end

		local now = os.clock()
		local playingSide = isInPlayingSide(char)
		local balls = GetBallsForSide(playingSide)
		if #balls == 0 then
			trainingLockedBall = nil
			StatusText = playingSide and "Waiting Target" or "No Aim Ball"
			return
		end

		local myPos = hrp.Position
		local ball = nil

		if playingSide then
			ball = balls[1]
		else
			if trainingLockedBall and trainingLockedBall.Parent and now < trainingLockUntil and IsBallAimingAtMe(trainingLockedBall, false, myPos) then
				ball = trainingLockedBall
			else
				ball = balls[1]
				trainingLockedBall = ball
				trainingLockUntil = now + 0.55
			end
		end

		if not ball or not IsBallAimingAtMe(ball, playingSide, myPos) then
			StatusText = "Waiting Target"
			return
		end

		local target = tostring(ball:GetAttribute("target") or ball:GetAttribute("Target") or "")
		local trainingMode = not playingSide or isTrainingBall(ball)

		local ballPos = GetBallPos(ball)
		local vel = GetBallVel(ball)
		local rawSpeed = vel.Magnitude
		local ping = GetPing()
		local speedProfile = GetSideSpeedProfile(rawSpeed, ping, playingSide)
		local speed = speedProfile.effectiveSpeed
		local dist = (myPos - ballPos).Magnitude
		local tti = dist / math.max(speed, 1)

		local prevDist = lastDistToBall[ball]
		lastDistToBall[ball] = dist

		-- วง Stall แปรผันตามความเร็วบอลและฝั่ง รันรัวเมื่ออยู่ในวงนานเกิน 0.5 วิ
		local stallRadius = GetStallCircleRadius(speed, ping, playingSide)
		local isStallingInCircle = false
		if Cfg.StallSpam and dist <= stallRadius then
			if not stallEnterTime[ball] then
				stallEnterTime[ball] = now
			elseif (now - stallEnterTime[ball]) > (Cfg.StallThreshold or 0.50) then
				isStallingInCircle = true
			end
		else
			stallEnterTime[ball] = nil
		end

		if Cfg.CooldownProtection and not isStallingInCircle and not trainingMode then
			for targetedBall, lockedTimestamp in pairs(lockTime) do
				local curTarget = targetedBall and targetedBall.Parent and tostring(targetedBall:GetAttribute("target") or targetedBall:GetAttribute("Target") or "")
				if parryLocked[targetedBall] == true then
					if (curTarget ~= "" and curTarget ~= LocalPlayer.Name) or (lockedTimestamp and lockedTimestamp > 0 and (now - lockedTimestamp) > 0.60) then
						parryLocked[targetedBall] = false
						lockTime[targetedBall] = 0
						lastHitTick[targetedBall] = 0
					end
				end
			end
		end

		if parryLocked[ball] == true and prevDist and dist > (prevDist + 2.5) and (now - (lockTime[ball] or 0)) > 0.12 then
			parryLocked[ball] = false
			lockTime[ball] = 0
		end

		-- ค้างอยู่ในวงความเร็วบอลนานเกิน 0.5 วิ -> ยิงรีโมตรัวๆ แบบ 0s
		if isStallingInCircle then
			parryLocked[ball] = false
			if (now - lastParryTime) >= 0.01 then
				lastHitTick[ball] = now
				lastParryTime = now
				FireParry(ball)
				StatusText = string.format("STALL 0s R:%.1f", stallRadius)
			end
			return
		end

		if parryLocked[ball] == true then
			StatusText = "Locked"
			return
		end

		if char:GetAttribute("IS_EVENT_SINGULARITY") == true then
			LastSingularityActiveTime = now
		end
		if (now - LastSingularityActiveTime) <= 0.1 and dist <= 12 and speed <= 8 then
			return
		end

		if not trainingMode and (
			(Cfg.InfinityDet and Det_State.Infinity_Active)
			or (Cfg.ForcefieldDet and Det_State.Forcefield_Active)
			or (Cfg.DeathSlashDet and Det_State.DeathSlash_Active)
		) then
			StatusText = "Skill Guard"
			return
		end

		local isDribble = false
		if Cfg.DribbleDet and not trainingMode then
			local fromAttr = tostring(ball:GetAttribute("from") or "")
			if fromAttr == LocalPlayer.Name then
				isDribble = true
				if not Cfg.ParryOnDribble then
					StatusText = "Dribble Skip"
					return
				end
			end
		end

		if Cfg.BackwardAntiCurve and not isDribble and not trainingMode and speed > 8 and dist > 14 then
			local toMe = (myPos - ballPos).Unit
			if vel.Unit:Dot(toMe) < -0.25 then
				return
			end
		end

		local curving = IsBallCurving(ball, dist, speed, vel, ballPos, myPos)
		if curving then
			StatusText = "Anti-Curve"
			return
		end

		local trigger = false

		if speed >= 795 and Cfg.ProtectionFastBall then
			local pingThresh = math.clamp(ping, 5, 17)
			local skyBuf = vel.Y < -5 and math.max(math.abs(vel.Y) * 0.42, 12) or 0
			local uScale = (Cfg.DistanceTiming or 100) / 100
			local direction = (myPos - ballPos).Unit
			local dotProduct = direction:Dot(vel.Unit)

			if (dist <= ((pingThresh + math.max(speed / (2.4 + math.min(math.max(speed - 9.5, 0), 650) * 0.002), 9.5)) * uScale * 1.18) + skyBuf or tti <= 0.07)
				and (dotProduct > 0.30 or dist <= 36 + skyBuf)
			then
				trigger = true
			end
		end

		if not trigger then
			if trainingMode then
				local trainZone = GetTrainingHitZone(speed, ping)
				if dist <= trainZone or (tti <= 0.065 and dist <= (Cfg.TrainingMaxZone or 16.5)) then
					trigger = true
				end
			elseif dist <= speedProfile.nearDist then
				trigger = true
			elseif Cfg.ParryMode == "Normal" then
				trigger = ParryNormal(dist, speed, ping, playingSide)
			elseif Cfg.ParryMode == "Pro" then
				trigger = ParryPro(dist, speed, ping, playingSide)
			elseif Cfg.ParryMode == "Advance" then
				trigger = ParryAdvance(dist, speed, ping, playingSide)
			end
		end

		local tornado = Workspace:FindFirstChild("Runtime") and Workspace.Runtime:FindFirstChild("Tornado")
		local tornadoTime = tornado and (tornado:GetAttribute("TornadoTime") or 1)
		local isAerodynamic = ball:GetAttribute("AerodynamicTime") or 0

		if not trainingMode and LastFrameTarget[ball] == LocalPlayer.Name and tornado and (now - isAerodynamic) < (tornadoTime + 0.314159) then
			trigger = false
			if not activeParryTasks[ball] then
				parryLocked[ball] = true
				activeParryTasks[ball] = task.delay(0.11, function()
					activeParryTasks[ball] = nil
					if Running and ball and ball.Parent and tostring(ball:GetAttribute("target") or "") == LocalPlayer.Name then
						parryLocked[ball] = false
						FireParry(ball)
					end
				end)
			end
		end

		LastFrameTarget[ball] = target

		if trigger then
			local ballLastFire = lastHitTick[ball] or 0
			local minGap = trainingMode
				and (Cfg.TrainingMinGap or 0.24)
				or math.max(tonumber(Cfg.MinParryGap) or 0.14, (Cfg.cooldowng or 5) * 0.015)

			if (now - lastParryTime) >= 0.05 and (now - ballLastFire) >= minGap then
				parryLocked[ball] = true
				lockTime[ball] = now
				lastHitTick[ball] = now
				lastParryTime = now
				FireParry(ball)
			end
		else
			StatusText = string.format("%s #%s %.0f", trainingMode and "Train" or "Play", tostring(ball.Name), dist)
		end
	end

	if Cfg.ParryLoop == "PreRender" then
		_parryConn = connect(RunService.PreRender, step)
	elseif Cfg.ParryLoop == "Heartbeat" then
		_parryConn = connect(RunService.Heartbeat, step)
	else
		_parryConn = connect(RunService.PreSimulation, step)
	end
end

connect(RunService.Heartbeat, function()
	if not Running or not Cfg.AutoParry then return end
	local ball = GetBall()
	if not ball or not ball.Parent then return end

	local char = GetChar()
	local trainingMode = not isInPlayingSide(char) or isTrainingBall(ball)
	if trainingMode then return end

	local targetAttr = ball:GetAttribute("target") or ball:GetAttribute("Target")
	local isTargetingMe = (tostring(targetAttr or "") == LocalPlayer.Name)
	local tornado = Workspace:FindFirstChild("Runtime") and Workspace.Runtime:FindFirstChild("Tornado")
	local tornadoTime = tornado and (tornado:GetAttribute("TornadoTime") or 1)
	local isAerodynamic = ball:GetAttribute("AerodynamicTime") or 0

	if isTargetingMe and tornado and (os.clock() - isAerodynamic) < (tornadoTime + 0.314159) then
		parryLocked[ball] = true
		Tornado_Time = isAerodynamic
		local hrp = GetHRP(GetChar())
		if hrp then
			local dist = (hrp.Position - ball.Position).Magnitude
			local vel = GetBallVel(ball)
			if (dist <= 15.0 or (vel.Magnitude > 0 and dist / vel.Magnitude <= 0.055)) and (os.clock() - lastParryTime) >= 0.12 then
				parryLocked[ball] = false
				lastParryTime = os.clock()
				lastHitTick[ball] = lastParryTime
				FireParry(ball)
			end
		end
	elseif Tornado_Time then
		parryLocked[ball] = false
		lockTime[ball] = 0
		Tornado_Time = nil
	end
end)

-- ================================================================
-- MINIMAL 2-BUTTON DARK UI
-- ================================================================
local function buildUI()
	local parentGui = CoreGui
	pcall(function()
		if typeof(gethui) == "function" then
			parentGui = gethui()
		end
	end)

	local existing = parentGui:FindFirstChild("KaimookAutoParryUI")
	if existing then existing:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "KaimookAutoParryUI"
	gui.ResetOnSpawn = false
	gui.Parent = parentGui

	local main = Instance.new("Frame")
	main.Size = UDim2.fromOffset(230, 134)
	main.Position = UDim2.new(0, 18, 0.5, -67)
	main.BackgroundColor3 = Color3.fromRGB(15, 15, 17)
	main.BorderSizePixel = 0
	main.Active = true
	main.Draggable = true
	main.Parent = gui
	Instance.new("UICorner", main).CornerRadius = UDim.new(0, 8)

	local stroke = Instance.new("UIStroke", main)
	stroke.Color = Color3.fromRGB(45, 45, 50)
	stroke.Thickness = 1

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -48, 0, 22)
	title.Position = UDim2.fromOffset(10, 5)
	title.BackgroundTransparency = 1
	title.Text = "ᵏᵃⁱᵐᵒᵒᵏ ᵉˣᵉ"
	title.TextColor3 = Color3.fromRGB(250, 250, 250)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 12
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = main

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.fromOffset(20, 20)
	closeBtn.Position = UDim2.new(1, -28, 0, 6)
	closeBtn.BackgroundColor3 = Color3.fromRGB(27, 27, 30)
	closeBtn.Text = "×"
	closeBtn.TextColor3 = Color3.fromRGB(240, 240, 242)
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextSize = 13
	closeBtn.BorderSizePixel = 0
	closeBtn.Parent = main
	Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 5)

	local statusLbl = Instance.new("TextLabel")
	statusLbl.Size = UDim2.new(1, -20, 0, 14)
	statusLbl.Position = UDim2.fromOffset(10, 27)
	statusLbl.BackgroundTransparency = 1
	statusLbl.Text = "Status: Ready | Ping: 0ms"
	statusLbl.TextColor3 = Color3.fromRGB(165, 165, 172)
	statusLbl.Font = Enum.Font.Gotham
	statusLbl.TextSize = 10
	statusLbl.TextXAlignment = Enum.TextXAlignment.Left
	statusLbl.Parent = main

	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Size = UDim2.new(1, -20, 0, 32)
	toggleBtn.Position = UDim2.fromOffset(10, 48)
	toggleBtn.BackgroundColor3 = Color3.fromRGB(75, 130, 220)
	toggleBtn.Text = "Auto Parry: ON"
	toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	toggleBtn.Font = Enum.Font.GothamBold
	toggleBtn.TextSize = 11
	toggleBtn.BorderSizePixel = 0
	toggleBtn.Parent = main
	Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 6)

	local stallBtn = Instance.new("TextButton")
	stallBtn.Size = UDim2.new(1, -20, 0, 32)
	stallBtn.Position = UDim2.fromOffset(10, 88)
	stallBtn.BackgroundColor3 = Color3.fromRGB(27, 27, 30)
	stallBtn.Text = "Stall Spam (0s): ON"
	stallBtn.TextColor3 = Color3.fromRGB(140, 215, 255)
	stallBtn.Font = Enum.Font.GothamBold
	stallBtn.TextSize = 11
	stallBtn.BorderSizePixel = 0
	stallBtn.Parent = main
	Instance.new("UICorner", stallBtn).CornerRadius = UDim.new(0, 6)

	toggleBtn.MouseButton1Click:Connect(function()
		Cfg.AutoParry = not Cfg.AutoParry
		toggleBtn.Text = Cfg.AutoParry and "Auto Parry: ON" or "Auto Parry: OFF"
		toggleBtn.BackgroundColor3 = Cfg.AutoParry and Color3.fromRGB(75, 130, 220) or Color3.fromRGB(45, 45, 50)
		StartParryLoop()
	end)

	stallBtn.MouseButton1Click:Connect(function()
		Cfg.StallSpam = not Cfg.StallSpam
		stallBtn.Text = Cfg.StallSpam and "Stall Spam (0s): ON" or "Stall Spam (0s): OFF"
		stallBtn.TextColor3 = Cfg.StallSpam and Color3.fromRGB(140, 215, 255) or Color3.fromRGB(165, 165, 172)
	end)

	closeBtn.MouseButton1Click:Connect(function()
		if _G.KAIMOOK_AUTOPARRY_UNLOAD then
			pcall(_G.KAIMOOK_AUTOPARRY_UNLOAD)
		end
	end)

	task.spawn(function()
		while Running and gui.Parent do
			statusLbl.Text = string.format("Status: %s | Ping: %dms", StatusText, math.floor(GetPing() + 0.5))
			task.wait(0.25)
		end
	end)

	_G.KAIMOOK_AUTOPARRY_UNLOAD = function()
		Running = false
		if charAttrConn then
			pcall(function() charAttrConn:Disconnect() end)
			charAttrConn = nil
		end
		if _parryConn then _parryConn:Disconnect(); _parryConn = nil end
		for _, t in pairs(activeParryTasks) do
			pcall(function() task.cancel(t) end)
		end
		table.clear(activeParryTasks)
		for ball in pairs(Is_Curved_Data) do
			clearBallState(ball)
		end
		for _, c in ipairs(Connections) do
			pcall(function() c:Disconnect() end)
		end
		table.clear(Connections)
		if _G._KAIMOOK_PRY_DESTROY then pcall(_G._KAIMOOK_PRY_DESTROY) end
		if gui and gui.Parent then gui:Destroy() end
	end
end

_PryEngine.resolve_refs(true)
StartParryLoop()
buildUI()
