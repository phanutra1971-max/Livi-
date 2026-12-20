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

-- ============================================================
-- CONFIG: NO-TURN AUTO PARRY + LOBBY-LOCKED REMOTE + TTI ENGINE
-- ============================================================
local ParryConfig = {
	-- รูปพื้นหลังปุ่ม (ใส่ rbxassetid://... หรือลิงก์รูปเองได้เลย)
	BackgroundImageUrl = "https://i.postimg.cc/nhLzvzQJ/Screenshot-20261219-131743.jpg",
	BackgroundImageTransparency = 0.45,
	BackgroundScaleType = Enum.ScaleType.Crop,

	Enabled = true,
	AutoCurveEnabled = true,
	TrainingFallbackKeypress = true,
	TrainingCooldown = 0.015,
	ParryMode = "Remote",             -- "Remote" | "Keypress" | "Both"
	Accuracy = 72,                    -- 1 - 100
	BlockKey = Enum.KeyCode.F,
	ParryMinInterval = 0.0012,

	-- เงื่อนไขรีเซ็ตสถานะ BallGate กรณีบอลยังเล็งเราอยู่
	RetargetFallbackTime = 0.38,
	MultiBallResetWindow = 0.16,

	-- Animation Grab ตอน Parry (ไม่รันตอนกด SPAM)
	GrabAnimEnabled = true,
	GrabAnimationId = "rbxassetid://14909890816",
	GrabAnimCooldown = 0.08,

	-- Curve แบบไม่หันกล้อง: บอลช้าตีตรง / บอลเร็วสุ่มโค้ง
	SlowBallSpeedThreshold = 450,
	CurveSideAngle = 0.68,
	CurveLiftAngle = 0.86,
	CurveJitter = 0.28,
	SnapWhenBallSpeedOver = 450,
	SnapWhenDistUnder = 22,

	-- ระบบแก้ตอนเผลอโดนจอแล้วบล็อกติดคูลดาวน์
	CooldownRecoverEnabled = true,
	CooldownRecoverMaxWait = 2.2,

	-- ระบบตอน "เรา" ใช้สกิล Slashes of Fury เอง
	PauseAutoParryDuringSelfFury = true,
	SelfFuryAutoHitEnabled = true,
	SelfFuryContactRadius = 5.5,
	SelfFuryInterval = 0.045,
	SelfFuryTotalHits = 35,
	SelfFuryMaxFallbackSec = 4.5,

	-- ระบบ Pre-Click
	PreClickEnabled = true,
	PreClickMinBallSpeed = 150,
	PreClickPlayerRadius = 10,
	PreClickBallDist = 36,
	PreClickCooldown = 0.10,

	-- ระบบ Anti-Dribble
	AntiDribbleEnabled = true,
	AntiDribbleRange = 26,
	AntiDribbleDelay = 0.11,
	AntiDribbleCooldown = 0.30,

	-- ระบบ Cooldown Protection
	CooldownProtectionEnabled = true,
	CooldownBlockThreshold = 0.40,
	PanicCloseDistance = 23.0,
	MaxImpactTimeSec = 0.24,
	CooldownAbilityDebounce = 0.22,
	CooldownAbilityKey = Enum.KeyCode.Q,
	CooldownTrackWindow = 2.2,

	-- ระบบกัน Phantom
	AntiPhantomDashEnabled = true,
	OnlyWhenPhantomInLobby = true,
	DashStuds = 3.2,
	MaxEngageDistance = 12,
	FreezePrevSpeedThreshold = 190,
	FreezeStopSpeedThreshold = 3,
	DashCooldown = 0.30,

	-- ระบบกัน Slashes of Fury ของศัตรู
	FuryTriggerEnabled = true,
	FuryTargetHitCount = 34,
	FuryMaxDistance = 22,
	FuryHitStep = 1,
	FuryHitCooldown = 0,
	FuryHoldSpeedOffset = 40,
	FuryBurstCount = 5,
	FuryBurstInterval = 0,
	FuryActiveGraceWindow = 0,
	FuryHoldAfterEnd = 0,

	-- ปุ่ม Spam
	SpamEnabled = false,
	SpamInterval = 0.015,
}

local function normalizeImageAsset(url)
	if type(url) ~= "string" then return "" end
	local trimmed = url:match("^%s*(.-)%s*$")
	if trimmed == "" then return "" end
	if trimmed:match("^rbxassetid://") or trimmed:match("^rbxasset://") then
		return trimmed
	end
	local assetId = trimmed:match("[?&]id=(%d+)") or trimmed:match("(%d+)$")
	if assetId then
		return "rbxassetid://" .. assetId
	end
	return trimmed
end

local State = {
	divisorMultiplier = 1.0,
	parries = 0,
	lastParryClock = 0,
	lastParryAttemptClock = 0,
	lastTrainingFireClock = 0,
	lastCooldownAbilityClock = 0,
	lastPreClickClock = 0,
	lastAntiDribbleClock = 0,
	waitingCooldownRecover = false,
	cooldownRecoverStarted = 0,
	tornadoTime = tick(),
	infinityActive = false,
	deathslashActive = false,
	timeholeActive = false,
	slashesoffuryActive = false,
	selfFuryStartedAt = 0,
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
	parryExhaustedUntil = 0,
	lastParriedTime = 0,
	conn = nil,
	furyConn = nil,
	furyRemovingConn = nil,
	spamTask = nil,
}

local rng = Random.new()
local Alive = Workspace:FindFirstChild("Alive") or Workspace:WaitForChild("Alive")
local Runtime = Workspace:FindFirstChild("Runtime") or Workspace:WaitForChild("Runtime")

local function getCharacterRoot(char)
	if not char then return nil end
	return char.PrimaryPart or char:FindFirstChild("HumanoidRootPart")
end

-- ============================================================
-- MATCH / TRAINING ZONE GUARD (อ้างอิง ServerInfo + Balls)
-- ============================================================
local function getServerInfoBool(name)
	local serverInfo = ReplicatedStorage:FindFirstChild("ServerInfo")
	local val = serverInfo and serverInfo:FindFirstChild(name)
	return (val and val:IsA("BoolValue") and val.Value == true) or false
end

local function hasRealBallInMatch()
	local ballsFolder = Workspace:FindFirstChild("Balls")
	if not ballsFolder then return false end
	for _, ball in ipairs(ballsFolder:GetChildren()) do
		if ball:GetAttribute("realBall") then
			return true
		end
	end
	return false
end

local function hasTrainingBallActive()
	local trainingFolder = Workspace:FindFirstChild("TrainingBalls")
	if not trainingFolder then return false end
	for _, inst in ipairs(trainingFolder:GetChildren()) do
		if inst:IsA("BasePart") then
			return true
		end
	end
	return false
end

local function isInMatchOrTraining()
	local char = LocalPlayer.Character
	local root = getCharacterRoot(char)
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not root or not hum or hum.Health <= 0 then
		return false
	end

	if hasTrainingBallActive() or getServerInfoBool("isTrainingMatch") then
		return true
	end

	local inAlive = (Alive ~= nil and char.Parent == Alive)
	if inAlive and hasRealBallInMatch() then
		return true
	end

	return getServerInfoBool("isRankedMatch") or getServerInfoBool("isDuelMatchServer")
end

local function canRemoteFire()
	return ParryConfig.Enabled and isInMatchOrTraining()
end

-- ============================================================
-- SELF SLASHES OF FURY STATE
-- ============================================================
local function stopSelfFuryState()
	State.slashesoffuryActive = false
	State.selfFuryStartedAt = 0
	State.selfFuryContactTriggered = false
	State.selfFuryBarrageActive = false
end

local function isSelfFuryStillActive()
	if not State.slashesoffuryActive and not State.selfFuryBarrageActive then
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
	if State.selfFuryStartedAt > 0 and (os.clock() - State.selfFuryStartedAt) > (ParryConfig.SelfFuryMaxFallbackSec or 4.5) then
		return false
	end
	return true
end

local function shouldPauseAutoParryForSelfFury()
	if not ParryConfig.PauseAutoParryDuringSelfFury then
		return false
	end
	if not isSelfFuryStillActive() then
		if State.slashesoffuryActive or State.selfFuryBarrageActive then
			stopSelfFuryState()
		end
		return false
	end
	return true
end

local function beginSelfFuryWindow()
	State.slashesoffuryActive = true
	if State.selfFuryStartedAt == 0 then
		State.selfFuryStartedAt = os.clock()
	end
	State.selfFuryContactTriggered = false
	State.selfFuryBarrageActive = false
end

-- ============================================================
-- GRABPARRY ANIMATION RUNNER
-- ============================================================
local _GrabParryTrack = nil
local _GrabParryChar = nil
local _LastGrabParryClock = 0

local function playGrabParryAnimation()
	if not ParryConfig.GrabAnimEnabled then return end
	local now = os.clock()
	if (now - _LastGrabParryClock) < (ParryConfig.GrabAnimCooldown or 0.08) then
		return
	end
	_LastGrabParryClock = now

	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local animator = hum and (hum:FindFirstChildOfClass("Animator") or hum)
	if not animator then return end

	pcall(function()
		if _GrabParryChar ~= char or not _GrabParryTrack then
			if _GrabParryTrack then
				pcall(function()
					_GrabParryTrack:Stop(0.02)
					_GrabParryTrack:Destroy()
				end)
			end
			local anim = Instance.new("Animation")
			anim.AnimationId = ParryConfig.GrabAnimationId
			_GrabParryTrack = animator:LoadAnimation(anim)
			_GrabParryTrack.Priority = Enum.AnimationPriority.Action4
			_GrabParryChar = char
		end
		if _GrabParryTrack.IsPlaying then
			_GrabParryTrack:Stop(0.01)
		end
		_GrabParryTrack:Play(0.01, 1, 1.25)
	end)
end

-- ============================================================
-- FLOATING TOGGLE BUTTON + SPAM BUTTON
-- ============================================================
local syncSpamVisual = nil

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

	local oldGui = parentGui:FindFirstChild("รักไข่APmook")
	if oldGui then oldGui:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "รักไข่APmook"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 10000
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = parentGui

	local bgAsset = normalizeImageAsset(ParryConfig.BackgroundImageUrl)

	local function attachBackground(parentButton, cornerRadius)
		local bg = Instance.new("ImageLabel")
		bg.Name = "BackgroundImage"
		bg.Size = UDim2.fromScale(1, 1)
		bg.Position = UDim2.fromScale(0, 0)
		bg.BackgroundTransparency = 1
		bg.Image = bgAsset
		bg.ImageTransparency = tonumber(ParryConfig.BackgroundImageTransparency) or 0.25
		bg.ScaleType = ParryConfig.BackgroundScaleType or Enum.ScaleType.Crop
		bg.Visible = (bgAsset ~= "")
		bg.ZIndex = 0
		bg.Parent = parentButton
		Instance.new("UICorner", bg).CornerRadius = cornerRadius
		return bg
	end

	local btn = Instance.new("TextButton")
	btn.Name = "ToggleBtn"
	btn.Size = UDim2.fromOffset(58, 58)
	btn.Position = UDim2.new(0.03, 0, 0.5, 0)
	btn.AnchorPoint = Vector2.new(0, 0.5)
	btn.BackgroundColor3 = ParryConfig.Enabled and Color3.fromRGB(18, 38, 28) or Color3.fromRGB(36, 20, 24)
	btn.BackgroundTransparency = 0.65
	btn.Text = ParryConfig.Enabled and "ON" or "OFF"
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 15
	btn.TextColor3 = ParryConfig.Enabled and Color3.fromRGB(110, 255, 165) or Color3.fromRGB(255, 110, 130)
	btn.ZIndex = 2
	btn.Active = true
	btn.Draggable = true
	btn.AutoButtonColor = true
	btn.Parent = gui
	Instance.new("UICorner", btn).CornerRadius = UDim.new(1, 0)
	attachBackground(btn, UDim.new(1, 0))

	local stroke = Instance.new("UIStroke")
	stroke.Color = ParryConfig.Enabled and Color3.fromRGB(110, 255, 165) or Color3.fromRGB(255, 110, 130)
	stroke.Thickness = 2.5
	stroke.Transparency = 0.65
	stroke.Parent = btn

	local spamBtn = Instance.new("TextButton")
	spamBtn.Name = "SpamBtn"
	spamBtn.Size = UDim2.fromOffset(74, 36)
	spamBtn.Position = UDim2.new(0.03, 0, 0.59, 0)
	spamBtn.AnchorPoint = Vector2.new(0, 0.5)
	spamBtn.BackgroundColor3 = Color3.fromRGB(36, 22, 28)
	spamBtn.BackgroundTransparency = 0.25
	spamBtn.Text = "SPAM: OFF"
	spamBtn.Font = Enum.Font.GothamBlack
	spamBtn.TextSize = 11
	spamBtn.TextColor3 = Color3.fromRGB(255, 130, 145)
	spamBtn.ZIndex = 2
	spamBtn.Active = true
	spamBtn.Draggable = true
	spamBtn.Parent = gui
	Instance.new("UICorner", spamBtn).CornerRadius = UDim.new(0, 10)
	attachBackground(spamBtn, UDim.new(0, 10))

	syncSpamVisual = function()
		if ParryConfig.SpamEnabled then
			spamBtn.Text = "SPAM: ON"
			spamBtn.TextColor3 = Color3.fromRGB(120, 255, 180)
			spamBtn.BackgroundColor3 = Color3.fromRGB(18, 46, 34)
		else
			spamBtn.Text = "SPAM: OFF"
			spamBtn.TextColor3 = Color3.fromRGB(255, 130, 145)
			spamBtn.BackgroundColor3 = Color3.fromRGB(36, 22, 28)
		end
	end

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
			ParryConfig.SpamEnabled = false
			syncSpamVisual()
			stopSelfFuryState()
			State.waitingCooldownRecover = false
			State.phantomDashedInPulse = false
		end
		syncBtnVisual()
	end)

	spamBtn.MouseButton1Click:Connect(function()
		if not isInMatchOrTraining() then
			ParryConfig.SpamEnabled = false
			syncSpamVisual()
			return
		end
		ParryConfig.SpamEnabled = not ParryConfig.SpamEnabled
		syncSpamVisual()
	end)
end)
-- ============================================================
-- BALLGATE & DIVISOR
-- ============================================================
local BallGate = {}
local Fury_State = {}

local function getBallGate(ball)
	local entry = BallGate[ball]
	if not entry then
		entry = { flag = 0, hitAt = 0, prevSpeed = 0 }
		BallGate[ball] = entry
	end
	return entry
end

local function updateBallGate(ball, targetName)
	local entry = getBallGate(ball)
	if targetName ~= LocalPlayer.Name then
		if entry.flag ~= 0 then entry.flag = 0 end
		return entry
	end
	if entry.flag == 1 and (tick() - entry.hitAt) >= ParryConfig.RetargetFallbackTime then
		entry.flag = 0
	end
	return entry
end

local function resetAllBallGatesToReady()
	for _, entry in pairs(BallGate) do
		entry.flag = 0
	end
end

local function hookBallTargetReset(ball)
	if not ball or ball:GetAttribute("_GateHooked") then return end
	ball:SetAttribute("_GateHooked", true)
	ball:GetAttributeChangedSignal("target"):Connect(function()
		local t = ball:GetAttribute("target")
		if t ~= LocalPlayer.Name then
			getBallGate(ball).flag = 0
		end
	end)
	ball.Destroying:Connect(function()
		BallGate[ball] = nil
	end)
end

local function updateDivisor()
	State.divisorMultiplier = 0.72 + (math.clamp(ParryConfig.Accuracy, 1, 100) - 1) * (0.88 / 99)
end
updateDivisor()

-- ============================================================
-- COOLDOWN CHECK & RECOVER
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
	if not ParryConfig.Enabled or not ParryConfig.CooldownRecoverEnabled then return end
	if isBlockInCooldown() then
		State.waitingCooldownRecover = true
		State.cooldownRecoverStarted = os.clock()
	end
end

local function updateCooldownRecoverState()
	if not State.waitingCooldownRecover then return end
	if not ParryConfig.Enabled or not ParryConfig.CooldownRecoverEnabled then
		State.waitingCooldownRecover = false
		return
	end
	local now = os.clock()
	if (now - (State.cooldownRecoverStarted or now)) > (ParryConfig.CooldownRecoverMaxWait or 2.2) then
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
	if gameProcessed then markTouchOrBlockCooldownCheck() end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if input.UserInputType == Enum.UserInputType.Touch then
		markTouchOrBlockCooldownCheck()
	elseif input.KeyCode == ParryConfig.BlockKey and not gameProcessed then
		markTouchOrBlockCooldownCheck()
	end
end)

-- ============================================================
-- PHANTOM SKILL SCANNER & DASH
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
	if (now - State.lastPhantomScan) < 0.20 then return State.phantomDetected end
	State.lastPhantomScan = now

	if Runtime then
		for _, obj in ipairs(Runtime:GetChildren()) do
			if obj.Name == "maxTransmission" or obj.Name == "transmissionpart" or looksLikePhantom(obj.Name) then
				State.phantomDetected = true
				return true
			end
		end
	end

	local attrKeys = { "EquippedAbility", "CurrentlyEquippedAbility", "Ability", "ActiveAbility", "Skill", "CurrentAbility" }
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			for _, key in ipairs(attrKeys) do
				if looksLikePhantom(plr:GetAttribute(key)) then
					State.phantomDetected = true
					return true
				end
			end
		end
	end

	State.phantomDetected = false
	return false
end

local function tryAntiPhantomDash(ball, speed, gate)
	if not ParryConfig.AntiPhantomDashEnabled or not ParryConfig.Enabled then return end
	if shouldPauseAutoParryForSelfFury() then return end
	if ParryConfig.OnlyWhenPhantomInLobby and not scanForPhantomInLobby() then return end

	local now = tick()
	if (now - State.lastDashTime) < ParryConfig.DashCooldown then return end

	local prevSpeed = gate.prevSpeed or 0
	local suddenStop = (prevSpeed >= ParryConfig.FreezePrevSpeedThreshold) and (speed <= ParryConfig.FreezeStopSpeedThreshold)
	if not suddenStop then return end

	local char = LocalPlayer.Character
	local root = getCharacterRoot(char)
	if not root then return end

	local delta = ball.Position - root.Position
	local dist = delta.Magnitude
	if dist <= 0.5 or dist > ParryConfig.MaxEngageDistance then return end

	local stepDist = math.min(ParryConfig.DashStuds, dist)
	local nextPos = root.Position + (delta.Unit * stepDist)
	local lookCF = CFrame.lookAt(nextPos, Vector3.new(ball.Position.X, nextPos.Y, ball.Position.Z))

	State.lastDashTime = now
	State.phantomDashedInPulse = true
	pcall(function()
		root.AssemblyLinearVelocity = Vector3.zero
		if char.PrimaryPart then char:PivotTo(lookCF) else root.CFrame = lookCF end
	end)
end

-- ============================================================
-- PRY REMOTE SYSTEM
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
	if type(val) ~= "table" then return val, nil, false end
	local s4 = rawget(val, 4)
	if s4 ~= nil then return s4, 4, true end
	for k, v in pairs(val) do
		if v ~= nil then return v, k, true end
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
	if not pryMod or not pryMod:IsA("ModuleScript") then return nil end
	local okReq, pryReq = prySafeRequire(pryMod)
	if not okReq or type(pryReq) ~= "function" then return nil end
	local _, u5 = pryFindTop(pryReq)
	if not u5 then return nil end

	cachedPry = {
		pryMod = pryMod, birMod = birMod, u5 = u5,
		boxSeq = rawget(u5, 1), xorBuf = rawget(u5, 2), boxK1 = rawget(u5, 3), boxK2 = rawget(u5, 4),
		serializeArgs = rawget(u5, 5), toBase32 = rawget(u5, 6), blake2sMac = rawget(u5, 7),
		fmtMsg = rawget(u5, 8), randBuf = rawget(u5, 9), reorder = rawget(u5, 10), remoteBox = rawget(u5, 13),
	}
	return cachedPry
end

local cachedBall2Flag = nil
local lastBall2Check = 0

local function pryUsesBall2()
	local now = os.clock()
	if cachedBall2Flag ~= nil and (now - lastBall2Check) < 2.0 then return cachedBall2Flag end
	lastBall2Check = now
	local sharedFolder = ReplicatedStorage:FindFirstChild("Shared")
	local mod = sharedFolder and sharedFolder:FindFirstChild("UseBall2")
	if not mod then cachedBall2Flag = false return false end
	local ok, res = prySafeRequire(mod)
	if not ok then cachedBall2Flag = false return false end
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
		if okN and type(name) == "string" and #name > 0 then arg = name end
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
				if packed[i + 1] ~= nil then trimmed = i break end
			end
			if trimmed > 0 then
				local out = table.create(trimmed)
				for i = 1, trimmed do out[i] = packed[i + 1] end
				return out, trimmed
			end
		end
	end
	return { nextSeq, mac, ser, ts }, 4
end

function PryRemote.fire(curveCF)
	if not canRemoteFire() then return false end

	local refs = PryRemote.resolve(false)
	if not refs then return false end
	local _, seqIdx = pryReadBox(refs.boxSeq)
	local k1Buf, k1Idx = pryReadBox(refs.boxK1)
	local k2Buf, k2Idx = pryReadBox(refs.boxK2)
	local remoteRaw = pryReadBox(refs.remoteBox)

	if type(refs.boxSeq) ~= "table" or not pryIsBuffer(k1Buf) or not pryIsBuffer(k2Buf)
		or pryTypeOf(remoteRaw) ~= "Instance" or not remoteRaw:IsA("RemoteEvent")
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
		if Alive and cam then
			for _, child in ipairs(Alive:GetChildren()) do
				if child:IsA("Model") then
					local hrp = child:FindFirstChild("HumanoidRootPart")
					if hrp and hrp:IsA("BasePart") then
						local okSp, sp = pcall(function() return cam:WorldToScreenPoint(hrp.Position) end)
						if okSp and pryTypeOf(sp) == "Vector3" then
							targets[child.Name] = sp
						end
					end
				end
			end
		end
		payloadArgs = { 0.5, camCF, targets, mouseVec, false }
		payloadN = 5
	end

	local okKey, key32 = pcall(refs.xorBuf, k1Buf, k2Buf)
	if not okKey or not pryIsBuffer(key32) then return false end
	local prevSeq = tonumber(rawget(refs.boxSeq, seqIdx or 4)) or 0
	local nextSeq = prevSeq + 1
	local ts = math.floor(Workspace:GetServerTimeNow() * 100)
	local okSer, ser = pcall(refs.serializeArgs, table.unpack(payloadArgs, 1, payloadN))
	if not okSer or type(ser) ~= "string" then return false end
	local okMsg, msg = pcall(refs.fmtMsg, nextSeq, ts, "OK", ser)
	if not okMsg or type(msg) ~= "string" then return false end
	local okDigest, digest32 = pcall(refs.blake2sMac, key32, msg)
	if not okDigest or not pryIsBuffer(digest32) then return false end
	local okMac, mac = pcall(refs.toBase32, digest32)
	if not okMac or type(mac) ~= "string" then return false end
	local okRand, r32 = pcall(refs.randBuf, 32)
	if not okRand or not pryIsBuffer(r32) then return false end
	local okNewK1, newK1 = pcall(refs.xorBuf, key32, r32)
	if not okNewK1 or not pryIsBuffer(newK1) then return false end

	local headerArgs, headerCount = pryPackHeader(refs.reorder, nextSeq, ts, mac, ser)
	local totalCount = headerCount + payloadN
	local fireArgs = table.create(totalCount)
	for i = 1, headerCount do fireArgs[i] = headerArgs[i] end
	for i = 1, payloadN do fireArgs[headerCount + i] = payloadArgs[i] end

	local fireOk = pcall(function()
		remoteRaw:FireServer(table.unpack(fireArgs, 1, totalCount))
	end)
	if fireOk then
		rawset(refs.boxSeq, seqIdx or 4, nextSeq)
		rawset(refs.boxK1, k1Idx or 4, newK1)
		rawset(refs.boxK2, k2Idx or 4, r32)
		prySyncInputReport(refs.birMod)
		return true
	end
	return false
end

task.spawn(function() PryRemote.resolve(true) end)

-- ============================================================
-- BALL & NO-TURN CURVE + TTI ENGINE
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

local function getRealBall()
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

local function findTrainingBall()
	local trainingFolder = Workspace:FindFirstChild("TrainingBalls")
	if not trainingFolder then return nil end
	for _, inst in ipairs(trainingFolder:GetChildren()) do
		if inst:IsA("BasePart") and inst:GetAttribute("realBall") then
			inst.CanCollide = false
			return inst
		end
	end
	for _, inst in ipairs(trainingFolder:GetChildren()) do
		if inst:IsA("BasePart") then
			inst.CanCollide = false
			return inst
		end
	end
	return nil
end

local function getCurrentBallSpeed()
	local ball = getRealBall() or findTrainingBall()
	if not ball then return 0 end
	local _, spd = getBallVelocityAndSpeed(ball)
	return spd
end

local function getBestTargetInfo(cam, rootPos)
	local bestPart = nil
	local bestScore = math.huge
	local mouseLoc = (not isMobile) and UserInputService:GetMouseLocation() or nil
	local screenCenter = cam and Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y * 0.5) or Vector2.zero

	if Alive then
		for _, entity in ipairs(Alive:GetChildren()) do
			if entity:IsA("Model") and entity ~= LocalPlayer.Character then
				local hum = entity:FindFirstChildOfClass("Humanoid")
				if hum and hum.Health <= 0 then continue end
				local part = entity.PrimaryPart or entity:FindFirstChild("HumanoidRootPart") or entity:FindFirstChild("Head")
				if part and part:IsA("BasePart") then
					local worldDist = (part.Position - rootPos).Magnitude
					if worldDist <= 280 then
						local score = worldDist
						if cam then
							local sp, onScreen = cam:WorldToScreenPoint(part.Position)
							if onScreen and sp.Z > 0 then
								local refPos = mouseLoc or screenCenter
								local pixelDist = (Vector2.new(sp.X, sp.Y) - refPos).Magnitude
								score = worldDist * 0.55 + (pixelDist * 0.08)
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
		end
	end

	if bestPart then
		local vel = bestPart.AssemblyLinearVelocity
		local flatVel = Vector3.new(vel.X, 0, vel.Z)
		local dist = (bestPart.Position - rootPos).Magnitude
		local leadTime = math.clamp(dist / 170, 0.02, 0.2)
		return bestPart.Position + (flatVel * leadTime), dist, true
	end

	local fallbackPos = rootPos + ((cam and cam.CFrame.LookVector) or Vector3.zAxis) * 100
	return fallbackPos, (fallbackPos - rootPos).Magnitude, false
end

local function computeCurveCFrame(activeBallSpeed)
	local cam = Workspace.CurrentCamera
	local root = getCharacterRoot(LocalPlayer.Character)
	local rootPos = root and root.Position or (cam and cam.CFrame.Position) or Vector3.zero
	local originPos = rootPos
	local camLook = (cam and cam.CFrame.LookVector) or (root and root.CFrame.LookVector) or Vector3.zAxis

	local targetPos, targetDist, hasTarget = getBestTargetInfo(cam, rootPos)
	local baseDir = hasTarget and (targetPos - originPos) or camLook
	if baseDir.Magnitude < 1e-3 then baseDir = camLook end
	baseDir = baseDir.Unit

	local ballSpeed = tonumber(activeBallSpeed)
	if not ballSpeed or ballSpeed <= 0 then
		ballSpeed = getCurrentBallSpeed()
	end

	local slowThreshold = tonumber(ParryConfig.SlowBallSpeedThreshold) or 85
	if (not ParryConfig.AutoCurveEnabled) or (ballSpeed < slowThreshold) then
		local jitter = Vector3.new(
			rng:NextNumber(-0.03, 0.03),
			rng:NextNumber(-0.015, 0.03),
			rng:NextNumber(-0.03, 0.03)
		)
		local straightDir = (baseDir + jitter).Unit
		return CFrame.lookAt(originPos, originPos + straightDir * math.clamp(targetDist + 20, 40, 220))
	end

	if ballSpeed >= (ParryConfig.SnapWhenBallSpeedOver or 450) or targetDist <= (ParryConfig.SnapWhenDistUnder or 22) then
		return CFrame.lookAt(originPos, originPos + baseDir * math.clamp(targetDist + 20, 40, 220))
	end

	local flatDir = Vector3.new(baseDir.X, 0, baseDir.Z)
	if flatDir.Magnitude < 1e-3 then flatDir = Vector3.new(camLook.X, 0, camLook.Z) end
	if flatDir.Magnitude < 1e-3 then flatDir = Vector3.zAxis else flatDir = flatDir.Unit end

	local rightVec = Vector3.yAxis:Cross(flatDir)
	if rightVec.Magnitude < 1e-3 then rightVec = Vector3.xAxis else rightVec = rightVec.Unit end

	local j = ParryConfig.CurveJitter or 0.28
	local sideAmt = rng:NextNumber(0.35, 0.95) * ((ParryConfig.CurveSideAngle or 0.58) / 0.58)
	local liftAmt = rng:NextNumber(0.45, 1.15) * ((ParryConfig.CurveLiftAngle or 0.86) / 0.86)
	local modeRoll = rng:NextInteger(1, 6)

	local finalDir = flatDir
	if modeRoll == 1 then
		finalDir = (flatDir + rightVec * sideAmt + Vector3.new(0, liftAmt * 0.45, 0)).Unit
	elseif modeRoll == 2 then
		finalDir = (flatDir - rightVec * sideAmt + Vector3.new(0, liftAmt * 0.45, 0)).Unit
	elseif modeRoll == 3 then
		local backSign = (rng:NextInteger(0, 1) == 0) and -1 or 1
		finalDir = (-flatDir + rightVec * (rng:NextNumber(0.08, 0.32) * backSign) + Vector3.new(0, liftAmt * 0.3, 0)).Unit
	elseif modeRoll == 4 then
		finalDir = (flatDir + rightVec * rng:NextNumber(-0.08, 0.08)).Unit
	elseif modeRoll == 5 then
		finalDir = (flatDir + Vector3.new(0, liftAmt, 0) + rightVec * rng:NextNumber(-j, j)).Unit
	else
		local s = (rng:NextInteger(0, 1) == 0) and -1 or 1
		finalDir = (flatDir + rightVec * (sideAmt * 0.75 * s) + Vector3.new(0, liftAmt * 0.85, 0)).Unit
	end

	return CFrame.lookAt(originPos, originPos + finalDir * 140)
end

local function getPingMs()
	local ping = 50
	pcall(function() ping = tonumber(Stats.Network.ServerStatsItem["Data Ping"]:GetValue()) or 50 end)
	return math.clamp(ping, 1, 500)
end

local function isBallCurved()
	local ball = getRealBall()
	if not ball then return false end
	local zoomies = ball:FindFirstChild("zoomies")
	if not zoomies then return false end
	local velocity = zoomies.VectorVelocity
	local speed = velocity.Magnitude
	if speed < 1 then return false end
	local char = LocalPlayer.Character
	local root = getCharacterRoot(char)
	if not root then return false end

	local pos = root.Position
	local dir = (pos - ball.Position).Unit
	local dot = dir:Dot(velocity.Unit)
	local ping = getPingMs() / 1000
	local dist = (pos - ball.Position).Magnitude
	local reachTime = dist / speed - ping
	local dotThreshold = math.clamp(0.55 - (ping * 0.75), -1, 0.45)
	local distThreshold = 15 - math.min(dist / 1000, 15) + math.min(speed / 100, 45)
	local radians = math.asin(math.clamp(dot, -1, 1))

	State.lerpRadians = State.lerpRadians + (radians - State.lerpRadians) * 0.85
	if State.lerpRadians < 0.016 then State.lastWarping = tick() end
	if dist < (distThreshold * 0.85) then return false end
	if (tick() - State.lastWarping) < (reachTime / 1.4) then return true end
	if (tick() - State.curving) < (reachTime / 1.1) then return true end
	return dot < dotThreshold
end

local function pressKeyFallback()
	if not canRemoteFire() then return false end
	if isMobile then
		local cam = Workspace.CurrentCamera
		local vp = cam and cam.ViewportSize
		if vp then
			VirtualInputManager:SendTouchEvent(10, 0, vp.X * 0.5, vp.Y * 0.5)
			VirtualInputManager:SendTouchEvent(10, 2, vp.X * 0.5, vp.Y * 0.5)
			return true
		end
	end
	VirtualInputManager:SendKeyEvent(true, ParryConfig.BlockKey, false, game)
	VirtualInputManager:SendKeyEvent(false, ParryConfig.BlockKey, false, game)
	return true
end

local function fireParryAction(customCF, ballSpeed, skipAnim)
	if not canRemoteFire() then return false end
	local now = os.clock()
	local minGap = tonumber(ParryConfig.ParryMinInterval) or 0
	if minGap > 0 and (now - (State.lastParryClock or 0)) < minGap then return false end
	State.lastParryClock = now
	State.lastParryAttemptClock = now

	if not skipAnim then
		task.spawn(playGrabParryAnimation)
	end

	local curveCF = customCF or computeCurveCFrame(ballSpeed)
	local mode = ParryConfig.ParryMode
	local fired = false
	if mode == "Remote" or mode == "Both" then fired = PryRemote.fire(curveCF) or fired end
	if mode == "Keypress" or mode == "Both" then fired = pressKeyFallback() or fired end
	if not fired and mode == "Remote" then fired = pressKeyFallback() end
	return fired
end

local function fireEmergencyAbility()
	if not canRemoteFire() or shouldPauseAutoParryForSelfFury() then return false end
	local now = os.clock()
	if (now - (State.lastCooldownAbilityClock or 0)) < (ParryConfig.CooldownAbilityDebounce or 0.22) then return false end
	State.lastCooldownAbilityClock = now
	local used = false
	pcall(function()
		local abRemote = ReplicatedStorage:FindFirstChild("Remotes") and ReplicatedStorage.Remotes:FindFirstChild("AbilityButtonPress")
		if abRemote then
			if abRemote:IsA("RemoteEvent") then abRemote:FireServer(); used = true
			elseif abRemote:IsA("BindableEvent") then abRemote:Fire(); used = true end
		end
	end)
	if not used then
		pcall(function()
			local key = ParryConfig.CooldownAbilityKey or Enum.KeyCode.Q
			VirtualInputManager:SendKeyEvent(true, key, false, game)
			task.delay(0.02, function() pcall(function() VirtualInputManager:SendKeyEvent(false, key, false, game) end) end)
			used = true
		end)
	end
	return used
end

local function runCooldownProtection(ball, distance, parryAccuracy)
	if not ParryConfig.CooldownProtectionEnabled or not canRemoteFire() or shouldPauseAutoParryForSelfFury() then return false end
	if not ball or ball:GetAttribute("target") ~= LocalPlayer.Name then return false end
	local _, speed = getBallVelocityAndSpeed(ball)
	local tti = speed > 1 and (distance / speed) or math.huge
	local closeDist = math.max(ParryConfig.PanicCloseDistance or 23.0, (parryAccuracy or 0) * 0.85)
	if not ((distance <= closeDist) or (tti <= (ParryConfig.MaxImpactTimeSec or 0.24))) then return false end
	if isBlockInCooldown() or State.waitingCooldownRecover or os.clock() <= (State.parryExhaustedUntil or 0) then
		return fireEmergencyAbility()
	end
	return false
end

-- ============================================================
-- PRE-CLICK & ANTI-DRIBBLE
-- ============================================================
local function runPreClickCheck(root)
	if not ParryConfig.PreClickEnabled or not canRemoteFire() or shouldPauseAutoParryForSelfFury() then return end
	local now = os.clock()
	if (now - (State.lastPreClickClock or 0)) < (ParryConfig.PreClickCooldown or 0.10) then return end

	local nearPlayer = false
	for _, item in ipairs(refreshAliveTargets()) do
		if item.part and (item.part.Position - root.Position).Magnitude <= (ParryConfig.PreClickPlayerRadius or 28) then
			nearPlayer = true
			break
		end
	end
	if not nearPlayer then return end

	for _, ball in ipairs(getAllRealBalls()) do
		local vel, speed = getBallVelocityAndSpeed(ball)
		local dist = (root.Position - ball.Position).Magnitude
		if speed >= (ParryConfig.PreClickMinBallSpeed or 115) and dist <= (ParryConfig.PreClickBallDist or 36) then
			local toMe = root.Position - ball.Position
			if toMe.Magnitude > 1e-3 and vel.Magnitude > 1 and toMe.Unit:Dot(vel.Unit) > 0.55 then
				State.lastPreClickClock = now
				fireParryAction(computeCurveCFrame(speed), speed, false)
				break
			end
		end
	end
end

local function triggerAntiDribble(sourcePos)
	if not ParryConfig.AntiDribbleEnabled or not canRemoteFire() or shouldPauseAutoParryForSelfFury() then return end
	local char = LocalPlayer.Character
	local root = getCharacterRoot(char)
	if not root then return end
	if sourcePos and (root.Position - sourcePos).Magnitude > (ParryConfig.AntiDribbleRange or 26) then return end

	local now = os.clock()
	if (now - (State.lastAntiDribbleClock or 0)) < (ParryConfig.AntiDribbleCooldown or 0.30) then return end
	State.lastAntiDribbleClock = now

	task.delay(ParryConfig.AntiDribbleDelay or 0.11, function()
		if not ParryConfig.AntiDribbleEnabled or not canRemoteFire() or shouldPauseAutoParryForSelfFury() then return end
		local r = getCharacterRoot(LocalPlayer.Character)
		if not r then return end
		if sourcePos and (r.Position - sourcePos).Magnitude > ((ParryConfig.AntiDribbleRange or 26) + 5) then return end
		local spd = getCurrentBallSpeed()
		fireParryAction(computeCurveCFrame(spd), spd, false)
	end)
end

-- ============================================================
-- SELF SLASHES OF FURY BARRAGE
-- ============================================================
local function startSelfFuryBarrage35()
	if not ParryConfig.SelfFuryAutoHitEnabled then return end
	if State.selfFuryBarrageActive or State.selfFuryContactTriggered or not isSelfFuryStillActive() then return end
	State.selfFuryContactTriggered = true
	State.selfFuryBarrageActive = true

	task.spawn(function()
		local totalHits = math.max(1, tonumber(ParryConfig.SelfFuryTotalHits) or 35)
		local interval = math.max(0.01, tonumber(ParryConfig.SelfFuryInterval) or 0.045)
		for i = 1, totalHits do
			if not isSelfFuryStillActive() or not canRemoteFire() then break end
			pcall(fireParryAction, computeCurveCFrame(0), 0, true)
			if i < totalHits then
				local elapsed = 0
				while elapsed < interval do
					if not isSelfFuryStillActive() then break end
					local step = math.min(0.01, interval - elapsed)
					task.wait(step)
					elapsed += step
				end
			end
		end
		State.selfFuryBarrageActive = false
	end)
end

local function checkSelfFuryBallContact(root)
	if not ParryConfig.SelfFuryAutoHitEnabled then return end
	if not isSelfFuryStillActive() then return end
	if State.selfFuryContactTriggered or State.selfFuryBarrageActive then return end

	local balls = getAllRealBalls()
	local tBall = findTrainingBall()
	if tBall then table.insert(balls, tBall) end
	for _, ball in ipairs(balls) do
		if ball and ball.Parent and (root.Position - ball.Position).Magnitude <= (ParryConfig.SelfFuryContactRadius or 5.5) then
			startSelfFuryBarrage35()
			break
		end
	end
end

-- ============================================================
-- AUTO PARRY EXECUTION
-- ============================================================
local function triggerParryForBall(ball, gate, ballSpeed, isTraining)
	if State.parries > 10000 or not LocalPlayer.Character or not canRemoteFire() then return false end
	if shouldPauseAutoParryForSelfFury() then return false end
	if gate.flag ~= 0 then return false end

	gate.flag = 1
	gate.hitAt = tick()

	fireParryAction(computeCurveCFrame(ballSpeed), ballSpeed, false)
	if isTraining and ParryConfig.TrainingFallbackKeypress and ParryConfig.ParryMode == "Remote" then
		pressKeyFallback()
	end

	State.parries += 1
	task.delay(0.45, function() if State.parries > 0 then State.parries -= 1 end end)
	return true
end

-- ============================================================
-- SLASHES OF FURY DETECTION (ศัตรู)
-- ============================================================
local function isSlashesOfFury(plr, char)
	local a1 = plr and tostring(plr:GetAttribute("EquippedAbility") or plr:GetAttribute("CurrentlyEquippedAbility") or plr:GetAttribute("Ability") or plr:GetAttribute("ActiveAbility") or "") or ""
	local a2 = char and tostring(char:GetAttribute("EquippedAbility") or char:GetAttribute("Ability") or char:GetAttribute("ActiveAbility") or "") or ""
	local s = (a1 .. " " .. a2):lower()
	return s:find("slashes of fury", 1, true) ~= nil or s:find("slashes_of_fury", 1, true) ~= nil or s:find("slashesoffury", 1, true) ~= nil
end

local function getServerParryCount(plr, char)
	local v = (char and char:GetAttribute("ServerParryCount")) or (plr and plr:GetAttribute("ServerParryCount"))
	return tonumber(v)
end

local function isFuryActuallyActive(plr, char, st)
	if not plr or plr == LocalPlayer or not char or not char.Parent then return false end
	if not isSlashesOfFury(plr, char) then return false end
	local abActive = char:GetAttribute("AbilityActive") == true
	local speedOffset = tonumber(char:GetAttribute("SpeedModifiersServerOffset")) or 0
	local recentHit = st and ((os.clock() - (st.LastHit or 0)) <= (ParryConfig.FuryActiveGraceWindow or 1.35)) and (st.Hits > 0)
	return abActive or (st and st.RemoteActive == true) or (speedOffset >= ParryConfig.FuryHoldSpeedOffset) or recentHit
end

local function getDistanceToPlayer(plr)
	local myRoot = getCharacterRoot(LocalPlayer.Character)
	local targetRoot = getCharacterRoot(plr and plr.Character)
	if not myRoot or not targetRoot then return math.huge end
	return (myRoot.Position - targetRoot.Position).Magnitude
end

local function resolveFuryPlayer(ref)
	if typeof(ref) == "Instance" then
		if ref:IsA("Player") then return ref
		elseif ref:IsA("Model") then return Players:GetPlayerFromCharacter(ref)
		else
			local char = ref:FindFirstAncestorOfClass("Model")
			if char then return Players:GetPlayerFromCharacter(char) end
		end
	elseif type(ref) == "string" and ref ~= "" then
		local p = Players:FindFirstChild(ref)
		if p then return p end
		for _, v in ipairs(Players:GetPlayers()) do
			if v.Name == ref or v.DisplayName == ref then return v end
		end
	elseif type(ref) == "table" then
		for _, k in ipairs({ "Player", "Character", "From", "from", "Attacker", "Name" }) do
			if ref[k] ~= nil then
				local p = resolveFuryPlayer(ref[k])
				if p then return p end
			end
		end
	end
	return nil
end

local function extractFuryAttacker(a1, a2, a3, a4, a5, a6)
	for _, arg in ipairs({ a4, a1, a2, a3, a5, a6 }) do
		local p = resolveFuryPlayer(arg)
		if p then return p end
	end
	return nil
end

local function startFuryTracker(plr, fromRemote)
	if not plr or plr == LocalPlayer or not plr.Character then return end
	if not fromRemote and not isSlashesOfFury(plr, plr.Character) then return end
	Fury_State[plr] = {
		Active = true, RemoteActive = fromRemote == true, Hits = 0,
		LastHit = os.clock(), EndedAt = 0, Cached = false,
		LastServerCount = getServerParryCount(plr, plr.Character), Triggered34 = false,
	}
end

local function stopFuryTracker(plr, fromRemote)
	local st = Fury_State[plr]
	if not st then return end
	if fromRemote then st.RemoteActive = false end
	if st.Active then st.Active = false; st.EndedAt = os.clock() end
	st.Triggered34 = false
end

local function checkAndFireFuryAt34(plr, st)
	if not ParryConfig.FuryTriggerEnabled or not canRemoteFire() or not st or st.Triggered34 then return end
	if st.Hits < ParryConfig.FuryTargetHitCount then return end
	if getDistanceToPlayer(plr) <= ParryConfig.FuryMaxDistance then
		st.Triggered34 = true
		PryRemote.fire(computeCurveCFrame(0))
		local burstCount = math.max(1, tonumber(ParryConfig.FuryBurstCount) or 2)
		local interval = math.max(0.008, tonumber(ParryConfig.FuryBurstInterval) or 0.01)
		if burstCount > 1 then
			task.spawn(function()
				for _ = 2, burstCount do
					task.wait(interval)
					if not ParryConfig.FuryTriggerEnabled or not canRemoteFire() then break end
					if getDistanceToPlayer(plr) > (ParryConfig.FuryMaxDistance + 3) then break end
					PryRemote.fire(computeCurveCFrame(0))
				end
			end)
		end
	end
end

local function addFuryHits(plr, st, amount, bypassCooldown)
	if not plr or not st then return end
	local now = os.clock()
	if not bypassCooldown and (now - (st.LastHit or 0)) < (ParryConfig.FuryHitCooldown or 0.002) then return end
	if st.Cached and isSlashesOfFury(plr, plr.Character) then
		st.Cached = false; st.Active = true; st.EndedAt = 0
	end
	st.LastHit = now
	if st.Active then st.EndedAt = 0 end
	st.Hits += math.max(1, tonumber(amount) or 1)
	checkAndFireFuryAt34(plr, st)
end

local function recordFuryHit(plr)
	if not ParryConfig.FuryTriggerEnabled or not canRemoteFire() or not plr or plr == LocalPlayer then return end
	local char = plr.Character
	local st = Fury_State[plr]
	if not st or not st.Active then return end
	if not isFuryActuallyActive(plr, char, st) then stopFuryTracker(plr, false); return end

	local cur = getServerParryCount(plr, char)
	if cur ~= nil then
		if st.LastServerCount ~= nil and cur > st.LastServerCount then
			local delta = cur - st.LastServerCount
			st.LastServerCount = cur
			addFuryHits(plr, st, delta, true)
			return
		end
		st.LastServerCount = cur
	end
	addFuryHits(plr, st, ParryConfig.FuryHitStep, false)
end

-- ============================================================
-- SIGNALS
-- ============================================================
LocalPlayer.CharacterAdded:Connect(function()
	stopSelfFuryState()
	State.waitingCooldownRecover = false
	resetAllBallGatesToReady()
end)

pcall(function()
	ReplicatedStorage.Remotes.DeathBall.OnClientEvent:Connect(function(_, d) State.deathslashActive = d or false end)
	ReplicatedStorage.Remotes.InfinityBall.OnClientEvent:Connect(function(_, b) State.infinityActive = b or false end)

	local netFolder = ReplicatedStorage:FindFirstChild("Packages")
		and ReplicatedStorage.Packages:FindFirstChild("_Index")
		and ReplicatedStorage.Packages._Index:FindFirstChild("sleitnick_net@0.1.0")
		and ReplicatedStorage.Packages._Index["sleitnick_net@0.1.0"]:FindFirstChild("net")

	if netFolder then
		local thOn = netFolder:FindFirstChild("RE/TimeHoleActivate")
		if thOn then thOn.OnClientEvent:Connect(function(p) if resolveFuryPlayer(p) == LocalPlayer then State.timeholeActive = true end end) end
		local thOff = netFolder:FindFirstChild("RE/TimeHoleDeactivate")
		if thOff then thOff.OnClientEvent:Connect(function() State.timeholeActive = false end) end

		local sofOn = netFolder:FindFirstChild("RE/SlashesOfFuryActivate")
		if sofOn then
			sofOn.OnClientEvent:Connect(function(player)
				local resolved = resolveFuryPlayer(player)
				if resolved == LocalPlayer then
					beginSelfFuryWindow()
					return
				end
				local targetPlr = resolved or extractFuryAttacker(player)
				if targetPlr then startFuryTracker(targetPlr, true) end
			end)
		end

		local sofOff = netFolder:FindFirstChild("RE/SlashesOfFuryEnd")
		if sofOff then
			sofOff.OnClientEvent:Connect(function(player)
				local resolved = resolveFuryPlayer(player)
				if not player or resolved == LocalPlayer then stopSelfFuryState() end
				local targetPlr = resolved or extractFuryAttacker(player)
				if targetPlr then stopFuryTracker(targetPlr, true) end
			end)
		end

		for _, child in ipairs(netFolder:GetChildren()) do
			if child:IsA("RemoteEvent") then
				local n = child.Name:lower()
				if n:find("phantom", 1, true) then
					child.OnClientEvent:Connect(function() triggerPhantomPulse() end)
				elseif n:find("dribble", 1, true) then
					child.OnClientEvent:Connect(function(src)
						local p = resolveFuryPlayer(src)
						if p and p ~= LocalPlayer then
							local r = getCharacterRoot(p.Character)
							triggerAntiDribble(r and r.Position or nil)
						end
					end)
				end
			end
		end
	end

	local parryEv = ReplicatedStorage.Remotes:FindFirstChild("ParrySuccessAll") or ReplicatedStorage.Remotes:FindFirstChild("ParrySuccess")
	if parryEv and parryEv:IsA("RemoteEvent") then
		parryEv.OnClientEvent:Connect(function(a1, a2, a3, a4, a5, a6)
			if not ParryConfig.Enabled then return end
			for _, arg in ipairs({ a1, a2, a3, a4, a5, a6 }) do
				local p = resolveFuryPlayer(arg)
				if p == LocalPlayer then
					State.lastParriedTime = os.clock()
					if isBlockInCooldown() then
						State.parryExhaustedUntil = os.clock() + (ParryConfig.CooldownTrackWindow or 2.2)
					end
				elseif p and p ~= LocalPlayer then
					resetAllBallGatesToReady()
				end
			end
			if not ParryConfig.FuryTriggerEnabled then return end
			local attacker = extractFuryAttacker(a1, a2, a3, a4, a5, a6)
			if attacker and attacker ~= LocalPlayer and Fury_State[attacker] and Fury_State[attacker].Active then
				recordFuryHit(attacker)
			end
		end)
	end
end)

if State.furyRemovingConn then State.furyRemovingConn:Disconnect() end
State.furyRemovingConn = Players.PlayerRemoving:Connect(function(plr) Fury_State[plr] = nil end)

if State.furyConn then State.furyConn:Disconnect() end
State.furyConn = RunService.Heartbeat:Connect(function()
	if not ParryConfig.Enabled then return end
	updateCooldownRecoverState()

	if ParryConfig.SpamEnabled and not isInMatchOrTraining() then
		ParryConfig.SpamEnabled = false
		if type(syncSpamVisual) == "function" then pcall(syncSpamVisual) end
	end

	local myChar = LocalPlayer.Character
	local myHum = myChar and myChar:FindFirstChildOfClass("Humanoid")
	if not myChar or not myHum or myHum.Health <= 0 then
		stopSelfFuryState()
	elseif isSlashesOfFury(LocalPlayer, myChar) then
		local myActive = myChar:GetAttribute("AbilityActive") == true
		if myActive then
			beginSelfFuryWindow()
		elseif State.slashesoffuryActive and myChar:GetAttribute("AbilityActive") == false then
			stopSelfFuryState()
		end
	elseif State.slashesoffuryActive and (os.clock() - (State.selfFuryStartedAt or 0)) > (ParryConfig.SelfFuryMaxFallbackSec or 4.5) then
		stopSelfFuryState()
	end

	if not ParryConfig.FuryTriggerEnabled then return end
	local now = os.clock()
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer then
			local char = p.Character
			local st = Fury_State[p]
			if isFuryActuallyActive(p, char, st) then
				if not st or not st.Active then startFuryTracker(p, false); st = Fury_State[p] end
				st.Cached = false; st.EndedAt = 0
				local cur = getServerParryCount(p, char)
				if cur ~= nil then
					if st.LastServerCount ~= nil and cur > st.LastServerCount then
						local delta = cur - st.LastServerCount
						st.LastServerCount = cur
						addFuryHits(p, st, delta, true)
					else
						st.LastServerCount = cur
					end
				end
			elseif st then
				if st.Active then st.Active = false; st.EndedAt = now end
				if not st.Cached and st.EndedAt > 0 and (now - st.EndedAt) >= (ParryConfig.FuryHoldAfterEnd or 1.8) then
					st.Cached = true; st.Hits = 0; st.RemoteActive = false
				end
			end
		end
	end
end)

-- ============================================================
-- SPAM LOOP
-- ============================================================
State.spamTask = task.spawn(function()
	while true do
		task.wait(math.max(0.015, tonumber(ParryConfig.SpamInterval) or 0.035))
		if not isInMatchOrTraining() then
			if ParryConfig.SpamEnabled then
				ParryConfig.SpamEnabled = false
				if type(syncSpamVisual) == "function" then pcall(syncSpamVisual) end
			end
			continue
		end
		if ParryConfig.Enabled and ParryConfig.SpamEnabled then
			local spd = getCurrentBallSpeed()
			pcall(fireParryAction, computeCurveCFrame(spd), spd, true)
		end
	end
end)

-- ============================================================
-- AUTO PARRY LOOP (PRESIMULATION + CLOSING VELOCITY TTI)
-- ============================================================
local function startAutoParry()
	if State.conn then State.conn:Disconnect(); State.conn = nil end
	State.conn = RunService.PreSimulation:Connect(function(dt)
		if not ParryConfig.Enabled then return end
		local char = LocalPlayer.Character
		local root = getCharacterRoot(char)
		if not root then return end

		if shouldPauseAutoParryForSelfFury() then
			checkSelfFuryBallContact(root)
			return
		end

		runPreClickCheck(root)

		local balls = getAllRealBalls()
		local oneBall = getRealBall()
		local pingSec = getPingMs() / 1000
		local framePad = math.clamp(dt or 0.016, 0.004, 0.05)

		for _, ball in ipairs(balls) do
			if not ball then continue end
			hookBallTargetReset(ball)

			local zoomies = ball:FindFirstChild("zoomies")
			if not zoomies then continue end

			local ballTarget = ball:GetAttribute("target")
			local gate = updateBallGate(ball, ballTarget)
			local vel = zoomies.VectorVelocity
			local speed = vel.Magnitude

			if ballTarget == LocalPlayer.Name or (ball.Position - root.Position).Magnitude <= ParryConfig.MaxEngageDistance then
				tryAntiPhantomDash(ball, speed, gate)
			end
			gate.prevSpeed = speed

			if ballTarget ~= LocalPlayer.Name or gate.flag == 1 then continue end

			local toRoot = root.Position - ball.Position
			local distance = toRoot.Magnitude
			local closingSpeed = (distance > 1e-3 and speed > 1e-3) and (vel:Dot(toRoot.Unit)) or speed
			local effectiveSpeed = math.max(speed, closingSpeed)

			local ping = getPingMs() / 10
			local pingThreshold = math.clamp(ping / 10, 5, 17)
			local cappedSpeedDiff = math.min(math.max(effectiveSpeed - 9.5, 0), 650)
			local speedDivisor = (2.35 + cappedSpeedDiff * 0.002) * State.divisorMultiplier
			local parryAccuracy = pingThreshold + math.max(effectiveSpeed / speedDivisor, 9.5)
			local curved = isBallCurved()

			if ball:FindFirstChild("AeroDynamicSlashVFX") then
				ball.AeroDynamicSlashVFX:Destroy()
				State.tornadoTime = tick()
			end
			if Runtime:FindFirstChild("Tornado") and (tick() - State.tornadoTime) < ((Runtime.Tornado:GetAttribute("TornadoTime") or 1) + 0.314159) then
				continue
			end
			if oneBall and oneBall:GetAttribute("target") == LocalPlayer.Name and curved then continue end
			if ball:FindFirstChild("ComboCounter") or root:FindFirstChild("SingularityCape") then continue end
			if State.infinityActive or State.deathslashActive or State.timeholeActive then continue end

			runCooldownProtection(ball, distance, parryAccuracy)

			local predictedDist = distance - (closingSpeed * (pingSec * 0.65 + framePad * 0.5))
			if distance <= parryAccuracy or predictedDist <= (parryAccuracy * 0.72) then
				triggerParryForBall(ball, gate, speed, false)
			end
		end

		local trainingBall = findTrainingBall()
		if trainingBall then
			hookBallTargetReset(trainingBall)
			local targetAttr = trainingBall:GetAttribute("target")
			local tGate = updateBallGate(trainingBall, targetAttr or LocalPlayer.Name)
			local _, speed = getBallVelocityAndSpeed(trainingBall)

			if (targetAttr == nil or targetAttr == LocalPlayer.Name) and (trainingBall.Position - root.Position).Magnitude <= ParryConfig.MaxEngageDistance then
				tryAntiPhantomDash(trainingBall, speed, tGate)
			end
			tGate.prevSpeed = speed

			if (targetAttr == nil or targetAttr == LocalPlayer.Name) and tGate.flag == 0 then
				local distance = (root.Position - trainingBall.Position).Magnitude
				local ping = getPingMs() / 10
				local pingThreshold = math.clamp(ping / 10, 5, 17)
				local cappedSpeedDiff = math.min(math.max(speed - 9.5, 0), 650)
				local speedDivisor = (2.35 + cappedSpeedDiff * 0.002) * State.divisorMultiplier
				local parryAccuracy = pingThreshold + math.max(speed / speedDivisor, 11)

				if distance <= parryAccuracy then
					local now = os.clock()
					if (now - (State.lastTrainingFireClock or 0)) >= (ParryConfig.TrainingCooldown or 0.015) then
						State.lastTrainingFireClock = now
						triggerParryForBall(trainingBall, tGate, speed, true)
					end
				end
			end
		end
	end)
end

startAutoParry()
