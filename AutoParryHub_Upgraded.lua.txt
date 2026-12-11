if not game:IsLoaded() then
    game.Loaded:Wait()
end

local env = (getgenv and getgenv()) or _G

-- 1. ล้างทรัพยากรเก่าแบบสมบูรณ์ (Recursive Cleanup + Restored Thread Identity แบบ Infinity)
local function cleanupResources(target, visited)
    if typeof(target) == "RBXScriptConnection" then
        pcall(function() target:Disconnect() end)
    elseif type(target) == "thread" and coroutine.status(target) ~= "dead" then
        pcall(task.cancel, target)
    elseif type(target) == "Instance" then
        pcall(function() target:Destroy() end)
    elseif type(target) == "table" then
        visited = visited or {}
        if visited[target] then
            return
        end
        visited[target] = true
        for _, v in pairs(target) do
            cleanupResources(v, visited)
        end
    end
end

local function callWithRestoredThreadIdentity(fn, ...)
    if type(fn) ~= "function" then
        return
    end
    local prevId = getthreadidentity and getthreadidentity() or nil
    local args = table.pack(...)
    pcall(fn, table.unpack(args, 1, args.n))
    if prevId and setthreadidentity then
        pcall(setthreadidentity, prevId)
    end
end

do
    local prev = rawget(env, "AutoParryHub")
    if type(prev) == "table" and type(prev.Destroy) == "function" then
        callWithRestoredThreadIdentity(prev.Destroy)
    end
end

-- 2. ป้องกัน RemoteEvent ตรวจจับ Cheat ("X-23") และใช้ cloneref ป้องกันการตรวจจับ Service
local cloneref = cloneref or function(obj) return obj end

if not rawget(env, "AutoParryNetCheatBlocked") then
    rawset(env, "AutoParryNetCheatBlocked", true)
    pcall(function()
        if typeof(hookfunction) == "function" and typeof(newcclosure) == "function" then
            local fireServerMethod = Instance.new("RemoteEvent").FireServer
            local originalFireServer
            originalFireServer = hookfunction(fireServerMethod, newcclosure(function(self, ...)
                if select(1, ...) == "X-23" then
                    return
                end
                return originalFireServer(self, ...)
            end))
        end
    end)
end

local Players = cloneref(game:GetService("Players"))
local ReplicatedStorage = cloneref(game:GetService("ReplicatedStorage"))
local RunService = cloneref(game:GetService("RunService"))
local UserInputService = cloneref(game:GetService("UserInputService"))
local Workspace = cloneref(game:GetService("Workspace"))
local Lighting = cloneref(game:GetService("Lighting"))
local Stats = cloneref(game:GetService("Stats"))
local TweenService = cloneref(game:GetService("TweenService"))
local CoreGui = cloneref(game:GetService("CoreGui"))
local HttpService = cloneref(game:GetService("HttpService"))

local VirtualInputManager = nil
pcall(function()
    VirtualInputManager = Instance.new("VirtualInputManager")
end)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

-- ฟังก์ชันปกป้อง GUI (รองรับ gethui / syn.protect_gui / protectgui / CoreGui)
local function parentProtectedGui(gui)
    if gethui then
        local ok, target = pcall(gethui)
        if ok and typeof(target) == "Instance" then
            if pcall(function() gui.Parent = target end) then
                return gui
            end
        end
    end
    local synProtect = syn and syn.protect_gui
    if synProtect then
        pcall(synProtect, gui)
    end
    if protectgui and protectgui ~= synProtect then
        pcall(protectgui, gui)
    end
    if pcall(function() gui.Parent = CoreGui end) then
        return gui
    end
    gui.Parent = playerGui
    return gui
end

-- 3. ค่าคงที่และระบบ Config Auto-Save (รองรับ writefile/readfile อัตโนมัติ)
local CONFIG_FOLDER = "AutoParryHub"
local CONFIG_FILE = "AutoParryHub/settings.json"
local hasFileSystem = (type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function" and type(makefolder) == "function" and type(isfolder) == "function")

local DEFAULT_TOKEN = "OK"
local DEFAULT_DURATION = 0.5
local SPAM_INTERVAL = 0
local FURY_FIRST_BURST = 34
local FURY_MAX_TOTAL_COUNT = 35
local FURY_BURST_DELAY = 0.012
local FURY_SYNC_WAIT = 0.1
local FURY_STEP_DELAY = 0.1
local FURY_CATCH_RADIUS = 2
local PARRY_COOLDOWN = 0.04
local SPAM_BURST_WINDOW = 0.125
local SPAM_ENEMY_RANGE = 35
local SPAM_BALL_RANGE = 50

local AIM_MODES = { "Camera", "Straight", "Up", "Back", "Left", "Right", "Random" }
local PARRY_METHODS = { "Remote", "Hybrid", "VIM" }

-- 4. สถานะทั้งหมดของระบบ (รวมฟีเจอร์ใหม่จากไฟล์ Infinity)
local state = {
    -- ฟีเจอร์หลัก
    autoParry = true,
    autoSpam = true,
    autoFury = false,
    aimModeIndex = 1,
    parryMethodIndex = 1, -- 1=Remote, 2=Hybrid (Remote+VIM fallback), 3=VIM
    parryAccuracy = 85,   -- 1 - 100%
    parryRangeBonus = 0,  -- 0 - 10 studs
    antiCurve = true,
    backwardsAntiCurve = true,
    cooldownProtection = true,
    autoAbility = false,
    antiAfk = true,
    boostFps = false,
    noRender = false,
    ballEsp = false,

    -- UI & Sub-UI
    spamUiCreated = false,
    tiUiCreated = false,
    manualSpamActive = false,
    triggerBotActive = false,
    hubVisible = true,
    destroyed = false,

    -- ตัวแปรภายใน
    connections = {},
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
    lastDist = math.huge,
    lastBallPos = nil,
    lastVelDir = nil,
    lastBallRef = nil,
    cachedRefs = nil,
    lastRefCheck = 0,
    latestPingMs = 50,
    invisibilityUntil = 0,
    invisibilityChar = nil,

    -- Fury
    furyBurstRunning = false,
    furyHoldingForCatch = false,
    furyFiredThisCatch = false,
    lastFuryCatch = false,
    lastFuryActive = false,
    furyStartParryCount = nil,

    -- Cache สำหรับ Restore FPS / NoRender / ESP
    fpsBackup = nil,
    noRenderBackup = nil,
    espGui = nil,
    espLabel = nil,
}

local function saveUserConfig()
    if not hasFileSystem or state.destroyed then
        return
    end
    pcall(function()
        if not isfolder(CONFIG_FOLDER) then
            makefolder(CONFIG_FOLDER)
        end
        local data = {
            autoParry = state.autoParry,
            autoSpam = state.autoSpam,
            autoFury = state.autoFury,
            aimModeIndex = state.aimModeIndex,
            parryMethodIndex = state.parryMethodIndex,
            parryAccuracy = state.parryAccuracy,
            parryRangeBonus = state.parryRangeBonus,
            antiCurve = state.antiCurve,
            backwardsAntiCurve = state.backwardsAntiCurve,
            cooldownProtection = state.cooldownProtection,
            autoAbility = state.autoAbility,
            antiAfk = state.antiAfk,
            boostFps = state.boostFps,
            noRender = state.noRender,
            ballEsp = state.ballEsp,
        }
        writefile(CONFIG_FILE, HttpService:JSONEncode(data))
    end)
end

local function loadUserConfig()
    if not hasFileSystem or not isfile(CONFIG_FILE) then
        return
    end
    pcall(function()
        local raw = readfile(CONFIG_FILE)
        local decoded = HttpService:JSONDecode(raw)
        if type(decoded) == "table" then
            for k, v in pairs(decoded) do
                if state[k] ~= nil and type(state[k]) == type(v) then
                    state[k] = v
                end
            end
        end
    end)
end

loadUserConfig()

local api = nil

local function trackConn(name, conn)
    if state.connections[name] then
        cleanupResources(state.connections[name])
    end
    state.connections[name] = conn
    return conn
end

-- 5. อัปเดต Ping แบบต่อเนื่องเบื้องหลัง (แบบ Infinity Data Ping Loop)
local pingStatObj = nil
local function updateDataPing()
    if not pingStatObj or not pingStatObj.Parent then
        local net = Stats:FindFirstChild("Network")
        local sItem = net and net:FindFirstChild("ServerStatsItem")
        pingStatObj = sItem and sItem:FindFirstChild("Data Ping")
    end
    if pingStatObj then
        local ok, val = pcall(pingStatObj.GetValue, pingStatObj)
        if ok and type(val) == "number" and val > 0 and val < math.huge then
            state.latestPingMs = val
            return
        end
    end
    local ok2, pSec = pcall(function() return localPlayer:GetNetworkPing() end)
    if ok2 and type(pSec) == "number" and pSec > 0 then
        state.latestPingMs = pSec * 1000
    end
end

trackConn("PingLoop", task.spawn(function()
    while not state.destroyed do
        updateDataPing()
        task.wait(0.1)
    end
end))

-- 6. ระบบตรวจจับ Keybind Block ของผู้เล่นในเกมเพื่อใช้กับ VIM Fallback
local currentBlockKey = "F"
local mouseBindMap = { MouseButton1 = 0, MouseButton2 = 1, MouseButton3 = 2 }

pcall(function()
    local packages = ReplicatedStorage:FindFirstChild("Packages")
    local replionMod = packages and packages:FindFirstChild("Replion")
    if replionMod then
        local Replion = require(replionMod)
        local dataReplion = Replion.Client:WaitReplion("Data")
        local function refreshBlockBind()
            local binds = dataReplion:Get({ "Settings", "Keybinds", "Block", "PC" })
            if type(binds) == "table" then
                local b1, b2, b3 = binds.Bind1, binds.Bind2, binds.Bind3
                currentBlockKey = (b1 and not mouseBindMap[b1] and b1)
                    or (b2 and not mouseBindMap[b2] and b2)
                    or (b3 and not mouseBindMap[b3] and b3)
                    or b1 or b2 or b3 or "F"
            end
        end
        refreshBlockBind()
        trackConn("BlockBindSync", dataReplion:OnDescendantChange({ nil, "Keybinds", "Block" }, refreshBlockBind))
    end
end)

local function simulateVimBlock()
    if not VirtualInputManager then
        return false
    end
    if UserInputService.TouchEnabled then
        local cam = Workspace.CurrentCamera
        local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
        VirtualInputManager:SendTouchEvent(10, 0, vp.X * 0.5, vp.Y * 0.5)
        VirtualInputManager:SendTouchEvent(10, 2, vp.X * 0.5, vp.Y * 0.5)
        return true
    end
    local mBtn = mouseBindMap[currentBlockKey]
    if mBtn ~= nil then
        VirtualInputManager:SendMouseButtonEvent(0, 0, mBtn, true, game, 0)
        VirtualInputManager:SendMouseButtonEvent(0, 0, mBtn, false, game, 0)
        return true
    end
    local kc = Enum.KeyCode[currentBlockKey]
    if kc then
        VirtualInputManager:SendKeyEvent(true, kc, false, game)
        VirtualInputManager:SendKeyEvent(false, kc, false, game)
        return true
    end
    return false
end

-- 7. ตรวจจับ Phantom Invisibility & Cooldown Protection (จาก Infinity)
pcall(function()
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local visCd = remotes and remotes:FindFirstChild("VisualBindableCD")
    if visCd and visCd:IsA("BindableEvent") then
        trackConn("InvisTracker", visCd.Event:Connect(function()
            local char = localPlayer.Character
            if char and localPlayer:GetAttribute("CurrentlyEquippedAbility") == "Phantom" then
                state.invisibilityChar = char
                state.invisibilityUntil = os.clock() + 3.0
            end
        end))
    end
end)

local function isCharacterInvisible(char)
    if not char then
        return false
    end
    if state.invisibilityChar == char and os.clock() < state.invisibilityUntil then
        return true
    end
    return false
end

local function isParryOnCooldown()
    if not state.cooldownProtection then
        return false
    end
    local hotbar = playerGui:FindFirstChild("Hotbar")
    local blockFrame = hotbar and hotbar:FindFirstChild("Block")
    local uiGrad = blockFrame and blockFrame:FindFirstChildOfClass("UIGradient")
    if uiGrad and uiGrad.Offset.Y > 0.05 and uiGrad.Offset.Y < 0.95 then
        return true
    end
    return false
end

-- 8. ระบบ Auto Ability (กดสกิลอัตโนมัติในจังหวะอันตราย เช่น Raging Deflection / Forcefield / Infinity)
local AUTO_USE_ABILITIES = {
    ["Calming Deflection"] = true,
    ["Raging Deflection"] = true,
    ["Rapture"] = true,
    ["Aerodynamic Slash"] = true,
    ["Forcefield"] = true,
    ["Infinity"] = true,
    ["Fracture"] = true,
    ["Phantom"] = true,
    ["Ninja Dash"] = true,
    ["Dribble"] = true,
    ["Dragon Spirit"] = true,
}

local lastAbilityClock = 0
local function tryTriggerAutoAbility()
    if not state.autoAbility or (os.clock() - lastAbilityClock) < 0.35 then
        return false
    end
    local equipped = localPlayer:GetAttribute("CurrentlyEquippedAbility")
    if not equipped or not AUTO_USE_ABILITIES[equipped] then
        return false
    end
    local hotbar = playerGui:FindFirstChild("Hotbar")
    local abilityBtn = hotbar and hotbar:FindFirstChild("Ability")
    local abGrad = abilityBtn and abilityBtn:FindFirstChildOfClass("UIGradient")
    local redOverlay = abilityBtn and abilityBtn:FindFirstChild("Red")
    if redOverlay and redOverlay.Visible then
        return false
    end
    if abGrad and abGrad.Offset.Y < 0.49 then
        return false
    end
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local pressBindable = remotes and remotes:FindFirstChild("AbilityButtonPress")
    if pressBindable and pressBindable:IsA("BindableEvent") then
        lastAbilityClock = os.clock()
        pcall(function() pressBindable:Fire() end)
        return true
    end
    return false
end

-- 9. ระบบ Anti-AFK (ป้องกันโดนเตะเมื่อยืนรอหรือฟาร์ม)
trackConn("AntiAfkConn", localPlayer.Idled:Connect(function()
    if state.antiAfk and VirtualInputManager then
        pcall(function()
            VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.RightControl, false, game)
            task.wait(0.05)
            VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.RightControl, false, game)
        end)
    end
end))

-- 10. ระบบ Reset & Tracking
local function resetParryTracking()
    state.parriedThisTurn = false
    state.triggeredThisTurn = false
    state.lastApproachSpeed = 0
    state.lastVelMag = 0
    state.lastDist = math.huge
    state.lastBallPos = nil
    state.lastVelDir = nil
    state.lastParryClock = os.clock()
end

local function resetFuryCycleState()
    state.furyHoldingForCatch = false
    state.furyFiredThisCatch = false
    state.lastFuryCatch = false
    state.lastFuryActive = false
    state.furyStartParryCount = nil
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
    return AIM_MODES[state.aimModeIndex] or "Camera"
end

local function getParryMethod()
    return PARRY_METHODS[state.parryMethodIndex] or "Remote"
end

-- 11. ระบบ Crypto & Remote Parry ของคุณ (คงความเสถียรเดิมทั้งหมด)
local function typeSafe(v)
    if typeof then
        local ok, t = pcall(typeof, v)
        if ok then return t end
    end
    return type(v)
end

local function isBuffer(v)
    if v == nil then return false end
    if typeSafe(v) == "buffer" then return true end
    if buffer and buffer.len then
        local ok, len = pcall(buffer.len, v)
        return ok and type(len) == "number"
    end
    return false
end

local function xorPure(a, b)
    if not (isBuffer(a) and isBuffer(b)) then return nil end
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

local function readBox(val)
    if type(val) ~= "table" then return val, nil, false end
    local s4 = rawget(val, 4)
    if s4 ~= nil then return s4, 4, true end
    for k, v in pairs(val) do
        if v ~= nil then return v, k, true end
    end
    return nil, 4, true
end

local function getUpvaluesSafe(fn)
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

local function safeRequire(mod)
    if not mod or not mod:IsA("ModuleScript") then return false, "not ModuleScript" end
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

local function isU5Table(tbl)
    if type(tbl) ~= "table" then return false end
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
    if type(u5Fn) ~= "function" then return nil end
    local ups = getUpvaluesSafe(u5Fn)
    if isU5Table(ups[31]) then return ups[31] end
    for _, v in pairs(ups) do
        if isU5Table(v) then return v end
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
    if not pryMod then return nil end

    local okReq, pryReq = safeRequire(pryMod)
    if not okReq or type(pryReq) ~= "function" then return nil end

    local topUps = getUpvaluesSafe(pryReq)
    local u5Tbl = nil

    if type(topUps[31]) == "table" and type(rawget(topUps[31], 5)) == "function" then
        u5Tbl = findU5Table(rawget(topUps[31], 5))
    end
    if not u5Tbl then
        for _, v in pairs(topUps) do
            if type(v) == "table" and type(rawget(v, 5)) == "function" then
                u5Tbl = findU5Table(rawget(v, 5))
                if u5Tbl then break end
            end
        end
    end
    if not u5Tbl then return nil end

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
    if not mod then return false end
    local ok, res = safeRequire(mod)
    if not ok then return false end
    if type(res) == "function" then
        local okCall, flag = pcall(res)
        return okCall and flag == true
    end
    if type(res) == "boolean" then return res end
    if type(res) == "table" and type(res.Enabled) == "boolean" then return res.Enabled end
    return res == true
end

local function getMouseVec(camera)
    local ok, loc = pcall(function() return UserInputService:GetMouseLocation() end)
    if ok and loc then return { loc.X, loc.Y } end
    if camera then
        local vp = camera.ViewportSize
        return { vp.X * 0.5, vp.Y * 0.5 }
    end
    return { 0, 0 }
end

local function getMyHRP()
    local char = localPlayer.Character
    if not char then return nil end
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
    if not originPos then return nil end

    local alive = Workspace:FindFirstChild("Alive")
    if not alive then return nil end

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
    if mode == "Camera" then return baseCF end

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
    if not alive or not camera then return targets end
    local children = alive:GetChildren()
    for i = 1, #children do
        local child = children[i]
        if child:IsA("Model") then
            local hrp = child:FindFirstChild("HumanoidRootPart")
            if hrp and hrp:IsA("BasePart") then
                local okSp, sp = pcall(function() return camera:WorldToScreenPoint(hrp.Position) end)
                if okSp and typeSafe(sp) == "Vector3" then
                    targets[child.Name] = sp
                end
            end
        end
    end
    return targets
end

local function syncBir(refs)
    if not refs or not refs.birMod then return end
    local okReq, bir = safeRequire(refs.birMod)
    if not okReq or type(bir) ~= "table" then return end
    if rawget(bir, "_lastSentInputType") ~= nil or type(rawget(bir, "Send")) ~= "function" then return end
    local argName = "Mouse"
    local okIn, lastIn = pcall(function() return UserInputService:GetLastInputType() end)
    if okIn then
        if lastIn == Enum.UserInputType.Touch then
            argName = "Touch"
        elseif lastIn == Enum.UserInputType.Keyboard then
            argName = "Keyboard"
        elseif typeSafe(lastIn) == "EnumItem" and string.find(lastIn.Name, "Gamepad", 1, true) then
            argName = "Gamepad"
        end
    end
    pcall(function() bir:Send(argName) end)
end

local function fireRemoteParryRaw(modeLabel, countAsParryEvent)
    local refs = resolveRefs(false) or resolveRefs(true)
    if not refs then return false end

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
        if not refs then return false end
        _, seqIdx = readBox(refs.boxSeq)
        k1Buf, k1Idx = readBox(refs.boxK1)
        k2Buf, k2Idx = readBox(refs.boxK2)
        remoteRaw = readBox(refs.remoteBox)
    end

    local camera = Workspace.CurrentCamera
    local rawCamCF = camera and camera.CFrame or CFrame.identity
    local camCF = getDeflectedCamCFrame(rawCamCF)
    local mouseVec = getMouseVec(camera)
    local isVR = false
    pcall(function() isVR = UserInputService.VREnabled == true end)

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
    if not okKey or not isBuffer(key32) then key32 = xorPure(k1Buf, k2Buf) end
    if not isBuffer(key32) then return false end

    local prevSeq = tonumber(rawget(refs.boxSeq, seqIdx or 4)) or 0
    local nextSeq = prevSeq + 1
    local ts = math.floor(Workspace:GetServerTimeNow() * 100)

    local okSer, ser = pcall(refs.serializeArgs, table.unpack(payloadArgs, 1, payloadN))
    if not okSer or type(ser) ~= "string" then return false end

    local okMsg, msg = pcall(refs.fmtMsg, nextSeq, ts, DEFAULT_TOKEN, ser)
    if not okMsg or type(msg) ~= "string" then return false end

    local okMac, digest = pcall(refs.blake2sMac, key32, msg)
    if not okMac or not isBuffer(digest) then return false end

    local okB32, mac = pcall(refs.toBase32, digest)
    if not okB32 or type(mac) ~= "string" then return false end

    local okRand, r32 = pcall(refs.randBuf, 32)
    if not okRand or not isBuffer(r32) then return false end

    local okNewK1, newK1 = pcall(refs.xorBuf, key32, r32)
    if not okNewK1 or not isBuffer(newK1) then newK1 = xorPure(key32, r32) end
    if not isBuffer(newK1) then return false end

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
                        for j = 1, i do trimmed[j] = tmp[j] end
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
    for i = 1, headerCount do fireArgs[i] = headerArgs[i] end
    for i = 1, payloadN do fireArgs[headerCount + i] = payloadArgs[i] end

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

-- ฟังก์ชันยิง Parry รวมศูนย์ (รองรับ Remote / Hybrid / VIM แบบ Infinity)
local function fireParryOnce(modeLabel, countAsParryEvent)
    local method = getParryMethod()
    local success = false

    if method == "VIM" then
        success = simulateVimBlock()
    elseif method == "Hybrid" then
        success = fireRemoteParryRaw(modeLabel, countAsParryEvent)
        if not success then
            success = simulateVimBlock()
        end
    else
        success = fireRemoteParryRaw(modeLabel, countAsParryEvent)
    end

    if success and method == "VIM" and countAsParryEvent ~= false then
        state.lastParryClock = os.clock()
        recordParryEvent()
    end

    return success
end

-- 12. ระบบ Slashes of Fury 25x (คงระบบเดิมทั้งหมด)
local function getCharAttrOrValue(char, names)
    if not char then return nil end
    for _, name in ipairs(names) do
        local attr = char:GetAttribute(name)
        if attr ~= nil then return attr end
    end
    for _, name in ipairs(names) do
        local child = char:FindFirstChild(name, true)
        if child and child:IsA("ValueBase") then return child.Value end
    end
    return nil
end

local function computeRemainingFuryCount(curChar, startCount, firedCount, maxCap)
    local remainingByFired = math.max(0, maxCap - firedCount)
    if remainingByFired <= 0 then return 0 end
    if startCount ~= nil and curChar then
        local curCount = tonumber(getCharAttrOrValue(curChar, { "ServerParryCount" }))
        if curCount ~= nil then
            local gained = math.max(0, curCount - startCount)
            if gained >= maxCap then return 0 end
            return math.min(remainingByFired, maxCap - gained)
        end
    end
    return remainingByFired
end

local function runSlashedOfFuryBurst(customMax)
    if state.destroyed or state.furyBurstRunning then return end

    local maxCap = tonumber(customMax) or FURY_MAX_TOTAL_COUNT
    if maxCap < 1 then maxCap = 1 end
    local firstBatch = math.min(FURY_FIRST_BURST, maxCap)

    state.furyBurstRunning = true
    resolveRefs(true)

    local char = localPlayer.Character
    local startCount = tonumber(getCharAttrOrValue(char, { "ServerParryCount" }))
    local firedInCycle = 0

    task.spawn(function()
        for _ = 1, firstBatch do
            if state.destroyed or not state.autoFury or firedInCycle >= maxCap then break end
            local okFire = pcall(fireRemoteParryRaw, "FURY_RUSH_25", false)
            if not okFire then
                resolveRefs(true)
                okFire = pcall(fireRemoteParryRaw, "FURY_RUSH_25", false)
            end
            if okFire then firedInCycle += 1 end
            if firedInCycle >= maxCap then break end
            if FURY_BURST_DELAY and FURY_BURST_DELAY > 0 then task.wait(FURY_BURST_DELAY) end
        end

        if FURY_SYNC_WAIT and FURY_SYNC_WAIT > 0 then task.wait(FURY_SYNC_WAIT) end

        local safetyGuard = 0
        while not state.destroyed and state.autoFury and firedInCycle < maxCap and safetyGuard < (maxCap * 2) do
            safetyGuard += 1
            local curChar = localPlayer.Character
            if not curChar then break end

            local remaining = computeRemainingFuryCount(curChar, startCount, firedInCycle, maxCap)
            if remaining <= 0 then break end

            local okStep = pcall(fireRemoteParryRaw, "FURY_STEP_25", false)
            if okStep then firedInCycle += 1 end
            if firedInCycle >= maxCap then break end

            local afterRemaining = computeRemainingFuryCount(localPlayer.Character, startCount, firedInCycle, maxCap)
            if afterRemaining <= 0 then break end

            if FURY_STEP_DELAY and FURY_STEP_DELAY > 0 then task.wait(FURY_STEP_DELAY) end
        end

        state.furyBurstRunning = false
        resetParryTracking()
    end)
end

local function isBallNearlyTouchingMe(myPos, ballPart)
    if not myPos or not ballPart or ballPart.Parent == nil then return false end
    local toMe = myPos - ballPart.Position
    local dist = toMe.Magnitude
    if dist <= FURY_CATCH_RADIUS then return true end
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
            return true, true
        end
    end

    state.furyStartParryCount = nil
    return false, false
end

-- 13. ระบบค้นหาลูกบอล & ตรวจจับโซนฝึกซ้อม (LobbyTraining Area แบบ Infinity)
local function isInTrainingArea(char)
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end
    local lobbyTraining = Workspace:FindFirstChild("LobbyTraining", true)
    local area = lobbyTraining and lobbyTraining:FindFirstChild("TrainingArea")
    if not area or not area:IsA("BasePart") then return false end
    local localOffset = area.CFrame:PointToObjectSpace(hrp.Position)
    local half = area.Size * 0.5
    return math.abs(localOffset.X) <= half.X
        and math.abs(localOffset.Y) <= half.Y
        and math.abs(localOffset.Z) <= half.Z
end

local function extractBallPart(inst)
    if not inst then return nil end
    if inst:IsA("BasePart") then return inst end
    if inst:IsA("Model") then return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart") end
    return nil
end

local function isPartInsideCharacter(part)
    local model = part:FindFirstAncestorOfClass("Model")
    if not model then return false end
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
                if realAttr == nil then realAttr = part:GetAttribute("realBall") end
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

    -- รองรับ TrainingBalls เมื่ออยู่ในโซนฝึกซ้อม
    local trainingFolder = Workspace:FindFirstChild("TrainingBalls")
    if trainingFolder then
        local tChildren = trainingFolder:GetChildren()
        for i = 1, #tChildren do
            local inst = tChildren[i]
            local part = extractBallPart(inst)
            if part and not part.Anchored then
                local realAttr = inst:GetAttribute("realBall")
                if realAttr == nil then realAttr = part:GetAttribute("realBall") end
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
    if (now - state.lastFallbackBallScan) < 0.25 then return nil, nil end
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

local function isTargetingMe(ballInst, ballPart, ballPos, vel, myPos)
    local targetName = getBallTargetName(ballInst, ballPart)
    if targetName ~= nil and targetName ~= "" then
        return targetName == localPlayer.Name
    end

    local speed = vel.Magnitude
    if speed < 3.5 then return false end

    local toMe = myPos - ballPos
    if toMe.Magnitude <= 0.01 then return false end

    local dot = vel.Unit:Dot(toMe.Unit)
    local horizOffset = Vector3.new(toMe.X, 0, toMe.Z).Magnitude
    if ballPos.Y > myPos.Y + 7 and horizOffset < 22 and vel.Y < -6 then
        return dot >= 0.25
    end
    return dot >= 0.45
end

local function getNearestEnemyDistance(myPos)
    local alive = Workspace:FindFirstChild("Alive")
    if not alive then return math.huge end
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

-- 14. สูตรคำนวณระยะตีแบบอัปเกรด (ผสาน Anti-Curve, Backwards Anti-Curve, Accuracy Slider, Range Bonus)
local function computeEnhancedParryRadius(speed, pingMs, isHighDrop, dropSpeed, enemyDist, ballPos, vel, myPos)
    local liveSpeed = math.max(speed, isHighDrop and (dropSpeed * 0.9) or speed)
    if liveSpeed <= 1.5 and not isHighDrop then
        return 0
    end

    -- แปลง ParryAccuracy (1 - 100) ให้มีผลต่อตัวหารความเร็ว (ยิ่ง Accuracy สูง ยิ่งแม่นยำตามความเร็วบอล)
    local accFactor = math.clamp(state.parryAccuracy / 80, 0.2, 1.45)
    local baseDiv = 2.4 + math.min(math.max(liveSpeed - 2.4, 0), 650) * 0.002 * accFactor
    local radius = (pingMs / 10) + math.max(liveSpeed / math.max(baseDiv, 0.1), 2.4)

    -- บวกระยะเสริมจาก Slider Parry Range
    radius += state.parryRangeBonus

    -- Anti-Curve Detection (ตรวจจับลูกโค้งจากมุมเบี่ยงของเวกเตอร์ความเร็วเทียบกับทิศเข้าหาตัว)
    if state.antiCurve and speed > 15 then
        local toMe = (myPos - ballPos)
        local dist = toMe.Magnitude
        if dist > 1 then
            local dirToMe = toMe.Unit
            local velDir = vel.Unit
            local alignment = velDir:Dot(dirToMe) -- 1.0 = พุ่งตรง, < 0.85 = เริ่มโค้ง

            -- ตรวจจับอัตราการเปลี่ยนทิศทาง (Angular Curve)
            local angularShift = 0
            if state.lastVelDir then
                angularShift = 1 - math.clamp(state.lastVelDir:Dot(velDir), -1, 1)
            end

            if alignment < 0.88 or angularShift > 0.035 then
                -- ลดระยะตีลงเล็กน้อยเพื่อให้รอจังหวะลูกบอลโค้งเข้ามาในระยะชัวร์ ไม่ตีวืดกลางอากาศ
                local curvePenalty = math.clamp((1 - alignment) * 18 + (angularShift * 45), 0, 10)
                radius = math.max(8.5, radius - curvePenalty)
            end

            -- Backwards Anti-Curve (ลูกบอลอ้อมหลังหรือตีกลับหลัง)
            if state.backwardsAntiCurve and alignment < 0.25 and dist < 28 then
                radius = math.max(7.5, radius * 0.72)
            end
        end
    end

    if enemyDist <= 22 then
        radius += 2.5
    end
    if isHighDrop then
        radius += 3.5
    end

    return math.clamp(radius, 7.5, 72.0)
end

local function shouldRunAutoSpam(dist, effectiveSpeed, enemyDist, speedSurge)
    if not state.autoSpam then return false end
    if enemyDist > SPAM_ENEMY_RANGE then return false end
    if dist > SPAM_BALL_RANGE then return false end
    if effectiveSpeed < 12 then return false end
    if hasRapidParryExchange() then return true end
    if speedSurge and dist <= 22 then return true end
    if dist <= 11.5 and effectiveSpeed >= 24 then return true end
    return false
end

-- 15. ระบบ Boost FPS, No Render และ Ball ESP (ผสานจาก Infinity)
local function applyBoostFps(enabled)
    state.boostFps = (enabled == true)
    if state.boostFps then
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
                local okEn, wasEn = pcall(function() return obj.Enabled end)
                if okEn then
                    backup.effects[#backup.effects + 1] = { inst = obj, enabled = wasEn }
                    pcall(function() obj.Enabled = false end)
                end
            elseif obj:IsA("Decal") or obj:IsA("Texture") then
                local okTr, wasTr = pcall(function() return obj.Transparency end)
                if okTr then
                    backup.surfaces[#backup.surfaces + 1] = { inst = obj, transparency = wasTr }
                    pcall(function() obj.Transparency = 1 end)
                end
            elseif obj:IsA("Explosion") then
                pcall(function() obj.BlastPressure = 0 end)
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
                        if gs then gs.SavedQualityLevel = backup.savedQuality end
                    end
                end)
            end
            for i = 1, #backup.effects do
                local item = backup.effects[i]
                if item.inst and item.inst.Parent ~= nil then
                    pcall(function() item.inst.Enabled = item.enabled end)
                end
            end
            for i = 1, #backup.surfaces do
                local item = backup.surfaces[i]
                if item.inst and item.inst.Parent ~= nil then
                    pcall(function() item.inst.Transparency = item.transparency end)
                end
            end
        end
        state.fpsBackup = nil
    end
end

local function applyNoRender(enabled)
    state.noRender = (enabled == true)
    local mapFolder = Workspace:FindFirstChild("Map") or Workspace:FindFirstChild("Arena")
    if state.noRender then
        local cache = {}
        local targets = mapFolder and mapFolder:GetDescendants() or Workspace:GetDescendants()
        for i = 1, #targets do
            local obj = targets[i]
            if obj:IsA("BasePart") and not isPartInsideCharacter(obj) and obj.Name ~= "Baseplate" and obj.Transparency < 1 then
                local parentName = obj.Parent and obj.Parent.Name or ""
                if parentName ~= "Balls" and parentName ~= "TrainingBalls" and parentName ~= "Alive" then
                    cache[#cache + 1] = { inst = obj, transparency = obj.Transparency }
                    pcall(function() obj.Transparency = 0.85 end)
                end
            end
        end
        state.noRenderBackup = cache
    else
        if state.noRenderBackup then
            for i = 1, #state.noRenderBackup do
                local item = state.noRenderBackup[i]
                if item.inst and item.inst.Parent ~= nil then
                    pcall(function() item.inst.Transparency = item.transparency end)
                end
            end
        end
        state.noRenderBackup = nil
    end
end

local function ensureBallEsp()
    if not state.ballEsp then
        if state.espGui then
            state.espGui:Destroy()
            state.espGui = nil
            state.espLabel = nil
        end
        return
    end
    if not state.espGui then
        local bb = Instance.new("BillboardGui")
        bb.Name = "BallStatsBillboard"
        bb.Size = UDim2.fromOffset(180, 46)
        bb.StudsOffset = Vector3.new(0, 3.2, 0)
        bb.AlwaysOnTop = true
        parentProtectedGui(bb)

        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.fromScale(1, 1)
        lbl.BackgroundColor3 = Color3.fromRGB(16, 20, 28)
        lbl.BackgroundTransparency = 0.3
        lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
        lbl.Font = Enum.Font.GothamBold
        lbl.TextSize = 12
        lbl.Text = "BALL"
        lbl.Parent = bb
        Instance.new("UICorner", lbl).CornerRadius = UDim.new(0, 6)

        state.espGui = bb
        state.espLabel = lbl
    end
end

local function updateBallEsp(ballPart, speed, dist, targeted)
    if not state.ballEsp then
        if state.espGui then
            state.espGui:Destroy()
            state.espGui = nil
            state.espLabel = nil
        end
        return
    end
    ensureBallEsp()
    if state.espGui and state.espLabel then
        if ballPart and ballPart.Parent then
            state.espGui.Adornee = ballPart
            state.espGui.Enabled = true
            state.espLabel.Text = string.format("SPD: %d | DIST: %.1f\n%s", math.floor(speed + 0.5), dist, targeted and "[ TARGETING YOU ]" or "SAFE")
            state.espLabel.TextColor3 = targeted and Color3.fromRGB(255, 85, 95) or Color3.fromRGB(90, 235, 145)
        else
            state.espGui.Enabled = false
        end
    end
end

-- 16. ระบบ UI Controls & Smooth Tweening (ผสานสไตล์ Infinity + ปุ่มเดิมครบถ้วน)
local function tweenObj(inst, props, duration)
    local info = TweenInfo.new(duration or 0.2, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
    local tw = TweenService:Create(inst, info, props)
    tw:Play()
    return tw
end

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
        if not ignoreButtons then return false end
        for i = 1, #ignoreButtons do
            local b = ignoreButtons[i]
            if b and (inst == b or inst:IsDescendantOf(b)) then return true end
        end
        return false
    end

    dragHandle.InputBegan:Connect(function(input)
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
                    if activeInput == input then activeInput = nil end
                    blocked = false
                end
            end)
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if blocked or not activeInput or input ~= activeInput then return end
        local t = input.UserInputType
        if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
            local delta = input.Position - dragStart
            local targetPos = UDim2.new(
                startPos.X.Scale,
                startPos.X.Offset + delta.X,
                startPos.Y.Scale,
                startPos.Y.Offset + delta.Y
            )
            tweenObj(moveTarget, { Position = targetPos }, 0.08)
        end
    end)
end

local function attachButtonDragAndClick(btn, onToggleClick)
    local activeInput = nil
    local pressPos = nil
    local basePos = nil
    local wasDragged = false
    local DRAG_THRESHOLD = 6

    btn.InputBegan:Connect(function(input)
        local t = input.UserInputType
        if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
            activeInput = input
            pressPos = input.Position
            basePos = btn.Position
            wasDragged = false

            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
                    local shouldClick = (activeInput == input) and not wasDragged
                    if activeInput == input then activeInput = nil end
                    if shouldClick and type(onToggleClick) == "function" then
                        onToggleClick()
                    end
                    wasDragged = false
                end
            end)
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if not activeInput or input ~= activeInput then return end
        local t = input.UserInputType
        if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
            local delta = input.Position - pressPos
            if delta.Magnitude >= DRAG_THRESHOLD then
                wasDragged = true
            end
            if wasDragged then
                btn.Position = UDim2.new(
                    basePos.X.Scale,
                    basePos.X.Offset + delta.X,
                    basePos.Y.Scale,
                    basePos.Y.Offset + delta.Y
                )
            end
        end
    end)
end

for _, guiParent in ipairs({ playerGui, CoreGui }) do
    for _, name in ipairs({ "AutoParryHubGui", "SpamSeparateGui", "TiSeparateGui", "FurySeparateGui", "SlowSeparateGui", "RealMatchParryGui", "HubToggleQuickGui" }) do
        local old = guiParent:FindFirstChild(name)
        if old then old:Destroy() end
    end
end

local spamGui = nil
local spamBtn = nil
local tiGui = nil
local tiBtn = nil
local mainFrame = nil

local function setHubVisible(vis)
    state.hubVisible = (vis == true)
    if mainFrame then
        mainFrame.Visible = state.hubVisible
    end
end

local function styleToggleButton(btn, tagName, isOn)
    if not btn then return end
    local grad = btn:FindFirstChildOfClass("UIGradient")
    if isOn then
        btn.Text = string.format("%s (ON)", tagName)
        tweenObj(btn, { BackgroundColor3 = Color3.fromRGB(28, 168, 92) }, 0.2)
        if grad then
            grad.Color = ColorSequence.new(Color3.fromRGB(42, 198, 112), Color3.fromRGB(20, 128, 68))
        end
    else
        btn.Text = string.format("%s (OFF)", tagName)
        tweenObj(btn, { BackgroundColor3 = Color3.fromRGB(178, 42, 56) }, 0.2)
        if grad then
            grad.Color = ColorSequence.new(Color3.fromRGB(210, 58, 72), Color3.fromRGB(132, 26, 38))
        end
    end
end

-- ปุ่มลัดเปิด/ปิด Hub + ระบบ Keybind RightAlt (แบบ Infinity)
local quickToggleGui = Instance.new("ScreenGui")
quickToggleGui.Name = "HubToggleQuickGui"
quickToggleGui.ResetOnSpawn = false
quickToggleGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
parentProtectedGui(quickToggleGui)

local quickToggleBtn = Instance.new("TextButton")
quickToggleBtn.Name = "OpenCloseHubBtn"
quickToggleBtn.Size = UDim2.fromOffset(104, 32)
quickToggleBtn.Position = UDim2.new(0.02, 0, 0.04, 0)
quickToggleBtn.BackgroundColor3 = Color3.fromRGB(32, 36, 48)
quickToggleBtn.BorderSizePixel = 0
quickToggleBtn.Text = "HUB (RightAlt)"
quickToggleBtn.TextColor3 = Color3.fromRGB(240, 245, 255)
quickToggleBtn.Font = Enum.Font.GothamBold
quickToggleBtn.TextSize = 11
quickToggleBtn.ZIndex = 10
quickToggleBtn.Parent = quickToggleGui
Instance.new("UICorner", quickToggleBtn).CornerRadius = UDim.new(0, 8)

local qtStroke = Instance.new("UIStroke", quickToggleBtn)
qtStroke.Color = Color3.fromRGB(90, 110, 150)
qtStroke.Thickness = 1.2
qtStroke.Transparency = 0.35

quickToggleBtn.MouseButton1Click:Connect(function()
    setHubVisible(not state.hubVisible)
end)

trackConn("ToggleHubKey", UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.RightAlt then
        setHubVisible(not state.hubVisible)
    end
end))

local function createSpamUi()
    if spamGui then return end
    state.spamUiCreated = true

    local sg = Instance.new("ScreenGui")
    sg.Name = "SpamSeparateGui"
    sg.ResetOnSpawn = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    parentProtectedGui(sg)

    local btn = Instance.new("TextButton")
    btn.Name = "SpamToggleCard"
    btn.Size = UDim2.fromOffset(146, 60)
    btn.Position = UDim2.new(0.14, 0, 0.44, 0)
    btn.BorderSizePixel = 0
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 15
    btn.AutoButtonColor = false
    btn.ZIndex = 3
    btn.Parent = sg

    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 12)
    applyGradient(btn, Color3.fromRGB(210, 58, 72), Color3.fromRGB(132, 26, 38), 90)

    local st = Instance.new("UIStroke", btn)
    st.Color = Color3.fromRGB(130, 210, 255)
    st.Transparency = 0.45
    st.Thickness = 1.5

    attachButtonDragAndClick(btn, function()
        state.manualSpamActive = not state.manualSpamActive
        styleToggleButton(btn, "SPAM", state.manualSpamActive)
    end)

    spamGui = sg
    spamBtn = btn
    styleToggleButton(spamBtn, "SPAM", state.manualSpamActive)
end

local function createTiUi()
    if tiGui then return end
    state.tiUiCreated = true

    local sg = Instance.new("ScreenGui")
    sg.Name = "TiSeparateGui"
    sg.ResetOnSpawn = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    parentProtectedGui(sg)

    local btn = Instance.new("TextButton")
    btn.Name = "TiToggleCard"
    btn.Size = UDim2.fromOffset(146, 60)
    btn.Position = UDim2.new(0.86, -146, 0.44, 0)
    btn.BorderSizePixel = 0
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 15
    btn.AutoButtonColor = false
    btn.ZIndex = 3
    btn.Parent = sg

    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 12)
    applyGradient(btn, Color3.fromRGB(210, 58, 72), Color3.fromRGB(132, 26, 38), 90)

    local st = Instance.new("UIStroke", btn)
    st.Color = Color3.fromRGB(130, 210, 255)
    st.Transparency = 0.45
    st.Thickness = 1.5

    attachButtonDragAndClick(btn, function()
        state.triggerBotActive = not state.triggerBotActive
        state.triggeredThisTurn = false
        styleToggleButton(btn, "TI", state.triggerBotActive)
    end)

    tiGui = sg
    tiBtn = btn
    styleToggleButton(tiBtn, "TI", state.triggerBotActive)
end

local function setAutoFuryEnabled(enabled)
    state.autoFury = (enabled == true)
    if not state.autoFury then
        resetFuryCycleState()
        resetParryTracking()
    end
end

-- สร้าง Main Hub UI (พร้อมแถบ FPS | PING | STATS แบบ Infinity และ ScrollingFrame รองรับฟีเจอร์ครบทุกตัว)
local mainGui = Instance.new("ScreenGui")
mainGui.Name = "AutoParryHubGui"
mainGui.ResetOnSpawn = false
mainGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
parentProtectedGui(mainGui)

mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.fromOffset(296, 420)
mainFrame.Position = UDim2.new(0.5, -148, 0.08, 0)
mainFrame.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Parent = mainGui

Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 14)
applyGradient(mainFrame, Color3.fromRGB(24, 29, 42), Color3.fromRGB(14, 17, 26), 135)

local mainStroke = Instance.new("UIStroke", mainFrame)
mainStroke.Color = Color3.fromRGB(75, 95, 135)
mainStroke.Transparency = 0.35
mainStroke.Thickness = 1.5

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.Size = UDim2.new(1, 0, 0, 48)
topBar.BackgroundColor3 = Color3.fromRGB(28, 34, 48)
topBar.BorderSizePixel = 0
topBar.Active = true
topBar.ZIndex = 3
topBar.Parent = mainFrame
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 14)

local mainTitle = Instance.new("TextLabel")
mainTitle.Size = UDim2.new(1, -24, 0, 22)
mainTitle.Position = UDim2.fromOffset(12, 4)
mainTitle.BackgroundTransparency = 1
mainTitle.Text = "PARRY CONTROL HUB • PRO"
mainTitle.TextColor3 = Color3.fromRGB(240, 246, 255)
mainTitle.Font = Enum.Font.GothamBlack
mainTitle.TextSize = 13
mainTitle.TextXAlignment = Enum.TextXAlignment.Left
mainTitle.ZIndex = 4
mainTitle.Parent = topBar

local watermarkLabel = Instance.new("TextLabel")
watermarkLabel.Size = UDim2.new(1, -24, 0, 16)
watermarkLabel.Position = UDim2.fromOffset(12, 26)
watermarkLabel.BackgroundTransparency = 1
watermarkLabel.Text = "FPS: 60 | PING: 50 MS | MODE: Remote"
watermarkLabel.TextColor3 = Color3.fromRGB(150, 175, 220)
watermarkLabel.Font = Enum.Font.GothamSemibold
watermarkLabel.TextSize = 11
watermarkLabel.TextXAlignment = Enum.TextXAlignment.Left
watermarkLabel.ZIndex = 4
watermarkLabel.Parent = topBar

makeFrameDraggable(topBar, mainFrame)

local scrollList = Instance.new("ScrollingFrame")
scrollList.Name = "ControlsScroll"
scrollList.Size = UDim2.new(1, -12, 1, -56)
scrollList.Position = UDim2.fromOffset(6, 52)
scrollList.BackgroundTransparency = 1
scrollList.BorderSizePixel = 0
scrollList.ScrollBarThickness = 4
scrollList.ScrollBarImageColor3 = Color3.fromRGB(95, 120, 170)
scrollList.CanvasSize = UDim2.new(0, 0, 0, 0)
scrollList.AutomaticCanvasSize = Enum.AutomaticSize.Y
scrollList.ZIndex = 4
scrollList.Parent = mainFrame

local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 6)
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Parent = scrollList

local listPadding = Instance.new("UIPadding")
listPadding.PaddingLeft = UDim.new(0, 6)
listPadding.PaddingRight = UDim.new(0, 6)
listPadding.PaddingTop = UDim.new(0, 2)
listPadding.PaddingBottom = UDim.new(0, 8)
listPadding.Parent = scrollList

local layoutOrderCounter = 0
local function nextOrder()
    layoutOrderCounter += 1
    return layoutOrderCounter
end

local function makeSectionHeader(titleText)
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 0, 20)
    lbl.BackgroundTransparency = 1
    lbl.Text = "  " .. titleText
    lbl.TextColor3 = Color3.fromRGB(145, 175, 230)
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 11
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.LayoutOrder = nextOrder()
    lbl.ZIndex = 4
    lbl.Parent = scrollList
    return lbl
end

local function makeMainButton()
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 30)
    btn.BorderSizePixel = 0
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.LayoutOrder = nextOrder()
    btn.ZIndex = 4
    btn.Parent = scrollList

    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 9)
    applyGradient(btn, Color3.fromRGB(255, 255, 255), Color3.fromRGB(215, 220, 235), 90)

    local bStroke = Instance.new("UIStroke", btn)
    bStroke.Color = Color3.fromRGB(255, 255, 255)
    bStroke.Transparency = 0.85
    bStroke.Thickness = 1
    return btn
end

local function makeSliderControl(labelName, minVal, maxVal, stepVal, getVal, setVal)
    local holder = Instance.new("Frame")
    holder.Size = UDim2.new(1, 0, 0, 42)
    holder.BackgroundColor3 = Color3.fromRGB(28, 34, 48)
    holder.BorderSizePixel = 0
    holder.LayoutOrder = nextOrder()
    holder.ZIndex = 4
    holder.Parent = scrollList
    Instance.new("UICorner", holder).CornerRadius = UDim.new(0, 9)

    local titleLbl = Instance.new("TextLabel")
    titleLbl.Size = UDim2.new(0.65, 0, 0, 18)
    titleLbl.Position = UDim2.fromOffset(10, 4)
    titleLbl.BackgroundTransparency = 1
    titleLbl.Text = labelName
    titleLbl.TextColor3 = Color3.fromRGB(220, 230, 245)
    titleLbl.Font = Enum.Font.GothamSemibold
    titleLbl.TextSize = 11
    titleLbl.TextXAlignment = Enum.TextXAlignment.Left
    titleLbl.ZIndex = 5
    titleLbl.Parent = holder

    local valLbl = Instance.new("TextLabel")
    valLbl.Size = UDim2.new(0.35, -10, 0, 18)
    valLbl.Position = UDim2.new(0.65, 0, 0, 4)
    valLbl.BackgroundTransparency = 1
    valLbl.Text = tostring(getVal())
    valLbl.TextColor3 = Color3.fromRGB(115, 210, 255)
    valLbl.Font = Enum.Font.GothamBold
    valLbl.TextSize = 11
    valLbl.TextXAlignment = Enum.TextXAlignment.Right
    valLbl.ZIndex = 5
    valLbl.Parent = holder

    local barBg = Instance.new("Frame")
    barBg.Size = UDim2.new(1, -20, 0, 6)
    barBg.Position = UDim2.fromOffset(10, 28)
    barBg.BackgroundColor3 = Color3.fromRGB(45, 55, 78)
    barBg.BorderSizePixel = 0
    barBg.ZIndex = 5
    barBg.Parent = holder
    Instance.new("UICorner", barBg).CornerRadius = UDim.new(1, 0)

    local fill = Instance.new("Frame")
    fill.Size = UDim2.new(math.clamp((getVal() - minVal) / (maxVal - minVal), 0, 1), 0, 1, 0)
    fill.BackgroundColor3 = Color3.fromRGB(70, 165, 255)
    fill.BorderSizePixel = 0
    fill.ZIndex = 6
    fill.Parent = barBg
    Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

    local hitBtn = Instance.new("TextButton")
    hitBtn.Size = UDim2.new(1, 0, 0, 20)
    hitBtn.Position = UDim2.new(0, 0, 0.5, -10)
    hitBtn.BackgroundTransparency = 1
    hitBtn.Text = ""
    hitBtn.ZIndex = 7
    hitBtn.Parent = barBg

    local dragging = false
    local function updateFromX(screenX)
        local ratio = math.clamp((screenX - barBg.AbsolutePosition.X) / math.max(barBg.AbsoluteSize.X, 1), 0, 1)
        local raw = minVal + (maxVal - minVal) * ratio
        local stepped = math.clamp(math.floor(raw / stepVal + 0.5) * stepVal, minVal, maxVal)
        setVal(stepped)
        valLbl.Text = tostring(stepped)
        fill.Size = UDim2.new(math.clamp((stepped - minVal) / (maxVal - minVal), 0, 1), 0, 1, 0)
    end

    hitBtn.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            updateFromX(inp.Position.X)
        end
    end)

    UserInputService.InputChanged:Connect(function(inp)
        if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
            updateFromX(inp.Position.X)
        end
    end)

    UserInputService.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            if dragging then
                dragging = false
                saveUserConfig()
            end
        end
    end)

    return function()
        local v = getVal()
        valLbl.Text = tostring(v)
        fill.Size = UDim2.new(math.clamp((v - minVal) / (maxVal - minVal), 0, 1), 0, 1, 0)
    end
end

-- สร้างหมวดหมู่ปุ่มทั้งหมด
makeSectionHeader("COMBAT & PARRY")
local btnAutoParry = makeMainButton()
local btnAutoSpam = makeMainButton()
local btnAutoFury = makeMainButton()
local btnParryMethod = makeMainButton()
local btnAimMode = makeMainButton()
local refreshAccSlider = makeSliderControl("Parry Accuracy (%)", 1, 100, 1, function() return state.parryAccuracy end, function(v) state.parryAccuracy = v end)
local refreshRangeSlider = makeSliderControl("Parry Range Bonus (+Studs)", 0, 10, 1, function() return state.parryRangeBonus end, function(v) state.parryRangeBonus = v end)

makeSectionHeader("SMART DEFENSES (INFINITY)")
local btnAntiCurve = makeMainButton()
local btnBackAntiCurve = makeMainButton()
local btnCooldownProt = makeMainButton()
local btnAutoAbility = makeMainButton()

makeSectionHeader("VISUALS, FPS & UTILITIES")
local btnBallEsp = makeMainButton()
local btnBoostFps = makeMainButton()
local btnNoRender = makeMainButton()
local btnAntiAfk = makeMainButton()
local btnOpenSpamUi = makeMainButton()
local btnOpenTiUi = makeMainButton()

local function setButtonGradient(btn, cTop, cBot)
    tweenObj(btn, { BackgroundColor3 = cTop }, 0.2)
    local g = btn:FindFirstChildOfClass("UIGradient")
    if g then
        g.Color = ColorSequence.new(cTop, cBot)
    end
end

local function applyToggleStyle(btn, label, isOn, offC1, offC2)
    if isOn then
        btn.Text = label .. " (ON)"
        setButtonGradient(btn, Color3.fromRGB(40, 192, 108), Color3.fromRGB(22, 128, 68))
    else
        btn.Text = label .. " (OFF)"
        setButtonGradient(btn, offC1 or Color3.fromRGB(205, 55, 70), offC2 or Color3.fromRGB(130, 26, 38))
    end
end

local function refreshUi()
    applyToggleStyle(btnAutoParry, "Auto Parry", state.autoParry)
    applyToggleStyle(btnAutoSpam, "Auto Spam", state.autoSpam)
    applyToggleStyle(btnAutoFury, "Slashes of Fury 25x", state.autoFury)

    btnParryMethod.Text = string.format("Parry Method: %s", getParryMethod())
    setButtonGradient(btnParryMethod, Color3.fromRGB(52, 125, 225), Color3.fromRGB(32, 78, 165))

    btnAimMode.Text = string.format("Aim / Curve: %s", getAimMode())
    setButtonGradient(btnAimMode, Color3.fromRGB(128, 72, 218), Color3.fromRGB(78, 40, 148))

    applyToggleStyle(btnAntiCurve, "Anti-Curve", state.antiCurve, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    applyToggleStyle(btnBackAntiCurve, "Backwards Anti-Curve", state.backwardsAntiCurve, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    applyToggleStyle(btnCooldownProt, "Cooldown Protection", state.cooldownProtection, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    applyToggleStyle(btnAutoAbility, "Auto Ability", state.autoAbility, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))

    applyToggleStyle(btnBallEsp, "Ball Stats ESP", state.ballEsp, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    applyToggleStyle(btnBoostFps, "Boost FPS", state.boostFps, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    applyToggleStyle(btnNoRender, "No Render Arena", state.noRender, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    applyToggleStyle(btnAntiAfk, "Anti-AFK", state.antiAfk, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))

    if state.spamUiCreated then
        btnOpenSpamUi.Text = "UI SPAM: Created"
        setButtonGradient(btnOpenSpamUi, Color3.fromRGB(66, 135, 245), Color3.fromRGB(38, 84, 178))
    else
        btnOpenSpamUi.Text = "Open UI SPAM"
        setButtonGradient(btnOpenSpamUi, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    end

    if state.tiUiCreated then
        btnOpenTiUi.Text = "UI TI: Created"
        setButtonGradient(btnOpenTiUi, Color3.fromRGB(66, 135, 245), Color3.fromRGB(38, 84, 178))
    else
        btnOpenTiUi.Text = "Open UI TI"
        setButtonGradient(btnOpenTiUi, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    end

    refreshAccSlider()
    refreshRangeSlider()
    styleToggleButton(spamBtn, "SPAM", state.manualSpamActive)
    styleToggleButton(tiBtn, "TI", state.triggerBotActive)
end

-- เชื่อมปุ่มทั้งหมดกับ State + AutoSave
btnAutoParry.MouseButton1Click:Connect(function()
    state.autoParry = not state.autoParry
    resetParryTracking()
    saveUserConfig()
    refreshUi()
end)

btnAutoSpam.MouseButton1Click:Connect(function()
    state.autoSpam = not state.autoSpam
    saveUserConfig()
    refreshUi()
end)

btnAutoFury.MouseButton1Click:Connect(function()
    setAutoFuryEnabled(not state.autoFury)
    saveUserConfig()
    refreshUi()
end)

btnParryMethod.MouseButton1Click:Connect(function()
    state.parryMethodIndex = (state.parryMethodIndex % #PARRY_METHODS) + 1
    saveUserConfig()
    refreshUi()
end)

btnAimMode.MouseButton1Click:Connect(function()
    state.aimModeIndex = (state.aimModeIndex % #AIM_MODES) + 1
    saveUserConfig()
    refreshUi()
end)

btnAntiCurve.MouseButton1Click:Connect(function()
    state.antiCurve = not state.antiCurve
    saveUserConfig()
    refreshUi()
end)

btnBackAntiCurve.MouseButton1Click:Connect(function()
    state.backwardsAntiCurve = not state.backwardsAntiCurve
    saveUserConfig()
    refreshUi()
end)

btnCooldownProt.MouseButton1Click:Connect(function()
    state.cooldownProtection = not state.cooldownProtection
    saveUserConfig()
    refreshUi()
end)

btnAutoAbility.MouseButton1Click:Connect(function()
    state.autoAbility = not state.autoAbility
    saveUserConfig()
    refreshUi()
end)

btnBallEsp.MouseButton1Click:Connect(function()
    state.ballEsp = not state.ballEsp
    saveUserConfig()
    refreshUi()
end)

btnBoostFps.MouseButton1Click:Connect(function()
    applyBoostFps(not state.boostFps)
    saveUserConfig()
    refreshUi()
end)

btnNoRender.MouseButton1Click:Connect(function()
    applyNoRender(not state.noRender)
    saveUserConfig()
    refreshUi()
end)

btnAntiAfk.MouseButton1Click:Connect(function()
    state.antiAfk = not state.antiAfk
    saveUserConfig()
    refreshUi()
end)

btnOpenSpamUi.MouseButton1Click:Connect(function()
    createSpamUi()
    refreshUi()
end)

btnOpenTiUi.MouseButton1Click:Connect(function()
    createTiUi()
    refreshUi()
end)

-- 17. อัปเดต FPS / Ping Watermark บน Hub แบบเรียลไทม์
local fpsFrames = 0
local fpsClock = os.clock()
local currentFps = 60

trackConn("FpsCounter", RunService.RenderStepped:Connect(function()
    if state.destroyed then return end
    fpsFrames += 1
    local now = os.clock()
    if (now - fpsClock) >= 0.5 then
        currentFps = math.floor((fpsFrames / (now - fpsClock)) + 0.5)
        fpsFrames = 0
        fpsClock = now
        if watermarkLabel and watermarkLabel.Parent then
            watermarkLabel.Text = string.format("FPS: %d | PING: %d MS | %s", currentFps, math.floor(state.latestPingMs + 0.5), getParryMethod())
        end
    end
end))

-- 18. Main Loop (PreSimulation / Heartbeat สำหรับการคำนวณ Parry + Anti-Curve + Fury + AutoAbility)
local clashSpamAcc = 0
local manualSpamAcc = 0
local wasTargeted = false
local wasFuryActiveOrRunning = false

local loopEvent = RunService.PreSimulation or RunService.Heartbeat
trackConn("MainCombatLoop", loopEvent:Connect(function(dt)
    if state.destroyed then return end

    if state.manualSpamActive then
        manualSpamAcc += dt
        if manualSpamAcc >= SPAM_INTERVAL then
            manualSpamAcc -= SPAM_INTERVAL
            if manualSpamAcc >= SPAM_INTERVAL then manualSpamAcc = 0 end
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
        updateBallEsp(nil, 0, 0, false)
        return
    end

    local myPos = myHrp.Position
    local ballInst, ballPart = getRealBall(myPos)

    -- ระบบ Slashes of Fury 25x
    local furyBusyNow = false
    if state.autoFury then
        local abilityActive, furyCatch = getSlashesOfFuryState(localPlayer.Character, myPos, ballPart)

        if furyCatch then
            if not state.lastFuryCatch then state.furyFiredThisCatch = false end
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
            if not state.lastFuryActive then state.furyFiredThisCatch = false end
            state.lastFuryActive = true
            state.furyHoldingForCatch = true
            clashSpamAcc = 0
            furyBusyNow = true
            wasFuryActiveOrRunning = true
        else
            resetFuryCycleState()
        end
    else
        resetFuryCycleState()
    end

    if state.furyBurstRunning then
        furyBusyNow = true
        wasFuryActiveOrRunning = true
    end

    if furyBusyNow then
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
        state.lastDist = math.huge
        state.lastBallPos = nil
        state.lastVelDir = nil
        state.lastBallRef = nil
        updateBallEsp(nil, 0, 0, false)
        return
    end

    if state.lastBallRef ~= ballPart then
        state.lastBallRef = ballPart
        wasTargeted = false
        state.parriedThisTurn = false
        state.triggeredThisTurn = false
        state.lastApproachSpeed = 0
        state.lastVelMag = 0
        state.lastDist = math.huge
        state.lastBallPos = ballPart.Position
        state.lastVelDir = nil
    end

    local ballPos = ballPart.Position
    local vel = ballPart.AssemblyLinearVelocity
    local speed = vel.Magnitude

    if dt > 0 and state.lastBallPos then
        local movedDelta = (ballPos - state.lastBallPos).Magnitude / dt
        if speed < 2.0 and movedDelta > speed then
            local dirStep = (ballPos - state.lastBallPos)
            if dirStep.Magnitude > 0.0001 then
                vel = dirStep.Unit * movedDelta
                speed = movedDelta
            end
        end
    end
    state.lastBallPos = ballPos

    local toMe = myPos - ballPos
    local dist = toMe.Magnitude
    local targeted = isTargetingMe(ballInst, ballPart, ballPos, vel, myPos)

    updateBallEsp(ballPart, speed, dist, targeted)

    if not targeted then
        clashSpamAcc = 0
        wasTargeted = false
        state.parriedThisTurn = false
        state.triggeredThisTurn = false
        state.lastApproachSpeed = 0
        state.lastVelMag = speed
        state.lastDist = dist
        state.lastVelDir = (speed > 1) and vel.Unit or nil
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

    local dropSpeed = math.max(0, -vel.Y)
    local isHighDrop = (ballPos.Y > myPos.Y + 7) and (vel.Y < -6) and (dist < 42)
    local realtimeSpeed = math.max(approachSpeed, isHighDrop and (dropSpeed * 0.85) or approachSpeed)

    local speedSurge = (state.lastApproachSpeed > 4 and realtimeSpeed > state.lastApproachSpeed * 1.45 + 14)
        or (state.lastVelMag > 4 and speed > state.lastVelMag * 1.5 + 16)

    if state.parriedThisTurn and speedSurge and dist < 24 then
        state.parriedThisTurn = false
    end

    -- TriggerBot (TI)
    if state.triggerBotActive and not state.triggeredThisTurn and (realtimeSpeed > 6.5 or speed > 14) then
        if (os.clock() - state.lastTriggerClock) >= 0.032 and not isParryOnCooldown() then
            local fired = pcall(fireParryOnce, "TI", true)
            if fired then
                state.triggeredThisTurn = true
                state.parriedThisTurn = true
                state.lastTriggerClock = os.clock()
            end
        end
    end

    local pingMs = state.latestPingMs
    local pingSec = math.clamp(pingMs / 1000, 0.005, 0.22)
    local enemyDist = getNearestEnemyDistance(myPos)
    local parryRadius = computeEnhancedParryRadius(
        math.max(speed, realtimeSpeed),
        pingMs,
        isHighDrop,
        dropSpeed,
        enemyDist,
        ballPos,
        vel,
        myPos
    )

    state.lastApproachSpeed = realtimeSpeed
    state.lastVelMag = speed
    state.lastDist = dist
    if speed > 1 then
        state.lastVelDir = vel.Unit
    end

    -- ถ้ากำลังล่องหน Phantom อยู่ ให้ชะลอการตีจนกว่าบอลจะประชิดจริงๆ
    if isCharacterInvisible(localPlayer.Character) and dist > 11 then
        return
    end

    -- Auto Spam
    if shouldRunAutoSpam(dist, realtimeSpeed, enemyDist, speedSurge) then
        clashSpamAcc += dt
        if clashSpamAcc >= SPAM_INTERVAL then
            clashSpamAcc -= SPAM_INTERVAL
            if clashSpamAcc >= SPAM_INTERVAL then clashSpamAcc = 0 end
            pcall(fireParryOnce, "SPAM", false)
        end
        return
    else
        clashSpamAcc = 0
    end

    -- Auto Parry + Auto Ability Fallback
    if state.autoParry and not state.parriedThisTurn and parryRadius > 0 and (speed > 2.5 or isHighDrop) then
        local pingLead = math.clamp(pingSec * 0.85, 0.005, 0.20)
        local predictedDist = math.max(0, dist - (realtimeSpeed * pingLead))
        local dropTrigger = isHighDrop and (dist <= math.max(parryRadius, 14))

        if dist <= parryRadius or predictedDist <= (parryRadius * 0.92) or dropTrigger then
            if isParryOnCooldown() then
                -- หาก Parry ติดคูลดาวน์ ให้ลองใช้ Auto Ability ช่วยชีวิตถ้าเปิดไว้
                tryTriggerAutoAbility()
                return
            end

            local cooldownPassed = (os.clock() - state.lastParryClock) >= PARRY_COOLDOWN
            if cooldownPassed then
                -- หากบอลเร็วจัด (> 180) และเปิด Auto Ability ไว้ ให้ใช้สกิลสวนกลับได้
                if state.autoAbility and speed >= 180 and dist <= (parryRadius * 0.85) then
                    if tryTriggerAutoAbility() then
                        state.parriedThisTurn = true
                        return
                    end
                end

                local fired = pcall(fireParryOnce, "PARRY", true)
                if fired then
                    state.parriedThisTurn = true
                end
            end
        end
    end
end))

-- 19. คืนค่าสถานะภาพถ้าเปิดไว้ใน Config ก่อนหน้า
if state.boostFps then applyBoostFps(true) end
if state.noRender then applyNoRender(true) end

-- 20. ฟังก์ชัน Destroy / API ภายนอก
local function destroyAll()
    if state.destroyed then return end
    state.destroyed = true
    state.autoParry = false
    state.autoSpam = false
    state.autoFury = false
    state.manualSpamActive = false
    state.triggerBotActive = false
    state.furyBurstRunning = false
    resetFuryCycleState()

    if state.boostFps then applyBoostFps(false) end
    if state.noRender then applyNoRender(false) end

    cleanupResources(state.connections)
    table.clear(state.connections)

    if state.espGui then state.espGui:Destroy() end
    if mainGui then mainGui:Destroy() end
    if quickToggleGui then quickToggleGui:Destroy() end
    if spamGui then spamGui:Destroy() end
    if tiGui then tiGui:Destroy() end

    if rawget(env, "AutoParryHub") == api then
        rawset(env, "AutoParryHub", nil)
    end
end

api = {
    SetAutoParry = function(v) state.autoParry = (v == true); resetParryTracking(); saveUserConfig(); refreshUi() end,
    SetAutoSpam = function(v) state.autoSpam = (v == true); saveUserConfig(); refreshUi() end,
    SetAutoFury = function(v) setAutoFuryEnabled(v); saveUserConfig(); refreshUi() end,
    SetParryMethod = function(m)
        for i, name in ipairs(PARRY_METHODS) do
            if string.lower(name) == string.lower(tostring(m)) then
                state.parryMethodIndex = i
                saveUserConfig()
                refreshUi()
                break
            end
        end
    end,
    SetAimMode = function(modeName)
        for i, m in ipairs(AIM_MODES) do
            if string.lower(m) == string.lower(tostring(modeName)) then
                state.aimModeIndex = i
                saveUserConfig()
                refreshUi()
                break
            end
        end
    end,
    SetAntiCurve = function(v) state.antiCurve = (v == true); saveUserConfig(); refreshUi() end,
    SetBoostFps = function(v) applyBoostFps(v); saveUserConfig(); refreshUi() end,
    SetNoRender = function(v) applyNoRender(v); saveUserConfig(); refreshUi() end,
    SetBallEsp = function(v) state.ballEsp = (v == true); saveUserConfig(); refreshUi() end,
    SetVisible = function(v) setHubVisible(v) end,
    OpenSpamUi = function() createSpamUi(); refreshUi() end,
    OpenTiUi = function() createTiUi(); refreshUi() end,
    TriggerSlashedOfFury = function(count) runSlashedOfFuryBurst(count) end,
    Destroy = destroyAll,
}

rawset(env, "AutoParryHub", api)
resolveRefs(true)
refreshUi()
return api
