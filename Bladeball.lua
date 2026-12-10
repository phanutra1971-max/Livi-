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
local TeleportService = game:GetService("TeleportService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

-- Supports direct image URL (https://...), API/CDN image URL, numeric ID, or "rbxassetid://ID"
local BG_IMAGE = "https://i.ibb.co/kstfvFPQ/4097491b-a3e0-438d-a785-65b5dfee2645.jpg"
local BG_TRANSPARENCY = 0.55

local DEFAULT_TOKEN = "OK"
local DEFAULT_DURATION = 0.5
local SPAM_INTERVAL = 0.008
local PARRY_COOLDOWN = 0.035
local SPAM_WINDOW = 0.15
local SPAM_ENEMY_PROXIMITY = 25

local AIM_MODES = { "Camera", "Straight", "Up", "Back", "Left", "Right", "Random" }

local state = {
    autoParry = true,
    autoSpam = true,
    aimModeIndex = 1,
    boostFps = false,
    boostPing = false,
    spoofPc = false,
    spamUiCreated = false,
    tiUiCreated = false,
    manualSpamActive = false,
    triggerBotActive = false,
    hubVisible = true,
    destroyed = false,
    parryCount = 0,
    spamCount = 0,
    lastParryClock = 0,
    lastTriggerClock = 0,
    parryTimestamps = {},
    parriedThisTurn = false,
    triggeredThisTurn = false,
    lastApproachSpeed = 0,
    lastVelMag = 0,
    lastDist = math.huge,
    lastBallRef = nil,
    lastRadius = 8.5,
    lastStatus = "Ready",
    cachedRefs = nil,
    lastRefCheck = 0,
    savedLighting = nil,
}

local function recordParryEvent()
    local now = os.clock()
    table.insert(state.parryTimestamps, now)
    local kept = {}
    for _, t in ipairs(state.parryTimestamps) do
        if (now - t) <= SPAM_WINDOW then
            table.insert(kept, t)
        end
    end
    state.parryTimestamps = kept
end

local function hasTwoParriesInWindow()
    local now = os.clock()
    local count = 0
    for _, t in ipairs(state.parryTimestamps) do
        if (now - t) <= SPAM_WINDOW then
            count += 1
        end
    end
    return count >= 2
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

    for _, model in ipairs(alive:GetChildren()) do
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
    for _, child in ipairs(alive:GetChildren()) do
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
    local argName = "Mouse"
    local okIn, lastIn = pcall(function()
        return UserInputService:GetLastInputType()
    end)
    if not state.spoofPc and okIn then
        if lastIn == Enum.UserInputType.Touch then
            argName = "Touch"
        elseif lastIn == Enum.UserInputType.Keyboard then
            argName = "Keyboard"
        elseif typeSafe(lastIn) == "EnumItem" and string.find(lastIn.Name, "Gamepad", 1, true) then
            argName = "Gamepad"
        end
    end
    pcall(function()
        bir:Send(argName)
    end)
end

local function fireParryOnce(modeLabel, countAsParryEvent)
    local refs = resolveRefs(false) or resolveRefs(true)
    if not refs then
        state.lastStatus = "Waiting PRY..."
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
            state.lastStatus = "Incomplete refs"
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
        state.lastParryClock = os.clock()
        if modeLabel == "SPAM" or modeLabel == "MSPAM" then
            state.spamCount += 1
        else
            state.parryCount += 1
            if countAsParryEvent ~= false then
                recordParryEvent()
            end
        end
        state.lastStatus = string.format("%s[%s] | #%d", modeLabel, getAimMode(), nextSeq)
        syncBir(refs)
        return true
    end

    return false
end

local function extractBallPart(inst)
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
        for _, inst in ipairs(ballsFolder:GetChildren()) do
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

    local bestInst, bestPart = nil, nil
    local bestScore = math.huge

    for _, desc in ipairs(Workspace:GetDescendants()) do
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
    if speed < 4.5 then
        return false
    end

    local toMe = myPos - ballPos
    if toMe.Magnitude <= 0.01 then
        return false
    end

    local dot = vel.Unit:Dot(toMe.Unit)
    local horizOffset = Vector3.new(toMe.X, 0, toMe.Z).Magnitude
    if ballPos.Y > myPos.Y + 8 and horizOffset < 18 and vel.Y < -8 then
        return dot >= 0.30
    end
    return dot >= 0.50
end

local function getNearestEnemyDistance(myPos)
    local alive = Workspace:FindFirstChild("Alive")
    if not alive then
        return math.huge
    end
    local minDist = math.huge
    for _, model in ipairs(alive:GetChildren()) do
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

local function computeFastParryRadius(dist, approachSpeed, speed, accel, ping, isHighDrop, dropSpeed, speedSurge)
    local clampedPing = math.clamp(ping, 0.005, 0.24)
    local effectiveSpeed = math.max(approachSpeed, isHighDrop and (dropSpeed * 0.85) or approachSpeed)

    local baseRadius = 7.2
    local speedScaling = math.max(0, effectiveSpeed - 15) * 0.20
    local accelScaling = math.max(0, accel) * 0.028
    local pingScaling = effectiveSpeed * clampedPing * 0.92

    local highSpeedLead = 0
    if effectiveSpeed > 32 then
        highSpeedLead = (effectiveSpeed - 32) * 0.08
    end

    local ttiLead = 0
    if effectiveSpeed > 22 then
        local tti = dist / effectiveSpeed
        if tti <= 0.22 then
            ttiLead = effectiveSpeed * 0.055
        end
    end

    local dropScaling = isHighDrop and 4.2 or 0
    local surgeBonus = (speedSurge and dist < 46) and (5.5 + math.max(0, speed - 40) * 0.08) or 0

    local radius = baseRadius + speedScaling + accelScaling + pingScaling + highSpeedLead + ttiLead + dropScaling + surgeBonus
    return math.clamp(radius, 7.2, 95)
end

local function applyBoostFps(enabled)
    state.boostFps = (enabled == true)
    if state.boostFps then
        if not state.savedLighting then
            state.savedLighting = {
                GlobalShadows = Lighting.GlobalShadows,
                Brightness = Lighting.Brightness,
                EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale,
                EnvironmentDiffuseScale = Lighting.EnvironmentDiffuseScale,
            }
        end
        pcall(function()
            Lighting.GlobalShadows = false
            Lighting.EnvironmentSpecularScale = 0
            Lighting.EnvironmentDiffuseScale = 0
        end)
        pcall(function()
            if UserSettings then
                local gs = UserSettings():GetService("UserGameSettings")
                if gs then
                    gs.SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel1
                end
            end
        end)
        for _, desc in ipairs(Workspace:GetDescendants()) do
            if desc:IsA("ParticleEmitter") or desc:IsA("Trail") or desc:IsA("Beam") then
                pcall(function()
                    desc.Enabled = false
                end)
            elseif desc:IsA("Explosion") then
                pcall(function()
                    desc.BlastPressure = 0
                end)
            end
        end
    else
        if state.savedLighting then
            pcall(function()
                Lighting.GlobalShadows = state.savedLighting.GlobalShadows
                Lighting.Brightness = state.savedLighting.Brightness
                Lighting.EnvironmentSpecularScale = state.savedLighting.EnvironmentSpecularScale
                Lighting.EnvironmentDiffuseScale = state.savedLighting.EnvironmentDiffuseScale
            end)
        end
        for _, desc in ipairs(Workspace:GetDescendants()) do
            if desc:IsA("ParticleEmitter") or desc:IsA("Trail") or desc:IsA("Beam") then
                pcall(function()
                    desc.Enabled = true
                end)
            end
        end
    end
end

local function applyBoostPing(enabled)
    state.boostPing = (enabled == true)
    if state.boostPing then
        pcall(function()
            if settings then
                local net = settings():GetService("NetworkSettings")
                if net then
                    net.IncomingReplicationLag = 0
                end
            end
        end)
        pcall(function()
            local char = localPlayer.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if hum then
                hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
                hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
            end
        end)
    end
end

local function applySpoofPc(enabled)
    state.spoofPc = (enabled == true)
    if state.spoofPc then
        pcall(function()
            UserInputService.MouseEnabled = true
            UserInputService.KeyboardEnabled = true
            UserInputService.TouchEnabled = false
            UserInputService.GamepadEnabled = false
        end)
        local refs = resolveRefs(false)
        if refs then
            pcall(function()
                local birMod = refs.birMod
                if birMod then
                    local okReq, bir = safeRequire(birMod)
                    if okReq and type(bir) == "table" and type(rawget(bir, "Send")) == "function" then
                        bir:Send("Mouse")
                    end
                end
            end)
        end
    end
end

local function rejoinCurrentServer()
    state.lastStatus = "Rejoining..."
    local placeId = game.PlaceId
    local jobId = game.JobId
    local ok = pcall(function()
        if jobId and jobId ~= "" then
            TeleportService:TeleportToPlaceInstance(placeId, jobId, localPlayer)
        else
            TeleportService:Teleport(placeId, localPlayer)
        end
    end)
    if not ok then
        pcall(function()
            TeleportService:Teleport(placeId, localPlayer)
        end)
    end
end

-- Resolve direct image URLs / CDN / API image endpoints into Roblox-usable asset IDs or custom assets
local function resolveImageSource(img)
    if type(img) ~= "string" then
        return ""
    end
    local trimmed = string.match(img, "^%s*(.-)%s*$") or ""
    if trimmed == "" then
        return ""
    end
    if tonumber(trimmed) then
        return "rbxassetid://" .. trimmed
    end
    if string.match(trimmed, "^https?://") then
        local reqFn = request or (syn and syn.request) or (http and http.request)
        if getcustomasset and writefile and (http_get or reqFn) then
            local okFetch, body = pcall(function()
                if reqFn then
                    local resp = reqFn({
                        Url = trimmed,
                        Method = "GET",
                        Headers = {
                            ["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
                            ["Accept"] = "image/*,*/*;q=0.8",
                        },
                    })
                    return resp and (resp.Body or resp.body)
                end
                if http_get then
                    return http_get(trimmed)
                end
                return nil
            end)
            if okFetch and type(body) == "string" and #body > 32 then
                local fileName = "parry_bg_web.png"
                local okWrite = pcall(writefile, fileName, body)
                if okWrite then
                    local okAsset, assetUri = pcall(getcustomasset, fileName)
                    if okAsset and type(assetUri) == "string" and assetUri ~= "" then
                        return assetUri
                    end
                end
            end
        end
        return trimmed
    end
    return trimmed
end

local function applyGradient(target, c1, c2, angle)
    local grad = Instance.new("UIGradient")
    grad.Color = ColorSequence.new(c1, c2)
    grad.Rotation = angle or 90
    grad.Parent = target
    return grad
end

local function applyBackgroundImage(container, cornerRadius)
    local resolvedImg = resolveImageSource(BG_IMAGE)
    if resolvedImg == "" then
        return
    end
    local bg = Instance.new("ImageLabel")
    bg.Name = "CustomBgImage"
    bg.Size = UDim2.fromScale(1, 1)
    bg.Position = UDim2.fromScale(0, 0)
    bg.BackgroundTransparency = 1
    bg.Image = resolvedImg
    bg.ImageTransparency = math.clamp(BG_TRANSPARENCY or 0.55, 0, 1)
    bg.ScaleType = Enum.ScaleType.Crop
    bg.ZIndex = 1
    bg.Parent = container
    if cornerRadius then
        Instance.new("UICorner", bg).CornerRadius = cornerRadius
    end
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
        for _, b in ipairs(ignoreButtons) do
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

for _, name in ipairs({ "AutoParryHubGui", "SpamSeparateGui", "TiSeparateGui", "RealMatchParryGui", "HubToggleQuickGui" }) do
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
quickToggleBtn.BackgroundColor3 = Color3.fromRGB(36, 48, 76)
quickToggleBtn.BorderSizePixel = 0
quickToggleBtn.Text = "UI: ON/OFF"
quickToggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
quickToggleBtn.Font = Enum.Font.GothamBold
quickToggleBtn.TextSize = 12
quickToggleBtn.ZIndex = 10
quickToggleBtn.Parent = quickToggleGui
Instance.new("UICorner", quickToggleBtn).CornerRadius = UDim.new(0, 8)

local qtStroke = Instance.new("UIStroke", quickToggleBtn)
qtStroke.Color = Color3.fromRGB(110, 175, 255)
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

    local r = UDim.new(0, 12)
    Instance.new("UICorner", btn).CornerRadius = r
    applyGradient(btn, Color3.fromRGB(210, 58, 72), Color3.fromRGB(132, 26, 38), 90)
    applyBackgroundImage(btn, r)

    local st = Instance.new("UIStroke", btn)
    st.Color = Color3.fromRGB(130, 210, 255)
    st.Transparency = 0.45
    st.Thickness = 1.5

    attachButtonDragAndClick(btn, function()
        state.manualSpamActive = not state.manualSpamActive
        state.lastStatus = state.manualSpamActive and "SPAM (ON)" or "SPAM (OFF)"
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

    local r = UDim.new(0, 12)
    Instance.new("UICorner", btn).CornerRadius = r
    applyGradient(btn, Color3.fromRGB(210, 58, 72), Color3.fromRGB(132, 26, 38), 90)
    applyBackgroundImage(btn, r)

    local st = Instance.new("UIStroke", btn)
    st.Color = Color3.fromRGB(130, 210, 255)
    st.Transparency = 0.45
    st.Thickness = 1.5

    attachButtonDragAndClick(btn, function()
        state.triggerBotActive = not state.triggerBotActive
        state.triggeredThisTurn = false
        state.lastStatus = state.triggerBotActive and "TI (ON)" or "TI (OFF)"
        styleToggleButton(btn, "TI", state.triggerBotActive)
    end)

    tiGui = sg
    tiBtn = btn
    styleToggleButton(tiBtn, "TI", state.triggerBotActive)
end

local mainGui = Instance.new("ScreenGui")
mainGui.Name = "AutoParryHubGui"
mainGui.ResetOnSpawn = false
mainGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
mainGui.Parent = playerGui

mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.fromOffset(276, 408)
mainFrame.Position = UDim2.new(0.5, -138, 0.08, 0)
mainFrame.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Parent = mainGui

local mainCorner = UDim.new(0, 14)
Instance.new("UICorner", mainFrame).CornerRadius = mainCorner
applyGradient(mainFrame, Color3.fromRGB(24, 30, 46), Color3.fromRGB(14, 17, 26), 135)
applyBackgroundImage(mainFrame, mainCorner)

local mainStroke = Instance.new("UIStroke", mainFrame)
mainStroke.Color = Color3.fromRGB(88, 145, 255)
mainStroke.Transparency = 0.35
mainStroke.Thickness = 1.5

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.Size = UDim2.new(1, 0, 0, 34)
topBar.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
topBar.BackgroundTransparency = 0.92
topBar.BorderSizePixel = 0
topBar.Active = true
topBar.ZIndex = 3
topBar.Parent = mainFrame
Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 14)

local mainTitle = Instance.new("TextLabel")
mainTitle.Size = UDim2.new(1, -66, 1, 0)
mainTitle.Position = UDim2.fromOffset(12, 0)
mainTitle.BackgroundTransparency = 1
mainTitle.Text = "PARRY CONTROL HUB"
mainTitle.TextColor3 = Color3.fromRGB(240, 246, 255)
mainTitle.Font = Enum.Font.GothamBlack
mainTitle.TextSize = 13
mainTitle.TextXAlignment = Enum.TextXAlignment.Left
mainTitle.ZIndex = 4
mainTitle.Parent = topBar

local hideBtn = Instance.new("TextButton")
hideBtn.Name = "HideHubBtn"
hideBtn.Size = UDim2.fromOffset(44, 24)
hideBtn.Position = UDim2.new(1, -52, 0.5, -12)
hideBtn.BackgroundColor3 = Color3.fromRGB(190, 52, 68)
hideBtn.BorderSizePixel = 0
hideBtn.Text = "Hide"
hideBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
hideBtn.Font = Enum.Font.GothamBold
hideBtn.TextSize = 11
hideBtn.ZIndex = 5
hideBtn.Parent = topBar
Instance.new("UICorner", hideBtn).CornerRadius = UDim.new(0, 6)

hideBtn.MouseButton1Click:Connect(function()
    setHubVisible(false)
end)

makeFrameDraggable(topBar, mainFrame, { hideBtn })

local function makeMainButton(yPos)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -24, 0, 30)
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
    bStroke.Transparency = 0.8
    bStroke.Thickness = 1
    return btn
end

local btnAutoParry = makeMainButton(40)
local btnAutoSpam = makeMainButton(74)
local btnAimMode = makeMainButton(108)
local btnBoostFps = makeMainButton(142)
local btnBoostPing = makeMainButton(176)
local btnSpoofPc = makeMainButton(210)
local btnRejoin = makeMainButton(244)
local btnOpenSpamUi = makeMainButton(278)
local btnOpenTiUi = makeMainButton(312)
local btnTogglePanel = makeMainButton(346)

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -24, 0, 24)
statusLabel.Position = UDim2.fromOffset(12, 380)
statusLabel.BackgroundTransparency = 1
statusLabel.TextColor3 = Color3.fromRGB(185, 200, 225)
statusLabel.Font = Enum.Font.GothamMedium
statusLabel.TextSize = 11
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
statusLabel.ZIndex = 4
statusLabel.Parent = mainFrame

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

    btnAimMode.Text = string.format("Aim / Curve: %s", getAimMode())
    setButtonGradient(btnAimMode, Color3.fromRGB(128, 72, 218), Color3.fromRGB(78, 40, 148))

    if state.boostFps then
        btnBoostFps.Text = "Boost FPS (ON)"
        setButtonGradient(btnBoostFps, Color3.fromRGB(40, 192, 108), Color3.fromRGB(22, 128, 68))
    else
        btnBoostFps.Text = "Boost FPS (OFF)"
        setButtonGradient(btnBoostFps, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    end

    if state.boostPing then
        btnBoostPing.Text = "Boost Ping (ON)"
        setButtonGradient(btnBoostPing, Color3.fromRGB(40, 192, 108), Color3.fromRGB(22, 128, 68))
    else
        btnBoostPing.Text = "Boost Ping (OFF)"
        setButtonGradient(btnBoostPing, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    end

    if state.spoofPc then
        btnSpoofPc.Text = "Spoof PC (ON)"
        setButtonGradient(btnSpoofPc, Color3.fromRGB(40, 192, 108), Color3.fromRGB(22, 128, 68))
    else
        btnSpoofPc.Text = "Spoof PC (OFF)"
        setButtonGradient(btnSpoofPc, Color3.fromRGB(56, 68, 96), Color3.fromRGB(36, 44, 64))
    end

    btnRejoin.Text = "Rejoin Room (Apply Spoof)"
    setButtonGradient(btnRejoin, Color3.fromRGB(218, 125, 36), Color3.fromRGB(154, 78, 18))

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

    btnTogglePanel.Text = "Hide Hub UI (Reopen Top-Left)"
    setButtonGradient(btnTogglePanel, Color3.fromRGB(72, 86, 122), Color3.fromRGB(44, 54, 80))

    styleToggleButton(spamBtn, "SPAM", state.manualSpamActive)
    styleToggleButton(tiBtn, "TI", state.triggerBotActive)
    statusLabel.Text = string.format("P:%d | S:%d | %s", state.parryCount, state.spamCount, state.lastStatus)
end

btnAutoParry.MouseButton1Click:Connect(function()
    state.autoParry = not state.autoParry
    state.lastStatus = state.autoParry and "AutoParry (ON)" or "AutoParry (OFF)"
    refreshUi()
end)

btnAutoSpam.MouseButton1Click:Connect(function()
    state.autoSpam = not state.autoSpam
    state.lastStatus = state.autoSpam and "AutoSpam (ON)" or "AutoSpam (OFF)"
    refreshUi()
end)

btnAimMode.MouseButton1Click:Connect(function()
    state.aimModeIndex += 1
    if state.aimModeIndex > #AIM_MODES then
        state.aimModeIndex = 1
    end
    state.lastStatus = "Aim: " .. getAimMode()
    refreshUi()
end)

btnBoostFps.MouseButton1Click:Connect(function()
    applyBoostFps(not state.boostFps)
    state.lastStatus = state.boostFps and "Boost FPS (ON)" or "Boost FPS (OFF)"
    refreshUi()
end)

btnBoostPing.MouseButton1Click:Connect(function()
    applyBoostPing(not state.boostPing)
    state.lastStatus = state.boostPing and "Boost Ping (ON)" or "Boost Ping (OFF)"
    refreshUi()
end)

btnSpoofPc.MouseButton1Click:Connect(function()
    applySpoofPc(not state.spoofPc)
    state.lastStatus = state.spoofPc and "Spoof PC (ON)" or "Spoof PC (OFF)"
    refreshUi()
end)

btnRejoin.MouseButton1Click:Connect(function()
    rejoinCurrentServer()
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

btnTogglePanel.MouseButton1Click:Connect(function()
    setHubVisible(false)
end)

local clashSpamAcc = 0
local manualSpamAcc = 0
local wasTargeted = false

local hbConn = RunService.Heartbeat:Connect(function(dt)
    if state.destroyed then
        return
    end
    if not state.autoParry and not state.autoSpam and not state.manualSpamActive and not state.triggerBotActive then
        clashSpamAcc = 0
        manualSpamAcc = 0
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
            refreshUi()
        end
    else
        manualSpamAcc = 0
    end

    local myHrp = getMyHRP()
    if not myHrp then
        clashSpamAcc = 0
        wasTargeted = false
        state.parriedThisTurn = false
        state.triggeredThisTurn = false
        state.lastApproachSpeed = 0
        state.lastVelMag = 0
        state.lastDist = math.huge
        return
    end

    local myPos = myHrp.Position
    local ballInst, ballPart = getRealBall(myPos)
    if not ballPart then
        clashSpamAcc = 0
        wasTargeted = false
        state.parriedThisTurn = false
        state.triggeredThisTurn = false
        state.lastApproachSpeed = 0
        state.lastVelMag = 0
        state.lastDist = math.huge
        state.lastBallRef = nil
        return
    end

    if state.lastBallRef ~= ballPart then
        state.lastBallRef = ballPart
        state.parriedThisTurn = false
        state.triggeredThisTurn = false
        state.lastApproachSpeed = 0
        state.lastVelMag = 0
        state.lastDist = math.huge
    end

    local ballPos = ballPart.Position
    local vel = ballPart.AssemblyLinearVelocity
    local speed = vel.Magnitude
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
    if dist > 0.001 and speed > 0.1 then
        approachSpeed = math.max(0, vel:Dot(toMe.Unit))
    end

    local dropSpeed = math.max(0, -vel.Y)
    local isHighDrop = (ballPos.Y > myPos.Y + 8) and (vel.Y < -8) and (dist < 48)
    local effectiveApproach = math.max(approachSpeed, isHighDrop and (dropSpeed * 0.85) or approachSpeed)

    local speedSurge = (effectiveApproach > state.lastApproachSpeed * 1.32 + 12)
        or (speed > state.lastVelMag * 1.38 + 14)

    if state.parriedThisTurn and speedSurge and dist < 40 then
        state.parriedThisTurn = false
    end

    if state.triggerBotActive and not state.triggeredThisTurn and (effectiveApproach > 7.0 or speed > 16) then
        if (os.clock() - state.lastTriggerClock) >= 0.035 then
            local fired = pcall(fireParryOnce, "TI", true)
            if fired then
                state.triggeredThisTurn = true
                state.parriedThisTurn = true
                state.lastTriggerClock = os.clock()
            end
            refreshUi()
        end
    end

    local accel = 0
    if dt > 0 and state.lastApproachSpeed > 0 then
        accel = (effectiveApproach - state.lastApproachSpeed) / dt
    end
    state.lastApproachSpeed = effectiveApproach
    state.lastVelMag = speed
    state.lastDist = dist

    local enemyDist = getNearestEnemyDistance(myPos)
    local ping = 0.05
    pcall(function()
        ping = localPlayer:GetNetworkPing()
    end)

    local dynamicRadius = computeFastParryRadius(
        dist,
        effectiveApproach,
        speed,
        accel,
        ping,
        isHighDrop,
        dropSpeed,
        speedSurge
    )
    state.lastRadius = dynamicRadius

    local enemyNearby = (enemyDist <= SPAM_ENEMY_PROXIMITY)
    local spamBallRange = math.clamp(22 + (speed * 0.09), 22, 40)
    local inSpamClash = state.autoSpam
        and enemyNearby
        and hasTwoParriesInWindow()
        and (dist <= spamBallRange)

    if inSpamClash then
        clashSpamAcc += dt
        if clashSpamAcc >= SPAM_INTERVAL then
            clashSpamAcc -= SPAM_INTERVAL
            if clashSpamAcc >= SPAM_INTERVAL then
                clashSpamAcc = 0
            end
            pcall(fireParryOnce, "SPAM", false)
            refreshUi()
        end
        return
    else
        clashSpamAcc = 0
    end

    if state.autoParry and not state.parriedThisTurn and (effectiveApproach > 3.0 or isHighDrop) then
        local predictedDist = math.max(0, dist - (effectiveApproach * math.clamp(ping * 0.85, 0.005, 0.22)))
        local dropTrigger = isHighDrop and (dist <= math.max(dynamicRadius, 18))

        if dist <= dynamicRadius or predictedDist <= (dynamicRadius * 0.92) or dropTrigger then
            local cooldownPassed = (os.clock() - state.lastParryClock) >= PARRY_COOLDOWN
            if cooldownPassed then
                local tagLabel = speedSurge and string.format("SURGE(R:%.0f)", dynamicRadius)
                    or (isHighDrop and "DROP_PARRY" or string.format("PARRY(R:%.0f)", dynamicRadius))
                local fired = pcall(fireParryOnce, tagLabel, true)
                if fired then
                    state.parriedThisTurn = true
                end
                refreshUi()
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
    state.manualSpamActive = false
    state.triggerBotActive = false
    if state.boostFps then
        applyBoostFps(false)
    end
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
        refreshUi()
    end,
    SetAutoSpam = function(v)
        state.autoSpam = (v == true)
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
    SetBoostFps = function(v)
        applyBoostFps(v)
        refreshUi()
    end,
    SetBoostPing = function(v)
        applyBoostPing(v)
        refreshUi()
    end,
    SetSpoofPc = function(v)
        applySpoofPc(v)
        refreshUi()
    end,
    Rejoin = rejoinCurrentServer,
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
    Destroy = destroyAll,
}

rawset(env, "AutoParryHub", api)
resolveRefs(true)
refreshUi()
return api
