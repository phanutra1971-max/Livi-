if not game:IsLoaded() then
    game.Loaded:Wait()
end

local env = (getgenv and getgenv()) or _G

do
    local prev = rawget(env, "AutoParryHub")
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
local VirtualUser = game:GetService("VirtualUser")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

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
local PARRY_ACCURACY = 1.0 -- ปรับเพิ่ม/ลดความไวระยะตีตามความเร็วบอล (สไตล์ระบบเดิม)
local SPAM_BURST_WINDOW = 0.125
local SPAM_ENEMY_RANGE = 35
local SPAM_BALL_RANGE = 50
local FROZEN_MEMORY_DURATION = 1.35

local AIM_MODES = { "Camera", "Straight", "Up", "Back", "Left", "Right", "Random" }
local SPOOF_DEVICES = { "PC", "Mobile", "Console" }

local state = {
    autoParry = true,
    autoSpam = true,
    autoFury = false,
    aimModeIndex = 1,
    boostFps = false,
    spoofDeviceIndex = 1,
    antiAfk = false,
    autoPreclick = false,
    autoAbility = false,
    hitFreeze = false,
    fovValue = 70,
    spamUiCreated = false,
    tiUiCreated = false,
    furyBurstRunning = false,
    furyHoldingForCatch = false,
    furyFiredThisCatch = false,
    lastFuryCatch = false,
    lastFuryActive = false,
    furyStartParryCount = nil,
    manualSpamActive = false,
    triggerBotActive = false,
    hubVisible = true,
    destroyed = false,
    lastParryClock = 0,
    lastTriggerClock = 0,
    lastPreclickClock = 0,
    lastAbilityClock = 0,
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
    lastBallRef = nil,
    lastFrozenSpeed = 0,
    lastFrozenApproach = 0,
    frozenMemoryUntil = 0,
    cachedRefs = nil,
    lastRefCheck = 0,
    fpsBackup = nil,
    defaultFov = nil,
    connections = {},
}

local api = nil

local function trackConn(conn)
    if conn then
        state.connections[#state.connections + 1] = conn
    end
    return conn
end

local function getSpoofDevice()
    return SPOOF_DEVICES[state.spoofDeviceIndex] or "PC"
end

local function resetParryTracking(keepFrozenMemory)
    state.parriedThisTurn = false
    state.triggeredThisTurn = false
    state.lastApproachSpeed = 0
    state.lastVelMag = 0
    state.lastDist = math.huge
    state.lastBallPos = nil
    state.lastParryClock = os.clock()
    if not keepFrozenMemory then
        state.lastFrozenSpeed = 0
        state.lastFrozenApproach = 0
        state.frozenMemoryUntil = 0
    end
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

-- Spoof Hook สำหรับ RemoteEvent เฉพาะจุดที่ปลอดภัยและไม่ทับระบบหลัก
do
    if not rawget(env, "ParryHubSpoofInstalled") then
        rawset(env, "ParryHubSpoofInstalled", true)
        pcall(function()
            if hookfunction and newcclosure then
                local dummyRemote = Instance.new("RemoteEvent")
                local origFire = dummyRemote.FireServer
                local hooked
                hooked = hookfunction(origFire, newcclosure(function(self, ...)
                    if not state.destroyed then
                        local firstArg = select(1, ...)
                        if firstArg == "X-23" then
                            return
                        end
                    end
                    return hooked(self, ...)
                end))
                dummyRemote:Destroy()
            end
        end)
    end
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

local function getSpoofedInputArg()
    local spoof = getSpoofDevice()
    if spoof == "Mobile" then
        return "Touch"
    elseif spoof == "Console" then
        return "Gamepad"
    end

    local argName = "Mouse"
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
    return argName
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
    local argName = getSpoofedInputArg()
    pcall(function()
        bir:Send(argName)
    end)
end

local function triggerHitFreezeEffect()
    if not state.hitFreeze then
        return
    end
    local cam = Workspace.CurrentCamera
    if not cam then
        return
    end
    task.spawn(function()
        local origFov = cam.FieldOfView
        pcall(function()
            cam.FieldOfView = math.max(30, origFov - 5)
        end)
        task.wait(0.035)
        if not state.destroyed and Workspace.CurrentCamera then
            pcall(function()
                Workspace.CurrentCamera.FieldOfView = state.fovValue or origFov
            end)
        end
    end)
end

local function tryFireAutoAbility(dist, approachSpeed, isHighDrop)
    if not state.autoAbility then
        return
    end
    local now = os.clock()
    if (now - state.lastAbilityClock) < 0.35 then
        return
    end
    if approachSpeed < 32 and not isHighDrop then
        return
    end
    if dist > 26 then
        return
    end
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local abRemote = remotes and remotes:FindFirstChild("AbilityButtonPress")
    if abRemote and abRemote:IsA("RemoteEvent") then
        state.lastAbilityClock = now
        pcall(function()
            abRemote:FireServer()
        end)
    elseif abRemote and abRemote:IsA("BindableEvent") then
        state.lastAbilityClock = now
        pcall(function()
            abRemote:Fire()
        end)
    end
end

local function fireParryOnce(modeLabel, countAsParryEvent)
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
    local isVR = false
    pcall(function()
        isVR = UserInputService.VREnabled == true
    end)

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
            triggerHitFreezeEffect()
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
    resolveRefs(true)

    local char = localPlayer.Character
    local startCount = tonumber(getCharAttrOrValue(char, { "ServerParryCount" }))
    local firedInCycle = 0

    task.spawn(function()
        for _ = 1, firstBatch do
            if state.destroyed or not state.autoFury or firedInCycle >= maxCap then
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
        while not state.destroyed and state.autoFury and firedInCycle < maxCap and safetyGuard < (maxCap * 2) do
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
        resetParryTracking(true)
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

local function isTargetingMe(ballInst, ballPart, ballPos, vel, myPos)
    local targetName = getBallTargetName(ballInst, ballPart)
    if targetName ~= nil and targetName ~= "" then
        return targetName == localPlayer.Name
    end

    local speed = vel.Magnitude
    if speed < 3.5 then
        return os.clock() <= state.frozenMemoryUntil
    end

    local toMe = myPos - ballPos
    if toMe.Magnitude <= 0.01 then
        return false
    end

    local dot = vel.Unit:Dot(toMe.Unit)
    local horizOffset = Vector3.new(toMe.X, 0, toMe.Z).Magnitude
    if ballPos.Y > myPos.Y + 7 and horizOffset < 22 and vel.Y < -6 then
        return dot >= 0.25
    end
    return dot >= 0.45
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

-- ระบบคำนวณระยะตีอิงตามสูตรของระบบเดิม + ขยายวงตามความเร็วบอล + จำความเร็วบอลตอนถูกหยุดนิ่ง
local function computeLegacyParryRadius(speed, pingMs, isHighDrop, dropSpeed, enemyDist)
    local now = os.clock()
    local rememberedSpeed = (now <= state.frozenMemoryUntil) and math.max(state.lastFrozenSpeed, state.lastFrozenApproach) or 0
    local liveSpeed = math.max(speed, isHighDrop and (dropSpeed * 0.9) or speed, rememberedSpeed)
    if liveSpeed <= 1.5 and not isHighDrop then
        return 0
    end

    local speedExpansion = math.min(math.max(liveSpeed - 25, 0) * 0.045, 22.0) * PARRY_ACCURACY
    local baseDiv = 2.4 + math.min(math.max(liveSpeed - 2.4, 0), 650) * 0.002 * PARRY_ACCURACY
    local legacyRadius = (pingMs / 10) + math.max(liveSpeed / math.max(baseDiv, 0.1), 2.4) + speedExpansion

    if enemyDist <= 22 then
        legacyRadius += 2.5
    end
    if isHighDrop then
        legacyRadius += 3.5
    end
    if rememberedSpeed > 18 and speed <= 4.0 then
        legacyRadius += 3.0
    end

    return math.clamp(legacyRadius, 8.0, 82.0)
end

-- Auto Spam แม่นยำขึ้น: กรองเฉพาะจังหวะที่บอลพุ่งเข้าหาเราจริงและมีอัตราเร่ง/ระยะปะทะ ไม่ใช่แค่เดินผ่าน
local function shouldRunAutoSpam(dist, approachSpeed, speed, enemyDist, speedSurge)
    if not state.autoSpam then
        return false
    end
    if enemyDist > SPAM_ENEMY_RANGE then
        return false
    end
    if dist > SPAM_BALL_RANGE then
        return false
    end
    if approachSpeed < 16 or speed < 16 then
        return false
    end
    if hasRapidParryExchange() and approachSpeed >= 18 then
        return true
    end
    if speedSurge and dist <= 22 and approachSpeed >= 22 then
        return true
    end
    if dist <= 11.5 and approachSpeed >= 28 then
        return true
    end
    return false
end

local function applyFov(value)
    local num = math.clamp(tonumber(value) or 70, 40, 120)
    state.fovValue = num
    local cam = Workspace.CurrentCamera
    if cam then
        if state.defaultFov == nil then
            state.defaultFov = cam.FieldOfView
        end
        pcall(function()
            cam.FieldOfView = num
        end)
    end
end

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

-- Anti-AFK listener
trackConn(localPlayer.Idled:Connect(function()
    if not state.destroyed and state.antiAfk then
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end
end))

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
                    if activeInput == input then
                        activeInput = nil
                    end
                    blocked = false
                end
            end)
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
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
                    if activeInput == input then
                        activeInput = nil
                    end
                    if shouldClick and type(onToggleClick) == "function" then
                        onToggleClick()
                    end
                    wasDragged = false
                end
            end)
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if not activeInput or input ~= activeInput then
            return
        end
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

for _, name in ipairs({ "AutoParryHubGui", "SpamSeparateGui", "TiSeparateGui", "FurySeparateGui", "SlowSeparateGui", "RealMatchParryGui", "HubToggleQuickGui" }) do
    local old = playerGui:FindFirstChild(name)
    if old then
        old:Destroy()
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
    if not btn then
        return
    end
    local grad = btn:FindFirstChildOfClass("UIGradient")
    if isOn then
        btn.Text = string.format("%s (ON)", tagName)
        btn.BackgroundColor3 = Color3.fromRGB(28, 168, 92)
        if grad then
            grad.Color = ColorSequence.new(Color3.fromRGB(42, 198, 112), Color3.fromRGB(20, 128, 68))
        end
    else
        btn.Text = string.format("%s (OFF)", tagName)
        btn.BackgroundColor3 = Color3.fromRGB(178, 42, 56)
        if grad then
            grad.Color = ColorSequence.new(Color3.fromRGB(210, 58, 72), Color3.fromRGB(132, 26, 38))
        end
    end
end

local quickToggleGui = Instance.new("ScreenGui")
quickToggleGui.Name = "HubToggleQuickGui"
quickToggleGui.ResetOnSpawn = false
quickToggleGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
quickToggleGui.Parent = playerGui

local quickToggleBtn = Instance.new("TextButton")
quickToggleBtn.Name = "OpenCloseHubBtn"
quickToggleBtn.Size = UDim2.fromOffset(96, 32)
quickToggleBtn.Position = UDim2.new(0.02, 0, 0.04, 0)
quickToggleBtn.BackgroundColor3 = Color3.fromRGB(32, 36, 48)
quickToggleBtn.BorderSizePixel = 0
quickToggleBtn.Text = "UI: ON/OFF"
quickToggleBtn.TextColor3 = Color3.fromRGB(240, 245, 255)
quickToggleBtn.Font = Enum.Font.GothamBold
quickToggleBtn.TextSize = 12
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

local function createSpamUi()
    if spamGui then
        return
    end
    state.spamUiCreated = true

    local sg = Instance.new("ScreenGui")
    sg.Name = "SpamSeparateGui"
    sg.ResetOnSpawn = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.Parent = playerGui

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
    if tiGui then
        return
    end
    state.tiUiCreated = true

    local sg = Instance.new("ScreenGui")
    sg.Name = "TiSeparateGui"
    sg.ResetOnSpawn = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.Parent = playerGui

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
        resetParryTracking(false)
    end
end

local mainGui = Instance.new("ScreenGui")
mainGui.Name = "AutoParryHubGui"
mainGui.ResetOnSpawn = false
mainGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
mainGui.Parent = playerGui

mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.fromOffset(286, 414)
mainFrame.Position = UDim2.new(0.5, -143, 0.06, 0)
mainFrame.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Parent = mainGui

Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 14)
applyGradient(mainFrame, Color3.fromRGB(24, 29, 42), Color3.fromRGB(16, 19, 28), 135)

local mainStroke = Instance.new("UIStroke", mainFrame)
mainStroke.Color = Color3.fromRGB(75, 95, 135)
mainStroke.Transparency = 0.35
mainStroke.Thickness = 1.5

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.Size = UDim2.new(1, 0, 0, 34)
topBar.BackgroundColor3 = Color3.fromRGB(32, 38, 54)
topBar.BorderSizePixel = 0
topBar.Active = true
topBar.ZIndex = 3
topBar.Parent = mainFrame
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 14)

local mainTitle = Instance.new("TextLabel")
mainTitle.Size = UDim2.new(1, -24, 1, 0)
mainTitle.Position = UDim2.fromOffset(12, 0)
mainTitle.BackgroundTransparency = 1
mainTitle.Text = "PARRY CONTROL HUB + SPOOF"
mainTitle.TextColor3 = Color3.fromRGB(240, 246, 255)
mainTitle.Font = Enum.Font.GothamBlack
mainTitle.TextSize = 13
mainTitle.TextXAlignment = Enum.TextXAlignment.Left
mainTitle.ZIndex = 4
mainTitle.Parent = topBar

makeFrameDraggable(topBar, mainFrame)

local function makeMainButton(yPos)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -24, 0, 28)
    btn.Position = UDim2.fromOffset(12, yPos)
    btn.BorderSizePixel = 0
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.ZIndex = 4
    btn.Parent = mainFrame

    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 9)
    applyGradient(btn, Color3.fromRGB(255, 255, 255), Color3.fromRGB(215, 220, 235), 90)

    local bStroke = Instance.new("UIStroke", btn)
    bStroke.Color = Color3.fromRGB(255, 255, 255)
    bStroke.Transparency = 0.85
    bStroke.Thickness = 1
    return btn
end

local btnAutoParry = makeMainButton(40)
local btnAutoSpam = makeMainButton(72)
local btnAutoFury = makeMainButton(104)
local btnAimMode = makeMainButton(136)
local btnSpoofDevice = makeMainButton(168)
local btnPreclick = makeMainButton(200)
local btnAutoAbility = makeMainButton(232)
local btnAntiAfk = makeMainButton(264)
local btnHitFreeze = makeMainButton(296)
local btnBoostFps = makeMainButton(328)
local btnOpenSpamUi = makeMainButton(360)
local btnOpenTiUi = makeMainButton(386)
btnOpenSpamUi.Size = UDim2.new(0.5, -15, 0, 24)
btnOpenTiUi.Position = UDim2.new(0.5, 3, 0, 360)
btnOpenTiUi.Size = UDim2.new(0.5, -15, 0, 24)

local function setButtonGradient(btn, cTop, cBot)
    btn.BackgroundColor3 = cTop
    local g = btn:FindFirstChildOfClass("UIGradient")
    if g then
        g.Color = ColorSequence.new(cTop, cBot)
    end
end

local function refreshUi()
    if state.autoParry then
        btnAutoParry.Text = "Auto Parry (ON)"
        setButtonGradient(btnAutoParry, Color3.fromRGB(40, 192, 108), Color3.fromRGB(22, 128, 68))
    else
        btnAutoParry.Text = "Auto Parry (OFF)"
        setButtonGradient(btnAutoParry, Color3.fromRGB(205, 55, 70), Color3.fromRGB(130, 26, 38))
    end

    if state.autoSpam then
        btnAutoSpam.Text = "Auto Spam (ON)"
        setButtonGradient(btnAutoSpam, Color3.fromRGB(40, 192, 108), Color3.fromRGB(22, 128, 68))
    else
        btnAutoSpam.Text = "Auto Spam (OFF)"
        setButtonGradient(btnAutoSpam, Color3.fromRGB(205, 55, 70), Color3.fromRGB(130, 26, 38))
    end

    if state.autoFury then
        btnAutoFury.Text = "Slashes of Fury 25x (ON)"
        setButtonGradient(btnAutoFury, Color3.fromRGB(40, 192, 108), Color3.fromRGB(22, 128, 68))
    else
        btnAutoFury.Text = "Slashes of Fury 25x (OFF)"
        setButtonGradient(btnAutoFury, Color3.fromRGB(205, 55, 70), Color3.fromRGB(130, 26, 38))
    end

    btnAimMode.Text = string.format("Aim / Curve: %s", getAimMode())
    setButtonGradient(btnAimMode, Color3.fromRGB(128, 72, 218), Color3.fromRGB(78, 40, 148))

    btnSpoofDevice.Text = string.format("Spoof Device: %s", getSpoofDevice())
    setButtonGradient(btnSpoofDevice, Color3.fromRGB(54, 152, 224), Color3.fromRGB(32, 92, 158))

    btnPreclick.Text = state.autoPreclick and "Auto Preclick (ON)" or "Auto Preclick (OFF)"
    setButtonGradient(btnPreclick, state.autoPreclick and Color3.fromRGB(40, 192, 108) or Color3.fromRGB(56, 68, 96), state.autoPreclick and Color3.fromRGB(22, 128, 68) or Color3.fromRGB(36, 44, 64))

    btnAutoAbility.Text = state.autoAbility and "Auto Ability (ON)" or "Auto Ability (OFF)"
    setButtonGradient(btnAutoAbility, state.autoAbility and Color3.fromRGB(40, 192, 108) or Color3.fromRGB(56, 68, 96), state.autoAbility and Color3.fromRGB(22, 128, 68) or Color3.fromRGB(36, 44, 64))

    btnAntiAfk.Text = state.antiAfk and "Anti-AFK (ON)" or "Anti-AFK (OFF)"
    setButtonGradient(btnAntiAfk, state.antiAfk and Color3.fromRGB(40, 192, 108) or Color3.fromRGB(56, 68, 96), state.antiAfk and Color3.fromRGB(22, 128, 68) or Color3.fromRGB(36, 44, 64))

    btnHitFreeze.Text = state.hitFreeze and "Hit Freeze (ON)" or "Hit Freeze (OFF)"
    setButtonGradient(btnHitFreeze, state.hitFreeze and Color3.fromRGB(40, 192, 108) or Color3.fromRGB(56, 68, 96), state.hitFreeze and Color3.fromRGB(22, 128, 68) or Color3.fromRGB(36, 44, 64))

    if state.boostFps then
        btnBoostFps.Text = "Boost FPS (ON)"
        setButtonGradient(btnBoostFps, Color3.fromRGB(40, 192, 108), Color3.fromRGB(22, 128, 68))
    else
        btnBoostFps.Text = "Boost FPS (OFF)"
        setButtonGradient(btnBoostFps, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    end

    btnOpenSpamUi.Text = state.spamUiCreated and "UI SPAM: ON" or "UI SPAM"
    setButtonGradient(btnOpenSpamUi, state.spamUiCreated and Color3.fromRGB(66, 135, 245) or Color3.fromRGB(56, 68, 96), state.spamUiCreated and Color3.fromRGB(38, 84, 178) or Color3.fromRGB(36, 44, 64))

    btnOpenTiUi.Text = state.tiUiCreated and "UI TI: ON" or "UI TI"
    setButtonGradient(btnOpenTiUi, state.tiUiCreated and Color3.fromRGB(66, 135, 245) or Color3.fromRGB(56, 68, 96), state.tiUiCreated and Color3.fromRGB(38, 84, 178) or Color3.fromRGB(36, 44, 64))

    styleToggleButton(spamBtn, "SPAM", state.manualSpamActive)
    styleToggleButton(tiBtn, "TI", state.triggerBotActive)
end

btnAutoParry.MouseButton1Click:Connect(function()
    state.autoParry = not state.autoParry
    resetParryTracking(false)
    refreshUi()
end)

btnAutoSpam.MouseButton1Click:Connect(function()
    state.autoSpam = not state.autoSpam
    refreshUi()
end)

btnAutoFury.MouseButton1Click:Connect(function()
    setAutoFuryEnabled(not state.autoFury)
    refreshUi()
end)

btnAimMode.MouseButton1Click:Connect(function()
    state.aimModeIndex += 1
    if state.aimModeIndex > #AIM_MODES then
        state.aimModeIndex = 1
    end
    refreshUi()
end)

btnSpoofDevice.MouseButton1Click:Connect(function()
    state.spoofDeviceIndex += 1
    if state.spoofDeviceIndex > #SPOOF_DEVICES then
        state.spoofDeviceIndex = 1
    end
    syncBir(resolveRefs(false))
    refreshUi()
end)

btnPreclick.MouseButton1Click:Connect(function()
    state.autoPreclick = not state.autoPreclick
    refreshUi()
end)

btnAutoAbility.MouseButton1Click:Connect(function()
    state.autoAbility = not state.autoAbility
    refreshUi()
end)

btnAntiAfk.MouseButton1Click:Connect(function()
    state.antiAfk = not state.antiAfk
    refreshUi()
end)

btnHitFreeze.MouseButton1Click:Connect(function()
    state.hitFreeze = not state.hitFreeze
    refreshUi()
end)

btnBoostFps.MouseButton1Click:Connect(function()
    applyBoostFps(not state.boostFps)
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

local clashSpamAcc = 0
local manualSpamAcc = 0
local wasTargeted = false
local wasFuryActiveOrRunning = false

local hbConn = RunService.Heartbeat:Connect(function(dt)
    if state.destroyed then
        return
    end
    if not state.autoParry and not state.autoSpam and not state.autoFury and not state.manualSpamActive and not state.triggerBotActive and not state.autoPreclick and not state.autoAbility and not state.furyBurstRunning and not state.furyHoldingForCatch then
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
        resetParryTracking(false)
        return
    end

    local myPos = myHrp.Position
    local ballInst, ballPart = getRealBall(myPos)

    local furyBusyNow = false
    if state.autoFury then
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
        resetParryTracking(true)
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
        state.lastDist = math.huge
        state.lastBallPos = ballPart.Position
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
    if not targeted then
        clashSpamAcc = 0
        wasTargeted = false
        state.parriedThisTurn = false
        state.triggeredThisTurn = false
        state.lastApproachSpeed = 0
        state.lastVelMag = speed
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

    -- จดจำความเร็วบอลล่าสุดก่อนที่บอลจะถูกสกิลหยุดจนความเร็วตก
    if speed >= 12 or approachSpeed >= 12 then
        state.lastFrozenSpeed = math.max(state.lastFrozenSpeed * 0.5, speed)
        state.lastFrozenApproach = math.max(state.lastFrozenApproach * 0.5, approachSpeed)
        state.frozenMemoryUntil = os.clock() + FROZEN_MEMORY_DURATION
    end

    local dropSpeed = math.max(0, -vel.Y)
    local isHighDrop = (ballPos.Y > myPos.Y + 7) and (vel.Y < -6) and (dist < 42)
    local realtimeSpeed = math.max(approachSpeed, isHighDrop and (dropSpeed * 0.85) or approachSpeed)
    local effectiveSpeed = (os.clock() <= state.frozenMemoryUntil)
        and math.max(realtimeSpeed, speed, math.min(state.lastFrozenSpeed, state.lastFrozenApproach))
        or math.max(realtimeSpeed, speed)

    local speedSurge = (state.lastApproachSpeed > 4 and approachSpeed > state.lastApproachSpeed * 1.45 + 14)
        or (state.lastVelMag > 4 and speed > state.lastVelMag * 1.5 + 16)

    if state.parriedThisTurn and speedSurge and dist < 24 then
        state.parriedThisTurn = false
    end

    tryFireAutoAbility(dist, approachSpeed, isHighDrop)

    if state.autoPreclick and not state.parriedThisTurn and approachSpeed >= 26 and dist <= 34 then
        if (os.clock() - state.lastPreclickClock) >= 0.14 then
            state.lastPreclickClock = os.clock()
            pcall(fireParryOnce, "PRECLICK", false)
        end
    end

    if state.triggerBotActive and not state.triggeredThisTurn and (approachSpeed > 8 or speed > 14) then
        if (os.clock() - state.lastTriggerClock) >= 0.032 then
            local fired = pcall(fireParryOnce, "TI", true)
            if fired then
                state.triggeredThisTurn = true
                state.parriedThisTurn = true
                state.lastTriggerClock = os.clock()
            end
        end
    end

    state.lastApproachSpeed = approachSpeed
    state.lastVelMag = speed
    state.lastDist = dist

    local pingMs = getLegacyPingMs()
    local pingSec = math.clamp(pingMs / 1000, 0.005, 0.22)
    local enemyDist = getNearestEnemyDistance(myPos)
    local legacyRadius = computeLegacyParryRadius(
        effectiveSpeed,
        pingMs,
        isHighDrop,
        dropSpeed,
        enemyDist
    )

    if shouldRunAutoSpam(dist, approachSpeed, speed, enemyDist, speedSurge) then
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

    local ballMovingOrFrozenWithMemory = (speed > 2.5) or isHighDrop or (os.clock() <= state.frozenMemoryUntil and effectiveSpeed > 10)
    if state.autoParry and not state.parriedThisTurn and legacyRadius > 0 and ballMovingOrFrozenWithMemory then
        local leadSpeed = (speed > 2.5) and realtimeSpeed or effectiveSpeed
        local pingLead = math.clamp(pingSec * 0.85, 0.005, 0.20)
        local predictedDist = math.max(0, dist - (leadSpeed * pingLead))
        local dropTrigger = isHighDrop and (dist <= math.max(legacyRadius, 14))

        if dist <= legacyRadius or predictedDist <= (legacyRadius * 0.92) or dropTrigger then
            local cooldownPassed = (os.clock() - state.lastParryClock) >= PARRY_COOLDOWN
            if cooldownPassed then
                local fired = pcall(fireParryOnce, "PARRY", true)
                if fired then
                    state.parriedThisTurn = true
                    state.frozenMemoryUntil = 0
                end
            end
        end
    end
end)

local function destroyAll()
    if state.destroyed then
        return
    end
    state.destroyed = true
    state.autoParry = false
    state.autoSpam = false
    state.autoFury = false
    state.manualSpamActive = false
    state.triggerBotActive = false
    state.autoPreclick = false
    state.autoAbility = false
    state.antiAfk = false
    state.hitFreeze = false
    state.furyBurstRunning = false
    resetFuryCycleState()
    if state.boostFps then
        applyBoostFps(false)
    end
    if state.defaultFov and Workspace.CurrentCamera then
        pcall(function()
            Workspace.CurrentCamera.FieldOfView = state.defaultFov
        end)
    end
    for i = 1, #state.connections do
        pcall(function()
            state.connections[i]:Disconnect()
        end)
    end
    table.clear(state.connections)
    if hbConn then
        hbConn:Disconnect()
        hbConn = nil
    end
    if mainGui then
        mainGui:Destroy()
    end
    if quickToggleGui then
        quickToggleGui:Destroy()
    end
    if spamGui then
        spamGui:Destroy()
    end
    if tiGui then
        tiGui:Destroy()
    end
    if rawget(env, "AutoParryHub") == api then
        rawset(env, "AutoParryHub", nil)
    end
end

api = {
    SetAutoParry = function(v)
        state.autoParry = (v == true)
        resetParryTracking(false)
        refreshUi()
    end,
    SetAutoSpam = function(v)
        state.autoSpam = (v == true)
        refreshUi()
    end,
    SetAutoFury = function(v)
        setAutoFuryEnabled(v)
        refreshUi()
    end,
    SetAimMode = function(modeName)
        for i, m in ipairs(AIM_MODES) do
            if string.lower(m) == string.lower(tostring(modeName)) then
                state.aimModeIndex = i
                refreshUi()
                break
            end
        end
    end,
    SetSpoofDevice = function(devName)
        for i, d in ipairs(SPOOF_DEVICES) do
            if string.lower(d) == string.lower(tostring(devName)) then
                state.spoofDeviceIndex = i
                syncBir(resolveRefs(false))
                refreshUi()
                break
            end
        end
    end,
    SetAutoPreclick = function(v)
        state.autoPreclick = (v == true)
        refreshUi()
    end,
    SetAutoAbility = function(v)
        state.autoAbility = (v == true)
        refreshUi()
    end,
    SetAntiAfk = function(v)
        state.antiAfk = (v == true)
        refreshUi()
    end,
    SetHitFreeze = function(v)
        state.hitFreeze = (v == true)
        refreshUi()
    end,
    SetFov = function(v)
        applyFov(v)
    end,
    SetBoostFps = function(v)
        applyBoostFps(v)
        refreshUi()
    end,
    SetVisible = function(v)
        setHubVisible(v)
    end,
    OpenSpamUi = function()
        createSpamUi()
        refreshUi()
    end,
    OpenTiUi = function()
        createTiUi()
        refreshUi()
    end,
    TriggerSlashedOfFury = function(count)
        runSlashedOfFuryBurst(count)
    end,
    Destroy = destroyAll,
}

rawset(env, "AutoParryHub", api)
resolveRefs(true)
refreshUi()
return api
