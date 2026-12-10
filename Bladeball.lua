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

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui")

local DEFAULT_TOKEN = "OK"
local DEFAULT_DURATION = 0.5
local SPAM_INTERVAL = 0.01

local state = {
    autoParry = true,
    autoSpam = true,
    destroyed = false,
    parryCount = 0,
    spamCount = 0,
    lastParryClock = 0,
    parriedThisTurn = false,
    lastApproachSpeed = 0,
    lastStatus = "Ready",
    cachedRefs = nil,
    ignoredNames = {}, -- [playerName] = true
    dropdownOpen = false,
    forcedTargetName = nil, -- picked by Random button
}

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
    if not force and state.cachedRefs then
        local c = state.cachedRefs
        if c.u5Tbl and c.pryMod and c.pryMod.Parent ~= nil then
            return c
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

-- Server Player List & Ignore/Random Helpers
local function getServerPlayersList()
    local list = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= localPlayer then
            table.insert(list, plr.Name)
        end
    end
    table.sort(list)
    return list
end

local function getEligiblePlayers()
    local eligible = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= localPlayer and not state.ignoredNames[plr.Name] then
            table.insert(eligible, plr)
        end
    end
    return eligible
end

local function pickRandomEligibleTarget()
    local eligible = getEligiblePlayers()
    if #eligible == 0 then
        state.forcedTargetName = nil
        return nil
    end
    local chosen = eligible[math.random(1, #eligible)]
    state.forcedTargetName = chosen.Name
    return chosen
end

local function getAimCFrame(camera, fallbackCF)
    if state.forcedTargetName and state.ignoredNames[state.forcedTargetName] then
        state.forcedTargetName = nil
    end

    local targetPlr = nil
    if state.forcedTargetName then
        targetPlr = Players:FindFirstChild(state.forcedTargetName)
    end

    if targetPlr and targetPlr.Character then
        local hrp = targetPlr.Character:FindFirstChild("HumanoidRootPart")
        if hrp and hrp:IsA("BasePart") then
            return CFrame.lookAt(fallbackCF.Position, hrp.Position)
        end
    end

    return fallbackCF
end

local function getMouseVec(camera)
    if state.forcedTargetName and not state.ignoredNames[state.forcedTargetName] and camera then
        local targetPlr = Players:FindFirstChild(state.forcedTargetName)
        local hrp = targetPlr and targetPlr.Character and targetPlr.Character:FindFirstChild("HumanoidRootPart")
        if hrp and hrp:IsA("BasePart") then
            local okSp, sp = pcall(function()
                return camera:WorldToScreenPoint(hrp.Position)
            end)
            if okSp and typeSafe(sp) == "Vector3" then
                return { sp.X, sp.Y }
            end
        end
    end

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
        if child:IsA("Model") and not state.ignoredNames[child.Name] then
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

local function fireParryOnce(modeLabel)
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
        state.lastStatus = "Incomplete refs"
        return false
    end

    local camera = Workspace.CurrentCamera
    local rawCamCF = camera and camera.CFrame or CFrame.identity
    local aimCF = getAimCFrame(camera, rawCamCF)
    local mouseVec = getMouseVec(camera)
    local isVR = false
    pcall(function()
        isVR = UserInputService.VREnabled == true
    end)

    local payloadArgs, payloadN
    if usesBall2() then
        local lookRayCF = aimCF
        if not state.forcedTargetName and camera then
            local ray = camera:ScreenPointToRay(mouseVec[1], mouseVec[2], 0)
            lookRayCF = CFrame.lookAt(ray.Origin, ray.Origin + ray.Direction)
        end
        payloadArgs = { aimCF, lookRayCF, isVR }
        payloadN = 3
    else
        payloadArgs = { DEFAULT_DURATION, aimCF, collectAliveTargets(camera), mouseVec, isVR }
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
        if modeLabel == "SPAM" then
            state.spamCount += 1
        else
            state.parryCount += 1
        end
        state.lastStatus = string.format("%s | seq=%d", modeLabel, nextSeq)
        syncBir(refs)
        return true
    end

    return false
end

-- Ball & Target Tracking
local function getMyHRP()
    local char = localPlayer.Character
    if not char then
        return nil
    end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if hrp and hrp:IsA("BasePart") then
        return hrp
    end
    return nil
end

local function isPlayerAlive()
    local alive = Workspace:FindFirstChild("Alive")
    if not alive then
        return true
    end
    return alive:FindFirstChild(localPlayer.Name) ~= nil
end

local function getRealBall()
    local ballsFolder = Workspace:FindFirstChild("Balls")
    if not ballsFolder then
        return nil, nil
    end

    local fallbackBall = nil
    for _, inst in ipairs(ballsFolder:GetChildren()) do
        local part = nil
        if inst:IsA("BasePart") then
            part = inst
        elseif inst:IsA("Model") then
            part = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
        end

        if part then
            local realAttr = inst:GetAttribute("realBall")
            if realAttr == nil then
                realAttr = part:GetAttribute("realBall")
            end
            if realAttr == true then
                return inst, part
            end
            if not fallbackBall then
                fallbackBall = { inst, part }
            end
        end
    end

    if fallbackBall then
        return fallbackBall[1], fallbackBall[2]
    end
    return nil, nil
end

local function getBallTargetName(ballInst, ballPart)
    for _, obj in ipairs({ ballInst, ballPart }) do
        if obj then
            local target = obj:GetAttribute("target")
            if target ~= nil then
                return tostring(target)
            end
            local targetVal = obj:FindFirstChild("Target") or obj:FindFirstChild("target")
            if targetVal and targetVal:IsA("StringValue") then
                return targetVal.Value
            end
            if targetVal and targetVal:IsA("ObjectValue") and targetVal.Value then
                return targetVal.Value.Name
            end
        end
    end
    return nil
end

local function getNearestNonIgnoredEnemyDistance(myPos)
    local alive = Workspace:FindFirstChild("Alive")
    if not alive then
        return math.huge
    end
    local minDist = math.huge
    for _, model in ipairs(alive:GetChildren()) do
        if model:IsA("Model") and model.Name ~= localPlayer.Name and not state.ignoredNames[model.Name] then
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

local function computeDynamicParryRadius(approachSpeed, accel, ping)
    local speedFactor = approachSpeed * 0.20
    local accelLead = math.max(0, accel) * 0.04
    local pingLead = approachSpeed * math.clamp(ping, 0.01, 0.35) * 1.15
    local radius = 9.5 + speedFactor + accelLead + pingLead
    return math.clamp(radius, 9.5, 95)
end

-- Build UI with Single-Line Arrow Dropdown & Random Button
local oldGui = playerGui:FindFirstChild("AutoParryHubGui")
if oldGui then
    oldGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "AutoParryHubGui"
screenGui.ResetOnSpawn = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

local frame = Instance.new("Frame")
frame.Name = "MainFrame"
frame.Size = UDim2.fromOffset(252, 236)
frame.Position = UDim2.new(0.5, -126, 0.12, 0)
frame.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
frame.BorderSizePixel = 0
frame.Active = true
frame.Draggable = true
frame.Parent = screenGui

local frameCorner = Instance.new("UICorner")
frameCorner.CornerRadius = UDim.new(0, 10)
frameCorner.Parent = frame

local frameStroke = Instance.new("UIStroke")
frameStroke.Color = Color3.fromRGB(58, 64, 80)
frameStroke.Thickness = 1
frameStroke.Parent = frame

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -20, 0, 22)
title.Position = UDim2.fromOffset(10, 6)
title.BackgroundTransparency = 1
title.Text = "SMART AUTO PARRY + SPAM"
title.TextColor3 = Color3.fromRGB(235, 240, 250)
title.Font = Enum.Font.GothamBold
title.TextSize = 13
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = frame

local function makeToggleBtn(yPos)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -20, 0, 32)
    btn.Position = UDim2.fromOffset(10, yPos)
    btn.BorderSizePixel = 0
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 12
    btn.Parent = frame

    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 7)
    c.Parent = btn
    return btn
end

local btnAutoParry = makeToggleBtn(32)
local btnAutoSpam = makeToggleBtn(68)

-- Single-line dropdown bar with arrow (^ / v)
local dropdownBar = Instance.new("TextButton")
dropdownBar.Name = "IgnoreDropdownBar"
dropdownBar.Size = UDim2.new(1, -20, 0, 30)
dropdownBar.Position = UDim2.fromOffset(10, 106)
dropdownBar.BackgroundColor3 = Color3.fromRGB(32, 36, 46)
dropdownBar.BorderSizePixel = 0
dropdownBar.Text = ""
dropdownBar.Parent = frame

local ddCorner = Instance.new("UICorner")
ddCorner.CornerRadius = UDim.new(0, 7)
ddCorner.Parent = dropdownBar

local ddStroke = Instance.new("UIStroke")
ddStroke.Color = Color3.fromRGB(70, 78, 98)
ddStroke.Thickness = 1
ddStroke.Parent = dropdownBar

local ddLabel = Instance.new("TextLabel")
ddLabel.Size = UDim2.new(1, -30, 1, 0)
ddLabel.Position = UDim2.fromOffset(8, 0)
ddLabel.BackgroundTransparency = 1
ddLabel.Text = "Ignore Players: None"
ddLabel.TextColor3 = Color3.fromRGB(220, 226, 238)
ddLabel.Font = Enum.Font.GothamSemibold
ddLabel.TextSize = 11
ddLabel.TextXAlignment = Enum.TextXAlignment.Left
ddLabel.TextTruncate = Enum.TextTruncate.AtEnd
ddLabel.Parent = dropdownBar

local ddArrow = Instance.new("TextLabel")
ddArrow.Size = UDim2.fromOffset(22, 30)
ddArrow.Position = UDim2.new(1, -24, 0, 0)
ddArrow.BackgroundTransparency = 1
ddArrow.Text = "⌄"
ddArrow.TextColor3 = Color3.fromRGB(160, 195, 255)
ddArrow.Font = Enum.Font.GothamBold
ddArrow.TextSize = 14
ddArrow.Parent = dropdownBar

-- Random Target button (picks randomly from non-ignored players)
local btnRandom = Instance.new("TextButton")
btnRandom.Name = "RandomTargetBtn"
btnRandom.Size = UDim2.new(1, -20, 0, 32)
btnRandom.Position = UDim2.fromOffset(10, 142)
btnRandom.BackgroundColor3 = Color3.fromRGB(58, 92, 168)
btnRandom.BorderSizePixel = 0
btnRandom.Text = "Random Target: Auto"
btnRandom.TextColor3 = Color3.fromRGB(255, 255, 255)
btnRandom.Font = Enum.Font.GothamBold
btnRandom.TextSize = 12
btnRandom.TextTruncate = Enum.TextTruncate.AtEnd
btnRandom.Parent = frame

local rndCorner = Instance.new("UICorner")
rndCorner.CornerRadius = UDim.new(0, 7)
rndCorner.Parent = btnRandom

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -20, 0, 22)
statusLabel.Position = UDim2.fromOffset(10, 180)
statusLabel.BackgroundTransparency = 1
statusLabel.TextColor3 = Color3.fromRGB(175, 185, 200)
statusLabel.Font = Enum.Font.Gotham
statusLabel.TextSize = 11
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
statusLabel.Parent = frame

local clearHint = Instance.new("TextLabel")
clearHint.Size = UDim2.new(1, -20, 0, 18)
clearHint.Position = UDim2.fromOffset(10, 204)
clearHint.BackgroundTransparency = 1
clearHint.Text = "Tip: Right-click Random to clear pick"
clearHint.TextColor3 = Color3.fromRGB(120, 132, 150)
clearHint.Font = Enum.Font.Gotham
clearHint.TextSize = 10
clearHint.TextXAlignment = Enum.TextXAlignment.Left
clearHint.Parent = frame

-- Expandable Player List Drawer (opens below dropdown bar)
local listPanel = Instance.new("Frame")
listPanel.Name = "IgnoreListPanel"
listPanel.Size = UDim2.fromOffset(232, 148)
listPanel.Position = UDim2.fromOffset(10, 139)
listPanel.BackgroundColor3 = Color3.fromRGB(16, 18, 23)
listPanel.BorderSizePixel = 0
listPanel.Visible = false
listPanel.ZIndex = 10
listPanel.Parent = frame

local lpCorner = Instance.new("UICorner")
lpCorner.CornerRadius = UDim.new(0, 8)
lpCorner.Parent = listPanel

local lpStroke = Instance.new("UIStroke")
lpStroke.Color = Color3.fromRGB(70, 78, 98)
lpStroke.Thickness = 1
lpStroke.Parent = listPanel

local scrollList = Instance.new("ScrollingFrame")
scrollList.Size = UDim2.new(1, -8, 1, -8)
scrollList.Position = UDim2.fromOffset(4, 4)
scrollList.BackgroundTransparency = 1
scrollList.ScrollBarThickness = 4
scrollList.CanvasSize = UDim2.fromOffset(0, 0)
scrollList.ZIndex = 11
scrollList.Parent = listPanel

local listLayout = Instance.new("UIListLayout")
listLayout.Padding = UDim.new(0, 4)
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Parent = scrollList

local function getIgnoredCount()
    local c = 0
    for name, flag in pairs(state.ignoredNames) do
        if flag then
            local plr = Players:FindFirstChild(name)
            if plr and plr ~= localPlayer then
                c += 1
            else
                state.ignoredNames[name] = nil
            end
        end
    end
    return c
end

local function refreshUi()
    if state.autoParry then
        btnAutoParry.Text = "Auto Parry: ON (Smart)"
        btnAutoParry.BackgroundColor3 = Color3.fromRGB(35, 155, 85)
    else
        btnAutoParry.Text = "Auto Parry: OFF"
        btnAutoParry.BackgroundColor3 = Color3.fromRGB(165, 45, 55)
    end

    if state.autoSpam then
        btnAutoSpam.Text = "Auto Spam: ON (0.01s)"
        btnAutoSpam.BackgroundColor3 = Color3.fromRGB(35, 155, 85)
    else
        btnAutoSpam.Text = "Auto Spam: OFF"
        btnAutoSpam.BackgroundColor3 = Color3.fromRGB(165, 45, 55)
    end

    local ignCount = getIgnoredCount()
    if ignCount == 0 then
        ddLabel.Text = "Ignore Players: None"
    else
        local sample = {}
        for name, flag in pairs(state.ignoredNames) do
            if flag then
                table.insert(sample, name)
            end
        end
        table.sort(sample)
        ddLabel.Text = string.format("Ignore (%d): %s", ignCount, table.concat(sample, ", "))
    end

    -- Arrow indicates open/close state (^ when open, v when closed)
    ddArrow.Text = state.dropdownOpen and "^" or "⌄"
    listPanel.Visible = state.dropdownOpen

    if state.forcedTargetName and not state.ignoredNames[state.forcedTargetName] then
        btnRandom.Text = "Random: " .. state.forcedTargetName
    else
        btnRandom.Text = "Random Target (Pool)"
    end

    statusLabel.Text = string.format("P:%d | S:%d | %s", state.parryCount, state.spamCount, state.lastStatus)
end

local function rebuildPlayerDropdown()
    for _, child in ipairs(scrollList:GetChildren()) do
        if child:IsA("TextButton") then
            child:Destroy()
        end
    end

    local names = getServerPlayersList()
    for idx, plrName in ipairs(names) do
        local isIgnored = state.ignoredNames[plrName] == true
        local row = Instance.new("TextButton")
        row.Name = "Plr_" .. plrName
        row.LayoutOrder = idx
        row.Size = UDim2.new(1, -4, 0, 26)
        row.BackgroundColor3 = isIgnored and Color3.fromRGB(125, 38, 46) or Color3.fromRGB(30, 34, 44)
        row.BorderSizePixel = 0
        row.Text = (isIgnored and "[X] Ignore  " or "[  ] Allow   ") .. plrName
        row.TextColor3 = isIgnored and Color3.fromRGB(255, 210, 215) or Color3.fromRGB(225, 232, 245)
        row.Font = Enum.Font.GothamSemibold
        row.TextSize = 11
        row.TextXAlignment = Enum.TextXAlignment.Left
        row.ZIndex = 12
        row.Parent = scrollList

        local rCorner = Instance.new("UICorner")
        rCorner.CornerRadius = UDim.new(0, 5)
        rCorner.Parent = row

        row.MouseButton1Click:Connect(function()
            state.ignoredNames[plrName] = not state.ignoredNames[plrName]
            if not state.ignoredNames[plrName] then
                state.ignoredNames[plrName] = nil
            elseif state.forcedTargetName == plrName then
                state.forcedTargetName = nil
            end
            rebuildPlayerDropdown()
            refreshUi()
        end)
    end

    local totalH = (#names * 30) + 4
    scrollList.CanvasSize = UDim2.fromOffset(0, math.max(totalH, 20))
end

dropdownBar.MouseButton1Click:Connect(function()
    state.dropdownOpen = not state.dropdownOpen
    if state.dropdownOpen then
        rebuildPlayerDropdown()
    end
    refreshUi()
end)

btnRandom.MouseButton1Click:Connect(function()
    local picked = pickRandomEligibleTarget()
    if picked then
        state.lastStatus = "Random -> " .. picked.Name
    else
        state.lastStatus = "No eligible player"
    end
    refreshUi()
end)

btnRandom.MouseButton2Click:Connect(function()
    state.forcedTargetName = nil
    state.lastStatus = "Random cleared"
    refreshUi()
end)

btnAutoParry.MouseButton1Click:Connect(function()
    state.autoParry = not state.autoParry
    state.lastStatus = state.autoParry and "AutoParry ON" or "AutoParry OFF"
    refreshUi()
end)

btnAutoSpam.MouseButton1Click:Connect(function()
    state.autoSpam = not state.autoSpam
    state.lastStatus = state.autoSpam and "AutoSpam ON" or "AutoSpam OFF"
    refreshUi()
end)

local playerConn1 = Players.PlayerAdded:Connect(function()
    if state.dropdownOpen then
        rebuildPlayerDropdown()
    end
    refreshUi()
end)

local playerConn2 = Players.PlayerRemoving:Connect(function(plr)
    state.ignoredNames[plr.Name] = nil
    if state.forcedTargetName == plr.Name then
        state.forcedTargetName = nil
    end
    if state.dropdownOpen then
        rebuildPlayerDropdown()
    end
    refreshUi()
end)

-- Main Detection & Execution Loop
local spamAcc = 0
local wasTargeted = false

local hbConn = RunService.Heartbeat:Connect(function(dt)
    if state.destroyed then
        return
    end
    if not state.autoParry and not state.autoSpam then
        spamAcc = 0
        return
    end

    local myHrp = getMyHRP()
    if not myHrp or not isPlayerAlive() then
        spamAcc = 0
        wasTargeted = false
        state.parriedThisTurn = false
        state.lastApproachSpeed = 0
        return
    end

    local ballInst, ballPart = getRealBall()
    if not ballPart then
        spamAcc = 0
        wasTargeted = false
        state.parriedThisTurn = false
        state.lastApproachSpeed = 0
        return
    end

    local currentTarget = getBallTargetName(ballInst, ballPart)
    -- Skip firing parry when ball is aimed at a player marked as Ignored
    if currentTarget and state.ignoredNames[currentTarget] then
        spamAcc = 0
        wasTargeted = false
        state.parriedThisTurn = false
        state.lastApproachSpeed = 0
        return
    end

    local targeted = (currentTarget == nil) or (currentTarget == localPlayer.Name)
    if not targeted then
        spamAcc = 0
        wasTargeted = false
        state.parriedThisTurn = false
        state.lastApproachSpeed = 0
        return
    end

    if not wasTargeted then
        wasTargeted = true
        state.parriedThisTurn = false
        state.lastApproachSpeed = 0
    end

    local myPos = myHrp.Position
    local ballPos = ballPart.Position
    local vel = ballPart.AssemblyLinearVelocity
    local speed = vel.Magnitude
    local toMe = myPos - ballPos
    local dist = toMe.Magnitude

    local approachSpeed = 0
    if dist > 0.001 and speed > 0.1 then
        approachSpeed = math.max(0, vel:Dot(toMe.Unit))
    end

    local accel = 0
    if dt > 0 and state.lastApproachSpeed > 0 then
        accel = (approachSpeed - state.lastApproachSpeed) / dt
    end
    state.lastApproachSpeed = approachSpeed

    local enemyDist = getNearestNonIgnoredEnemyDistance(myPos)
    local ping = 0.05
    pcall(function()
        ping = localPlayer:GetNetworkPing()
    end)

    local dynamicRadius = computeDynamicParryRadius(approachSpeed, accel, ping)

    -- 1) Auto Spam Parry (0.01s)
    local spamBallRange = math.clamp(16 + (speed * 0.06), 16, 28)
    local spamEnemyRange = math.clamp(20 + (speed * 0.06), 20, 32)
    local inSpamClash = state.autoSpam
        and (dist <= spamBallRange and enemyDist <= spamEnemyRange and speed >= 35)

    if inSpamClash then
        spamAcc += dt
        if spamAcc >= SPAM_INTERVAL then
            spamAcc -= SPAM_INTERVAL
            if spamAcc >= SPAM_INTERVAL then
                spamAcc = 0
            end
            pcall(fireParryOnce, "SPAM")
            refreshUi()
        end
        return
    else
        spamAcc = 0
    end

    -- 2) Smart Dynamic Auto Parry
    if state.autoParry and not state.parriedThisTurn and approachSpeed > 1 then
        local predictedDist = math.max(0, dist - (approachSpeed * math.clamp(ping, 0.01, 0.25)))

        if dist <= dynamicRadius or predictedDist <= (dynamicRadius * 0.92) then
            local cooldownPassed = (os.clock() - state.lastParryClock) >= 0.14
            if cooldownPassed then
                local fired = pcall(fireParryOnce, string.format("PARRY(R:%.0f)", dynamicRadius))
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
    if hbConn then
        hbConn:Disconnect()
        hbConn = nil
    end
    if playerConn1 then
        playerConn1:Disconnect()
        playerConn1 = nil
    end
    if playerConn2 then
        playerConn2:Disconnect()
        playerConn2 = nil
    end
    if screenGui then
        screenGui:Destroy()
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
    SetIgnored = function(name, ignored)
        if type(name) == "string" then
            state.ignoredNames[name] = (ignored == true) or nil
            if state.forcedTargetName == name and state.ignoredNames[name] then
                state.forcedTargetName = nil
            end
            if state.dropdownOpen then
                rebuildPlayerDropdown()
            end
            refreshUi()
        end
    end,
    PickRandomTarget = pickRandomEligibleTarget,
    Destroy = destroyAll,
}

rawset(env, "AutoParryHub", api)
resolveRefs(true)
refreshUi()
return api
