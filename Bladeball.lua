if not game:IsLoaded() then
    game.Loaded:Wait()
end

local env = (getgenv and getgenv()) or _G

do
    local prev = rawget(env, "RealMatchParry")
    if type(prev) == "table" and type(prev.Destroy) == "function" then
        pcall(prev.Destroy)
    end
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local DEFAULT_TOKEN = "OK"
local DEFAULT_DURATION = 0.5
local PARRY_COOLDOWN = 0.045
local CLASH_SPAM_INTERVAL = 0.012
local CLASH_WINDOW = 0.15
local CLASH_ENEMY_DIST = 22

local state = {
    enabled = true,
    destroyed = false,
    parryCount = 0,
    lastParryClock = 0,
    parryHistory = {},
    parriedThisSwing = false,
    lastTargetName = nil,
    lastBallPart = nil,
    lastApproachSpeed = 0,
    lastSpeed = 0,
    lastStatus = "Match Ready",
    cachedRefs = nil,
    lastRefCheck = 0,
}

local function recordParry()
    local now = os.clock()
    table.insert(state.parryHistory, now)
    local kept = {}
    for _, t in ipairs(state.parryHistory) do
        if (now - t) <= CLASH_WINDOW then
            table.insert(kept, t)
        end
    end
    state.parryHistory = kept
end

local function hasRapidParries()
    local now = os.clock()
    local count = 0
    for _, t in ipairs(state.parryHistory) do
        if (now - t) <= CLASH_WINDOW then
            count += 1
        end
    end
    return count >= 2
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
    if okIn then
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

local function fireParry(tag)
    local refs = resolveRefs(false) or resolveRefs(true)
    if not refs then
        state.lastStatus = "Waiting Remote"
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
            state.lastStatus = "Sync Failed"
            return false
        end
        _, seqIdx = readBox(refs.boxSeq)
        k1Buf, k1Idx = readBox(refs.boxK1)
        k2Buf, k2Idx = readBox(refs.boxK2)
        remoteRaw = readBox(refs.remoteBox)
    end

    local camera = Workspace.CurrentCamera
    local camCF = camera and camera.CFrame or CFrame.identity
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
            lookRayCF = CFrame.lookAt(ray.Origin, ray.Origin + ray.Direction)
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
        state.parryCount += 1
        state.lastStatus = string.format("%s #%d", tag, nextSeq)
        syncBir(refs)
        return true
    end

    return false
end

local function getActiveMatchCharacter()
    local alive = Workspace:FindFirstChild("Alive")
    local char = localPlayer.Character
    if not char then
        return nil, nil
    end
    if alive and not alive:FindFirstChild(localPlayer.Name) then
        return nil, nil
    end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hrp and hrp:IsA("BasePart") and hum and hum.Health > 0 then
        return char, hrp
    end
    return nil, nil
end

local function extractPart(inst)
    if inst:IsA("BasePart") then
        return inst
    elseif inst:IsA("Model") then
        return inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
    end
    return nil
end

local function getMatchBall(myPos)
    local ballsFolder = Workspace:FindFirstChild("Balls")
    if not ballsFolder then
        return nil, nil
    end

    local bestInst, bestPart = nil, nil
    local bestScore = math.huge

    for _, inst in ipairs(ballsFolder:GetChildren()) do
        local part = extractPart(inst)
        if part and not part.Anchored then
            local realAttr = inst:GetAttribute("realBall")
            if realAttr == nil then
                realAttr = part:GetAttribute("realBall")
            end
            local dist = (part.Position - myPos).Magnitude
            -- Prioritize realBall and closer ball in match
            local score = dist - (realAttr == true and 1000 or 0)
            if score < bestScore then
                bestScore = score
                bestInst = inst
                bestPart = part
            end
        end
    end

    return bestInst, bestPart
end

local function getBallTarget(ballInst, ballPart)
    for _, obj in ipairs({ ballInst, ballPart }) do
        if obj then
            for _, attrName in ipairs({ "target", "Target", "ballTarget" }) do
                local val = obj:GetAttribute(attrName)
                if val ~= nil and tostring(val) ~= "" then
                    return tostring(val)
                end
            end
            for _, childName in ipairs({ "Target", "target", "BallTarget" }) do
                local child = obj:FindFirstChild(childName)
                if child then
                    if child:IsA("StringValue") and child.Value ~= "" then
                        return child.Value
                    elseif child:IsA("ObjectValue") and child.Value then
                        return child.Value.Name
                    end
                end
            end
        end
    end
    return nil
end

local function getClosestAliveEnemyDist(myPos)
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

-- Predictive Time-To-Impact + Ping + Drop compensation
local function shouldParryNow(dist, approachSpeed, accel, ping, isHighDrop, dropSpeed)
    local clampedPing = math.clamp(ping, 0.005, 0.25)
    local effSpeed = math.max(approachSpeed, isHighDrop and (dropSpeed * 0.92) or approachSpeed)
    if effSpeed <= 1.5 and not isHighDrop then
        return false, 0
    end

    -- Estimated time (seconds) until ball reaches player
    local safeSpeed = math.max(effSpeed, 4)
    local tti = dist / safeSpeed

    -- Lead time accounts for network ping + frame/server processing margin
    local leadTime = clampedPing + 0.045 + math.clamp(math.max(0, accel) * 0.0004, 0, 0.03)
    if isHighDrop then
        leadTime += 0.025
    end

    -- Also keep a minimum safe distance cap so early triggers don't waste parry
    local maxTriggerDist = math.clamp(12 + (effSpeed * 0.28) + (clampedPing * effSpeed * 1.1) + (isHighDrop and 6 or 0), 12, 95)

    local triggered = (tti <= leadTime and dist <= maxTriggerDist)
        or (isHighDrop and dist <= math.min(maxTriggerDist, 26) and tti <= (leadTime + 0.03))

    return triggered, maxTriggerDist
end

-- Minimal Clean Match Parry UI
for _, name in ipairs({ "RealMatchParryGui", "AutoParryHubGui", "SpamSeparateGui", "TiSeparateGui" }) do
    local old = playerGui:FindFirstChild(name)
    if old then
        old:Destroy()
    end
end

local gui = Instance.new("ScreenGui")
gui.Name = "RealMatchParryGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = playerGui

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(186, 74)
frame.Position = UDim2.new(0.02, 0, 0.14, 0)
frame.BackgroundColor3 = Color3.fromRGB(16, 20, 30)
frame.BorderSizePixel = 0
frame.Parent = gui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 12)

local stroke = Instance.new("UIStroke", frame)
stroke.Color = Color3.fromRGB(85, 150, 255)
stroke.Thickness = 1.4
stroke.Transparency = 0.35

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(1, -16, 0, 36)
toggleBtn.Position = UDim2.fromOffset(8, 8)
toggleBtn.BorderSizePixel = 0
toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.TextSize = 13
toggleBtn.Parent = frame
Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 8)

local infoLabel = Instance.new("TextLabel")
infoLabel.Size = UDim2.new(1, -16, 0, 20)
infoLabel.Position = UDim2.fromOffset(8, 48)
infoLabel.BackgroundTransparency = 1
infoLabel.TextColor3 = Color3.fromRGB(185, 200, 225)
infoLabel.Font = Enum.Font.GothamMedium
infoLabel.TextSize = 11
infoLabel.TextXAlignment = Enum.TextXAlignment.Left
infoLabel.TextTruncate = Enum.TextTruncate.AtEnd
infoLabel.Parent = frame

-- Drag support
do
    local dragging = false
    local dragInput = nil
    local dragStart = nil
    local startPos = nil

    frame.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = frame.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)

    frame.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput then
            local delta = input.Position - dragStart
            frame.Position = UDim2.new(
                startPos.X.Scale,
                startPos.X.Offset + delta.X,
                startPos.Y.Scale,
                startPos.Y.Offset + delta.Y
            )
        end
    end)
end

local function refreshUi()
    if state.enabled then
        toggleBtn.Text = "MATCH PARRY: ON"
        toggleBtn.BackgroundColor3 = Color3.fromRGB(34, 178, 98)
    else
        toggleBtn.Text = "MATCH PARRY: OFF"
        toggleBtn.BackgroundColor3 = Color3.fromRGB(190, 48, 64)
    end
    infoLabel.Text = string.format("Parries:%d | %s", state.parryCount, state.lastStatus)
end

toggleBtn.MouseButton1Click:Connect(function()
    state.enabled = not state.enabled
    state.lastStatus = state.enabled and "MATCH PARRY: ON" or "MATCH PARRY: OFF"
    refreshUi()
end)

local clashAcc = 0

local hbConn = RunService.Heartbeat:Connect(function(dt)
    if state.destroyed or not state.enabled then
        clashAcc = 0
        return
    end

    local _, hrp = getActiveMatchCharacter()
    if not hrp then
        clashAcc = 0
        state.parriedThisSwing = false
        state.lastTargetName = nil
        state.lastBallPart = nil
        state.lastApproachSpeed = 0
        state.lastSpeed = 0
        return
    end

    local myPos = hrp.Position
    local ballInst, ballPart = getMatchBall(myPos)
    if not ballPart then
        clashAcc = 0
        state.parriedThisSwing = false
        state.lastTargetName = nil
        state.lastBallPart = nil
        state.lastApproachSpeed = 0
        state.lastSpeed = 0
        return
    end

    local targetName = getBallTarget(ballInst, ballPart)
    if targetName ~= nil and targetName ~= localPlayer.Name then
        clashAcc = 0
        state.parriedThisSwing = false
        state.lastTargetName = targetName
        state.lastBallPart = ballPart
        state.lastApproachSpeed = 0
        state.lastSpeed = ballPart.AssemblyLinearVelocity.Magnitude
        return
    end

    -- Reset per-swing lock when ball changes, target switches to us, or ball speeds up sharply toward us
    local ballPos = ballPart.Position
    local vel = ballPart.AssemblyLinearVelocity
    local speed = vel.Magnitude
    local toMe = myPos - ballPos
    local dist = toMe.Magnitude

    if state.lastBallPart ~= ballPart or state.lastTargetName ~= targetName then
        state.parriedThisSwing = false
        state.lastBallPart = ballPart
        state.lastTargetName = targetName
        state.lastApproachSpeed = 0
        state.lastSpeed = speed
    end

    -- Fallback vector check when target attribute isn't explicitly set
    if targetName == nil and speed > 3 and dist > 0.01 then
        local dot = vel.Unit:Dot(toMe.Unit)
        if dot < 0.25 then
            return
        end
    end

    local approachSpeed = 0
    if dist > 0.001 and speed > 0.1 then
        approachSpeed = math.max(0, vel:Dot(toMe.Unit))
    end

    local dropSpeed = math.max(0, -vel.Y)
    local isHighDrop = (ballPos.Y > myPos.Y + 6) and (vel.Y < -4) and (dist < 60)
    local effApproach = math.max(approachSpeed, isHighDrop and (dropSpeed * 0.92) or approachSpeed)

    if state.parriedThisSwing and dist < 38 and (effApproach > state.lastApproachSpeed * 1.3 + 10 or speed > state.lastSpeed * 1.35 + 12) then
        state.parriedThisSwing = false
    end

    local accel = 0
    if dt > 0 and state.lastApproachSpeed > 0 then
        accel = (effApproach - state.lastApproachSpeed) / dt
    end
    state.lastApproachSpeed = effApproach
    state.lastSpeed = speed

    local ping = 0.05
    pcall(function()
        ping = localPlayer:GetNetworkPing()
    end)

    local enemyDist = getClosestAliveEnemyDist(myPos)
    local inCloseClash = (enemyDist <= CLASH_ENEMY_DIST) and hasRapidParries() and (dist <= 28)

    if inCloseClash then
        clashAcc += dt
        if clashAcc >= CLASH_SPAM_INTERVAL then
            clashAcc -= CLASH_SPAM_INTERVAL
            if clashAcc >= CLASH_SPAM_INTERVAL then
                clashAcc = 0
            end
            if (os.clock() - state.lastParryClock) >= PARRY_COOLDOWN then
                if pcall(fireParry, "CLASH") then
                    state.parriedThisSwing = true
                    refreshUi()
                end
            end
        end
        return
    else
        clashAcc = 0
    end

    if not state.parriedThisSwing then
        local go, _ = shouldParryNow(dist, effApproach, accel, ping, isHighDrop, dropSpeed)
        if go and (os.clock() - state.lastParryClock) >= PARRY_COOLDOWN then
            if pcall(fireParry, isHighDrop and "DROP" or "PARRY") then
                state.parriedThisSwing = true
                refreshUi()
            end
        end
    end
end)

local function destroy()
    if state.destroyed then
        return
    end
    state.destroyed = true
    state.enabled = false
    if hbConn then
        hbConn:Disconnect()
        hbConn = nil
    end
    if gui then
        gui:Destroy()
    end
    if rawget(env, "RealMatchParry") == api then
        rawset(env, "RealMatchParry", nil)
    end
end

api = {
    SetEnabled = function(v)
        state.enabled = (v == true)
        refreshUi()
    end,
    Destroy = destroy,
}

rawset(env, "RealMatchParry", api)
resolveRefs(true)
refreshUi()
return api
