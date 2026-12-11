local DOGGUE_ICONS = {
	home='rbxassetid://10723407389',settings='rbxassetid://10734950309',user='rbxassetid://10747373176',
	users='rbxassetid://10747373426',shield='rbxassetid://10734951847',sword='rbxassetid://10734975486',
	swords='rbxassetid://10734975692',target='rbxassetid://10734977012',crosshair='rbxassetid://10709818534',
	eye='rbxassetid://10723346959',['eye-off']='rbxassetid://10723346871',zap='rbxassetid://10723345749',
	star='rbxassetid://10734966248',heart='rbxassetid://10723406885',activity='rbxassetid://10709752035',
	cpu='rbxassetid://10709813383',smartphone='rbxassetid://10734963940',gamepad='rbxassetid://10723395457',
	search='rbxassetid://10734943674',bell='rbxassetid://10709775704',check='rbxassetid://10709790644',
	x='rbxassetid://10747384394',info='rbxassetid://10723415903',pin='rbxassetid://7072718362'
}

local UILibrary = (function()
	local a = {}
	if not isfolder then function isfolder() return false end end
	if not makefolder then function makefolder() end end
	if not writefile then function writefile() end end
	if not readfile then function readfile() return nil end end
	if not isfile then function isfile() return false end end

	local b = game
	local c = workspace
	local d = getgenv
	local e = cloneref or function(x) return x end
	local f = pairs
	local g = warn
	local h = setmetatable
	local i = Color3
	local j = UDim2
	local k = UDim
	local l = Instance
	local m = Enum
	local n = math

	local function blendUiColor(colA, colB, amount)
		return i.new(
			colA.R + (colB.R - colA.R) * amount,
			colA.G + (colB.G - colA.G) * amount,
			colA.B + (colB.B - colA.B) * amount
		)
	end

	local FONT_GOTHAM_BOLD = Font.new("rbxasset://fonts/families/GothamSSm.json", m.FontWeight.Bold)
	local FONT_GOTHAM_REGULAR = Font.new("rbxasset://fonts/families/GothamSSm.json", m.FontWeight.Regular)
	local FONT_GOTHAM_SEMIBOLD = Font.new("rbxasset://fonts/families/GothamSSm.json", m.FontWeight.SemiBold)
	local FONT_MONTSERRAT_BOLD = Font.new("rbxasset://fonts/families/Montserrat.json", m.FontWeight.Bold)
	local FONT_SOURCE_REGULAR = Font.new("rbxasset://fonts/families/SourceSansPro.json", m.FontWeight.Regular)

	local o = e(b:GetService("UserInputService"))
	local p = e(b:GetService("ContentProvider"))
	local q = e(b:GetService("TweenService"))
	local r = e(b:GetService("HttpService"))
	local s = e(b:GetService("TextService"))
	local t = e(b:GetService("Players"))
	local u = e(b:GetService("CoreGui"))

	local v = 0
	local w = 0
	local x_root
	local monthNum = os.date("*t").month
	local seasonIcon = monthNum == 12 and "rbxassetid://132527657466556"
		or ((monthNum == 10 or monthNum == 11) and "rbxassetid://114410092193955" or "rbxassetid://85274569577523")

	local function genRandName(len)
		v = v + 1
		local length = len or math.random(14, 22)
		local chars = table.create(length)
		for idx = 1, length do
			local pick = math.random(1, 63)
			if idx == length then
				pick = (pick + v * 19 + length * 7) % 63 + 1
			end
			chars[idx] = string.sub("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_", pick, pick)
		end
		return table.concat(chars)
	end

	local QCache, QUsedNames = {}, {}
	local QNameAlphabet = "0123456789!@#$%^&*_-+=~"
	local function makeRandomUiName()
		local name
		repeat
			local length = math.random(24, 32)
			local chars = table.create(length)
			for index = 1, length do
				local pos = math.random(1, #QNameAlphabet)
				chars[index] = QNameAlphabet:sub(pos, pos)
			end
			name = table.concat(chars)
		until not QUsedNames[name]
		QUsedNames[name] = true
		return name
	end

	local function Q(key)
		if not QCache[key] then
			QCache[key] = makeRandomUiName()
		end
		return QCache[key]
	end

	local globalKey = genRandName(n.random(14, 22))
	local markerAttr = genRandName(n.random(12, 18))

	local function getGuiParent()
		local hui
		pcall(function()
			if typeof(gethui) == "function" then
				hui = e(gethui())
			end
		end)
		return hui or u
	end

	local function forEachGuiRoot(fn)
		fn(getGuiParent())
		fn(u)
		fn(t.LocalPlayer and t.LocalPlayer:FindFirstChildOfClass("PlayerGui"))
	end

	local uiClasses = {
		ScreenGui = true, Frame = true, ScrollingFrame = true, TextLabel = true,
		TextButton = true, TextBox = true, ImageLabel = true, ImageButton = true,
		Folder = true, UICorner = true, UIStroke = true, UIGradient = true,
		UIPadding = true, UIListLayout = true, UIScale = true
	}

	local function newUiInstance(cls)
		w = w + 1
		local inst = l.new(cls)
		inst.Name = makeRandomUiName()
		return inst
	end

	local function makeInst(cls, ...)
		if uiClasses[cls] then
			return newUiInstance(cls)
		end
		return l.new(cls, ...)
	end

	local function registerGui(gui)
		if not gui then return end
		gui:SetAttribute(markerAttr, genRandName(math.random(14, 22)))
		x_root = gui
		if d then
			d()[globalKey] = gui
		end
	end

	local function cleanupOldGui()
		forEachGuiRoot(function(root)
			if not root then return end
			for _, child in ipairs(root:GetChildren()) do
				if child:IsA("ScreenGui") and child:GetAttribute(markerAttr) ~= nil then
					child:Destroy()
				end
			end
		end)
	end

	a[7] = function()
		cleanupOldGui()
		if d and globalKey and d()[globalKey] then
			pcall(function() d()[globalKey]:Destroy() end)
			d()[globalKey] = nil
		end
		if x_root and x_root.Parent then
			pcall(function() x_root:Destroy() end)
			x_root = nil
		end
	end

	local function createScreenGui()
		local sg = newUiInstance("ScreenGui")
		sg.ResetOnSpawn = false
		sg.IgnoreGuiInset = true
		sg.ZIndexBehavior = m.ZIndexBehavior.Sibling
		sg.Parent = getGuiParent()
		registerGui(sg)
		return sg
	end

	local mouse = t.LocalPlayer:GetMouse()

	local h = {
		Language = {
			ModuleEnabled = "Enabled",
			ModuleDisabled = "Disabled",
		},
		Colors = {
			Background = i.fromRGB(7, 7, 9),
			Card = i.fromRGB(18, 10, 13),
			CardDeep = i.fromRGB(10, 8, 11),
			Stroke = i.fromRGB(48, 27, 34),
			StrokeHot = i.fromRGB(105, 30, 42),
			Accent = i.fromRGB(248, 43, 54),
			AccentDim = i.fromRGB(185, 28, 40),
			AccentSoft = i.fromRGB(255, 166, 175),
			AccentGlow = i.fromRGB(248, 43, 54),
			Text = i.fromRGB(242, 240, 244),
			SubText = i.fromRGB(132, 128, 138),
			NotifyBg = i.fromRGB(13, 9, 12),
			Danger = i.fromRGB(248, 45, 58),
			Success = i.fromRGB(72, 210, 140)
		},
		DefaultColors = {},
		Connections = h({}, {
			__index = {
				disconnect = function(self, key)
					if self[key] then
						self[key]:Disconnect()
						self[key] = nil
					end
				end,
				disconnect_all = function(self)
					for key, conn in pairs(self) do
						if typeof(conn) ~= "function" and conn.Disconnect then
							conn:Disconnect()
							self[key] = nil
						end
					end
				end
			}
		}),
		Library = {
			_all_modules = {},
			_config = nil,
			_choosing_keybind = false,
			_blocking_drag = false,
			_device = nil,
			_ui_open = true,
			_ui_scale = 1,
			_ui_loaded = false,
			_ui = nil,
			_dragging = false,
			_drag_start = nil,
			_container_position = nil,
			_tab = 0,
			_active_tab_ref = nil,
			_container_uiscale = nil,
		}
	}

	for key, col in f(h.Colors) do
		h.DefaultColors[key] = col
	end

	local lang = h.Language
	local conns = h.Connections
	local lib = h.Library
	lib.__index = lib

	local activeKeybindCapture = nil
	function lib.start_keybind_capture(region, on_bind, on_clear, clear_middle_inside)
		if activeKeybindCapture and activeKeybindCapture.Connected then
			activeKeybindCapture:Disconnect()
		end
		activeKeybindCapture = nil
		lib._choosing_keybind = true

		local captureConnection
		local function finish_capture()
			if captureConnection and captureConnection.Connected then
				captureConnection:Disconnect()
			end
			if activeKeybindCapture == captureConnection then
				activeKeybindCapture = nil
			end
			lib._choosing_keybind = false
		end

		captureConnection = o.InputBegan:Connect(function(input, gameProcessed)
			local inputType = input.UserInputType
			local isMouseClick = inputType == m.UserInputType.MouseButton1
				or inputType == m.UserInputType.MouseButton2
				or inputType == m.UserInputType.MouseButton3
			if isMouseClick then
				local inside = false
				if region and region.Parent then
					local pos = input.Position
					local ap = region.AbsolutePosition
					local as = region.AbsoluteSize
					inside = pos.X >= ap.X and pos.X <= ap.X + as.X and pos.Y >= ap.Y and pos.Y <= ap.Y + as.Y
				end
				if inside then
					if clear_middle_inside and inputType == m.UserInputType.MouseButton3 then
						finish_capture()
						on_clear()
					end
					return
				end
				finish_capture()
				on_clear()
				return
			end

			if gameProcessed or inputType ~= m.UserInputType.Keyboard or input.KeyCode == m.KeyCode.Unknown then
				return
			end
			finish_capture()
			if input.KeyCode == m.KeyCode.Backspace or input.KeyCode == m.KeyCode.Delete then
				on_clear()
			else
				on_bind(input.KeyCode)
			end
		end)
		activeKeybindCapture = captureConnection
	end

	local function resolveIcon(iconName)
		if not iconName then return "" end
		if tostring(iconName):find("rbxassetid://") then return iconName end
		return DOGGUE_ICONS[iconName] or ""
	end

	a[7]()
	if not isfolder("AutoParryHub") then
		makefolder("AutoParryHub")
	end

	local cfgStore = {}
	cfgStore.__index = cfgStore
	function cfgStore.save(_, id, tbl)
		pcall(function()
			writefile("AutoParryHub/" .. tostring(id) .. ".json", r:JSONEncode(tbl))
		end)
	end
	function cfgStore.load(self, id, defaultTbl)
		local ok, decoded = pcall(function()
			local path = "AutoParryHub/" .. tostring(id) .. ".json"
			if not isfile(path) then
				self:save(id, defaultTbl)
				return defaultTbl
			end
			local raw = readfile(path)
			if not raw then return defaultTbl end
			return r:JSONDecode(raw)
		end)
		return (ok and type(decoded) == "table") and decoded or { _flags = {}, _keybinds = {}, _library = {} }
	end

	lib._config = cfgStore:load(b.GameId, { _flags = {}, _keybinds = {}, _library = {} })
	lib._config._flags = type(lib._config._flags) == "table" and lib._config._flags or {}
	lib._config._keybinds = type(lib._config._keybinds) == "table" and lib._config._keybinds or {}
	lib._config._library = type(lib._config._library) == "table" and lib._config._library or {}
	lib._config._gui = type(lib._config._gui) == "table" and lib._config._gui or {}
	lib._config._gui.toggle_key = "Enum.KeyCode.LeftControl"
	if lib._config._gui.hide_minimized == nil then
		lib._config._gui.hide_minimized = false
	end
	cfgStore:save(b.GameId, lib._config)

	local rootGui = createScreenGui()
	rootGui.ZIndexBehavior = m.ZIndexBehavior.Global

	local notifyHolder = makeInst("Frame")
	notifyHolder.Size = j.new(0, 320, 1, -40)
	notifyHolder.Position = j.new(0, 18, 1, -20)
	notifyHolder.AnchorPoint = Vector2.new(0, 1)
	notifyHolder.BackgroundTransparency = 1
	notifyHolder.ClipsDescendants = false
	notifyHolder.Parent = rootGui

	local notifyLayout = l.new("UIListLayout")
	notifyLayout.VerticalAlignment = m.VerticalAlignment.Bottom
	notifyLayout.Padding = k.new(0, 10)
	notifyLayout.Parent = notifyHolder

	local notifColors = {
		success = i.fromRGB(72, 210, 140),
		info = i.fromRGB(88, 101, 242),
		warn = i.fromRGB(245, 190, 65),
		error = i.fromRGB(248, 45, 58)
	}
	local notifIcons = {
		success = "check",
		info = "info",
		warn = "rbxassetid://10709753149",
		error = "x"
	}

	function lib.SendNotification(opts)
		local cols = h.Colors
		local duration = math.max(0.5, tonumber(opts.duration) or 3)
		local nType = string.lower(tostring(opts.type or "info"))
		if nType == "warning" then nType = "warn" end
		local accentCol = notifColors[nType] or opts.iconColor or cols.Accent
		local iconImg = opts.icon or notifIcons[nType] or "info"

		local holder = makeInst("Frame")
		holder.Size = j.new(1, 0, 0, 68)
		holder.BackgroundTransparency = 1
		holder.Parent = notifyHolder

		local card = makeInst("Frame")
		card.Size = j.new(1, 0, 1, 0)
		card.Position = j.new(-1.08, 0, 0, 0)
		card.BackgroundColor3 = cols.NotifyBg
		card.BackgroundTransparency = 0.04
		card.BorderSizePixel = 0
		card.ClipsDescendants = true
		card.Parent = holder

		local cCorner = makeInst("UICorner")
		cCorner.CornerRadius = k.new(0, 10)
		cCorner.Parent = card

		local cStroke = makeInst("UIStroke")
		cStroke.Color = accentCol
		cStroke.Transparency = 0.55
		cStroke.Thickness = 1
		cStroke.Parent = card

		local iconBox = makeInst("ImageLabel")
		iconBox.BackgroundTransparency = 1
		iconBox.Size = j.new(0, 18, 0, 18)
		iconBox.Position = j.new(0, 14, 0.5, 0)
		iconBox.AnchorPoint = Vector2.new(0, 0.5)
		iconBox.Image = resolveIcon(iconImg)
		iconBox.ImageColor3 = accentCol
		iconBox.ScaleType = m.ScaleType.Fit
		iconBox.Parent = card

		local titleLbl = makeInst("TextLabel")
		titleLbl.Text = opts.title or "Notification"
		titleLbl.FontFace = FONT_GOTHAM_BOLD
		titleLbl.TextSize = 12
		titleLbl.TextColor3 = cols.Text
		titleLbl.BackgroundTransparency = 1
		titleLbl.Position = j.new(0, 42, 0, 12)
		titleLbl.Size = j.new(1, -56, 0, 16)
		titleLbl.TextXAlignment = m.TextXAlignment.Left
		titleLbl.Parent = card

		local bodyLbl = makeInst("TextLabel")
		bodyLbl.Text = opts.text or ""
		bodyLbl.FontFace = FONT_GOTHAM_REGULAR
		bodyLbl.TextSize = 11
		bodyLbl.TextColor3 = cols.SubText
		bodyLbl.BackgroundTransparency = 1
		bodyLbl.Position = j.new(0, 42, 0, 30)
		bodyLbl.Size = j.new(1, -56, 0, 24)
		bodyLbl.TextWrapped = true
		bodyLbl.TextXAlignment = m.TextXAlignment.Left
		bodyLbl.Parent = card

		q:Create(card, TweenInfo.new(0.4, m.EasingStyle.Quint, m.EasingDirection.Out), {
			Position = j.new(0, 0, 0, 0)
		}):Play()

		task.delay(duration, function()
			if not holder.Parent then return end
			q:Create(card, TweenInfo.new(0.32, m.EasingStyle.Quint, m.EasingDirection.In), {
				Position = j.new(-1.08, 0, 0, 0)
			}):Play()
			task.delay(0.35, function()
				if holder.Parent then holder:Destroy() end
			end)
		end)
	end

	function lib.get_screen_scale(self)
		local ratio = c.CurrentCamera.ViewportSize.X / 1400
		if self._device == "Mobile" then
			self._ui_scale = math.clamp(ratio * 0.97, 0.68, 0.9)
		else
			self._ui_scale = math.clamp(ratio, 0.5, 1.2)
		end
	end

	function lib.get_device(self)
		if not o.TouchEnabled and o.KeyboardEnabled and o.MouseEnabled then
			self._device = "PC"
		elseif o.TouchEnabled then
			self._device = "Mobile"
		elseif o.GamepadEnabled then
			self._device = "Console"
		else
			self._device = "Unknown"
		end
	end

	function lib.flag_type(_, flagName, expectedType)
		if lib._config._flags[flagName] == nil then return false end
		return typeof(lib._config._flags[flagName]) == expectedType
	end

	function lib.new()
		local self = setmetatable({ _loaded = false }, lib)
		self:create_ui()
		self:load()
		self:change_visiblity(true)
		return self
	end

	function lib.create_ui(self)
		local cols = h.Colors
		local container = makeInst("Frame")
		container.ClipsDescendants = true
		container.AnchorPoint = Vector2.new(0.5, 0.5)
		container.Name = Q("MainContainer")
		container.BackgroundColor3 = cols.Background
		container.Position = j.new(0.5, 0, 0.5, 0)
		container.Size = j.new(0, 0, 0, 0)
		container.Active = true
		container.BorderSizePixel = 0
		container.Parent = rootGui

		local cCorner = makeInst("UICorner")
		cCorner.CornerRadius = k.new(0, 18)
		cCorner.Parent = container

		local cStroke = makeInst("UIStroke")
		cStroke.Color = cols.StrokeHot
		cStroke.Transparency = 0.6
		cStroke.ApplyStrokeMode = m.ApplyStrokeMode.Border
		cStroke.Parent = container

		local body = makeInst("Frame")
		body.BackgroundTransparency = 1
		body.Name = Q("Body")
		body.Size = j.new(0, 698, 0, 479)
		body.BorderSizePixel = 0
		body.Parent = container

		-- Search Box
		local searchBar = makeInst("Frame")
		searchBar.Name = Q("SearchBar")
		searchBar.Size = j.new(0, 200, 0, 32)
		searchBar.Position = j.new(1, -14, 0, 10)
		searchBar.AnchorPoint = Vector2.new(1, 0)
		searchBar.BackgroundColor3 = i.fromRGB(24, 8, 11)
		searchBar.BorderSizePixel = 0
		searchBar.Parent = body

		local sCorner = makeInst("UICorner")
		sCorner.CornerRadius = k.new(1, 0)
		sCorner.Parent = searchBar

		local sStroke = makeInst("UIStroke")
		sStroke.Color = cols.StrokeHot
		sStroke.Transparency = 0.42
		sStroke.Parent = searchBar

		local sIcon = makeInst("ImageLabel")
		sIcon.Size = j.new(0, 15, 0, 15)
		sIcon.Position = j.new(0, 8, 0.5, 0)
		sIcon.AnchorPoint = Vector2.new(0, 0.5)
		sIcon.ImageColor3 = cols.Accent
		sIcon.BackgroundTransparency = 1
		sIcon.Image = resolveIcon("search")
		sIcon.Parent = searchBar

		local searchBox = makeInst("TextBox")
		searchBox.Size = j.new(1, -38, 1, 0)
		searchBox.Position = j.new(0, 32, 0, 0)
		searchBox.TextXAlignment = m.TextXAlignment.Left
		searchBox.BackgroundTransparency = 1
		searchBox.PlaceholderText = "Search modules..."
		searchBox.PlaceholderColor3 = cols.SubText
		searchBox.TextColor3 = cols.Text
		searchBox.FontFace = FONT_GOTHAM_REGULAR
		searchBox.TextSize = 12
		searchBox.ClearTextOnFocus = false
		searchBox.Text = ""
		searchBox.Parent = searchBar

		searchBox:GetPropertyChangedSignal("Text"):Connect(function()
			local query = searchBox.Text:lower()
			for _, modData in ipairs(lib._all_modules) do
				local title = modData.title or ""
				local vis = query == "" or title:find(query, 1, true) ~= nil
				if modData.frame.Visible ~= vis then
					modData.frame.Visible = vis
				end
			end
		end)

		-- FPS & Ping Panel
		local metricsRunService = b:GetService("RunService")
		local metricsPanel = makeInst("Frame")
		metricsPanel.Name = Q("Metrics")
		metricsPanel.Size = j.new(0, 235, 0, 32)
		metricsPanel.Position = j.new(0, 227, 0, 12)
		metricsPanel.BackgroundColor3 = cols.CardDeep
		metricsPanel.BackgroundTransparency = 0.02
		metricsPanel.BorderSizePixel = 0
		metricsPanel.Parent = body

		local mCorner = makeInst("UICorner")
		mCorner.CornerRadius = k.new(0, 10)
		mCorner.Parent = metricsPanel

		local mStroke = makeInst("UIStroke")
		mStroke.Color = cols.StrokeHot
		mStroke.Transparency = 0.32
		mStroke.Thickness = 1
		mStroke.Parent = metricsPanel

		local fpsTitle = makeInst("TextLabel")
		fpsTitle.Size = j.new(0, 27, 1, 0)
		fpsTitle.Position = j.new(0, 10, 0, -2)
		fpsTitle.BackgroundTransparency = 1
		fpsTitle.FontFace = FONT_GOTHAM_SEMIBOLD
		fpsTitle.Text = "FPS"
		fpsTitle.TextSize = 11
		fpsTitle.TextColor3 = cols.AccentSoft
		fpsTitle.TextXAlignment = m.TextXAlignment.Left
		fpsTitle.Parent = metricsPanel

		local fpsVal = makeInst("TextLabel")
		fpsVal.Size = j.new(0, 43, 1, 0)
		fpsVal.Position = j.new(0, 40, 0, 0)
		fpsVal.BackgroundTransparency = 1
		fpsVal.FontFace = FONT_GOTHAM_BOLD
		fpsVal.Text = "-- /s"
		fpsVal.TextSize = 12
		fpsVal.TextColor3 = cols.Text
		fpsVal.TextXAlignment = m.TextXAlignment.Left
		fpsVal.Parent = metricsPanel

		local mDiv = makeInst("Frame")
		mDiv.Size = j.new(0, 1, 0, 16)
		mDiv.Position = j.new(0, 108, 0.5, 0)
		mDiv.AnchorPoint = Vector2.new(0, 0.5)
		mDiv.BackgroundColor3 = cols.StrokeHot
		mDiv.BackgroundTransparency = 0.2
		mDiv.BorderSizePixel = 0
		mDiv.Parent = metricsPanel

		local pingTitle = makeInst("TextLabel")
		pingTitle.Size = j.new(0, 34, 1, 0)
		pingTitle.Position = j.new(0, 121, 0, -2)
		pingTitle.BackgroundTransparency = 1
		pingTitle.FontFace = FONT_GOTHAM_SEMIBOLD
		pingTitle.Text = "PING"
		pingTitle.TextSize = 11
		pingTitle.TextColor3 = cols.AccentSoft
		pingTitle.TextXAlignment = m.TextXAlignment.Left
		pingTitle.Parent = metricsPanel

		local pingVal = makeInst("TextLabel")
		pingVal.Size = j.new(0, 59, 1, 0)
		pingVal.Position = j.new(0, 160, 0, 0)
		pingVal.BackgroundTransparency = 1
		pingVal.FontFace = FONT_GOTHAM_BOLD
		pingVal.Text = "-- ms"
		pingVal.TextSize = 12
		pingVal.TextColor3 = cols.Text
		pingVal.TextXAlignment = m.TextXAlignment.Left
		pingVal.Parent = metricsPanel

		local frames, elapsed = 0, 0
		local fpsConn
		fpsConn = metricsRunService.RenderStepped:Connect(function(dt)
			if not metricsPanel.Parent then
				if fpsConn and fpsConn.Connected then fpsConn:Disconnect() end
				return
			end
			frames += 1
			elapsed += dt
			if elapsed >= 1 then
				fpsVal.Text = tostring(math.floor(frames / elapsed + 0.5)) .. " /s"
				frames, elapsed = 0, 0
				local ok, ms = pcall(function()
					return t.LocalPlayer and math.floor(t.LocalPlayer:GetNetworkPing() * 1000) or nil
				end)
				pingVal.Text = (ok and ms) and (tostring(ms) .. " ms") or "-- ms"
			end
		end)

		-- Tab List
		local tabFrame = makeInst("ScrollingFrame")
		tabFrame.ScrollBarImageTransparency = 0.22
		tabFrame.ScrollBarImageColor3 = cols.AccentDim
		tabFrame.ScrollBarThickness = 3
		tabFrame.Name = Q("Tabs")
		tabFrame.Size = j.new(0, 129, 0, 440)
		tabFrame.Selectable = false
		tabFrame.AutomaticCanvasSize = m.AutomaticSize.XY
		tabFrame.BackgroundTransparency = 1
		tabFrame.Position = j.new(0.0261, 0, 0.16, 0)
		tabFrame.BorderSizePixel = 0
		tabFrame.CanvasSize = j.new(0, 0, 0.5, 0)
		tabFrame.Parent = body

		local tabLayout = makeInst("UIListLayout")
		tabLayout.Padding = k.new(0, 4)
		tabLayout.SortOrder = m.SortOrder.LayoutOrder
		tabLayout.Parent = tabFrame

		local function addHLine(pos, sz)
			local line = makeInst("Frame")
			line.Name = Q("HLine")
			line.BackgroundTransparency = 0.38
			line.BorderSizePixel = 0
			line.BackgroundColor3 = cols.Stroke
			line.Position = pos
			line.Size = sz
			line.Parent = body
			local grad = makeInst("UIGradient")
			grad.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.3, 0),
				NumberSequenceKeypoint.new(0.7, 0),
				NumberSequenceKeypoint.new(1, 1)
			})
			grad.Parent = line
		end
		addHLine(j.new(0.23, 0, 0.12, 0), j.new(0, 450, 0, 1))
		addHLine(j.new(0, 0, 0.12, 0), j.new(0, 157, 0, 1))

		local vDiv = makeInst("Frame")
		vDiv.BackgroundTransparency = 0.14
		vDiv.BorderSizePixel = 0
		vDiv.BackgroundColor3 = blendUiColor(cols.StrokeHot, cols.AccentDim, 0.40)
		vDiv.Position = j.new(0.225, 0, 0.13, 0)
		vDiv.Size = j.new(0, 1, 0.78, 0)
		vDiv.Parent = body

		local vGrad = makeInst("UIGradient")
		vGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.15, 0),
			NumberSequenceKeypoint.new(0.85, 0),
			NumberSequenceKeypoint.new(1, 1)
		})
		vGrad.Rotation = 90
		vGrad.Parent = vDiv

		local hubTitle = makeInst("TextLabel")
		hubTitle.FontFace = FONT_GOTHAM_BOLD
		hubTitle.RichText = true
		hubTitle.TextColor3 = cols.Text
		hubTitle.TextTransparency = 0.05
		hubTitle.Text = '<font color="#F82B36">A</font>uto Parry'
		hubTitle.Name = Q("HubTitle")
		hubTitle.Size = j.new(0, 110, 0, 18)
		hubTitle.AnchorPoint = Vector2.new(0, 0.5)
		hubTitle.Position = j.new(0, 44, 0.055, 0)
		hubTitle.BackgroundTransparency = 1
		hubTitle.TextXAlignment = m.TextXAlignment.Left
		hubTitle.TextSize = 15
		hubTitle.Parent = body

		local logoImg = makeInst("ImageLabel")
		logoImg.ScaleType = m.ScaleType.Fit
		logoImg.AnchorPoint = Vector2.new(0, 0.5)
		logoImg.Image = seasonIcon
		logoImg.BackgroundTransparency = 1
		logoImg.Position = j.new(0, 15, 0.055, 1)
		logoImg.Name = Q("Logo")
		logoImg.Size = j.new(0, 20, 0, 30)
		logoImg.BorderSizePixel = 0
		logoImg.Parent = body

		local sectionsFolder = makeInst("Folder")
		sectionsFolder.Name = Q("Sections")
		sectionsFolder.Parent = body

		local toggleBtn = makeInst("TextButton")
		toggleBtn.Text = ""
		toggleBtn.AutoButtonColor = false
		toggleBtn.BackgroundTransparency = 1
		toggleBtn.Name = Q("ToggleBtn")
		toggleBtn.Position = j.new(0.0201, 0, 0.0292, 0)
		toggleBtn.Size = j.new(0, 24, 0, 24)
		toggleBtn.BorderSizePixel = 0
		toggleBtn.Parent = body

		local uiScale = makeInst("UIScale")
		uiScale.Parent = container
		self._container_uiscale = uiScale
		self._ui = rootGui

		-- Player Profile Card
		local lpObj = t.LocalPlayer
		local profCard = makeInst("Frame")
		profCard.Name = Q("Profile")
		profCard.AnchorPoint = Vector2.new(0, 1)
		profCard.Position = j.new(0.0261, -2, 0.961, 0)
		profCard.Size = j.new(0, 129, 0, 52)
		profCard.BackgroundColor3 = cols.CardDeep
		profCard.BorderSizePixel = 0
		profCard.Parent = body

		local pCorner = makeInst("UICorner")
		pCorner.CornerRadius = k.new(0, 11)
		pCorner.Parent = profCard

		local pStroke = makeInst("UIStroke")
		pStroke.Color = cols.StrokeHot
		pStroke.Transparency = 0.52
		pStroke.Thickness = 1
		pStroke.Parent = profCard

		local avatarImg = makeInst("ImageLabel")
		avatarImg.Name = Q("Avatar")
		avatarImg.Size = j.new(0, 32, 0, 32)
		avatarImg.Position = j.new(0, 9, 0.5, 0)
		avatarImg.AnchorPoint = Vector2.new(0, 0.5)
		avatarImg.BackgroundColor3 = cols.Card
		avatarImg.BorderSizePixel = 0
		avatarImg.Image = ""
		avatarImg.ScaleType = m.ScaleType.Crop
		avatarImg.Parent = profCard

		local aCorner = makeInst("UICorner")
		aCorner.CornerRadius = k.new(1, 0)
		aCorner.Parent = avatarImg

		local aStroke = makeInst("UIStroke")
		aStroke.Color = cols.Accent
		aStroke.Transparency = 0.1
		aStroke.Thickness = 1.3
		aStroke.Parent = avatarImg

		local dispLbl = makeInst("TextLabel")
		dispLbl.Size = j.new(0, 76, 0, 14)
		dispLbl.Position = j.new(0, 48, 0, 10)
		dispLbl.BackgroundTransparency = 1
		dispLbl.FontFace = FONT_GOTHAM_SEMIBOLD
		dispLbl.TextSize = 11
		dispLbl.TextXAlignment = m.TextXAlignment.Left
		dispLbl.TextColor3 = cols.Text
		dispLbl.TextTruncate = m.TextTruncate.AtEnd
		dispLbl.Text = lpObj and lpObj.DisplayName or "Player"
		dispLbl.Parent = profCard

		local userLbl = makeInst("TextLabel")
		userLbl.Size = j.new(0, 76, 0, 13)
		userLbl.Position = j.new(0, 48, 0, 25)
		userLbl.BackgroundTransparency = 1
		userLbl.FontFace = FONT_GOTHAM_REGULAR
		userLbl.TextSize = 9
		userLbl.TextXAlignment = m.TextXAlignment.Left
		userLbl.TextColor3 = cols.SubText
		userLbl.TextTruncate = m.TextTruncate.AtEnd
		userLbl.Text = lpObj and ("@" .. lpObj.Name) or "@player"
		userLbl.Parent = profCard

		if lpObj then
			task.spawn(function()
				local ok, thumb = pcall(function()
					return t:GetUserThumbnailAsync(lpObj.UserId, m.ThumbnailType.HeadShot, m.ThumbnailSize.Size100x100)
				end)
				if ok and thumb then avatarImg.Image = thumb end
			end)
		end

		-- Dragging
		conns.container_input_began = container.InputBegan:Connect(function(inp)
			if lib._blocking_drag then return end
			if inp.UserInputType ~= m.UserInputType.MouseButton1 and inp.UserInputType ~= m.UserInputType.Touch then return end
			self._dragging = true
			self._drag_start = inp.Position
			self._container_position = container.Position
			conns.container_input_ended = inp.Changed:Connect(function()
				if inp.UserInputState == m.UserInputState.End then
					conns:disconnect("container_input_ended")
					self._dragging = false
				end
			end)
		end)

		conns.input_changed = o.InputChanged:Connect(function(inp)
			if not self._dragging or lib._blocking_drag then return end
			if inp.UserInputType ~= m.UserInputType.MouseMovement and inp.UserInputType ~= m.UserInputType.Touch then return end
			local delta = inp.Position - self._drag_start
			q:Create(container, TweenInfo.new(0.16), {
				Position = j.new(
					self._container_position.X.Scale,
					self._container_position.X.Offset + delta.X,
					self._container_position.Y.Scale,
					self._container_position.Y.Offset + delta.Y
				)
			}):Play()
		end)

		function self.change_visiblity(sObj, visibleState)
			rootGui.Enabled = true
			if visibleState and uiScale then
				uiScale.Scale = 0.04
				q:Create(uiScale, TweenInfo.new(0.34, m.EasingStyle.Quint, m.EasingDirection.Out), {
					Scale = sObj._ui_scale or 1
				}):Play()
			end
			q:Create(container, TweenInfo.new(0.34, m.EasingStyle.Quint, m.EasingDirection.Out), {
				Size = visibleState and j.fromOffset(698, 479) or j.fromOffset(151, 52)
			}):Play()
		end

		function self.load(sObj)
			sObj:get_device()
			if sObj._device == "Mobile" or sObj._device == "Unknown" then
				sObj:get_screen_scale()
				uiScale.Scale = sObj._ui_scale
				conns.ui_scale = c.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
					sObj:get_screen_scale()
					uiScale.Scale = sObj._ui_scale
				end)
			end
			q:Create(container, TweenInfo.new(0.55, m.EasingStyle.Quint, m.EasingDirection.Out), {
				Size = j.fromOffset(698, 479)
			}):Play()
			sObj._ui_loaded = true
		end

		function self.update_tabs(sObj, activeBtn)
			sObj._active_tab_ref = activeBtn
			for _, child in ipairs(tabFrame:GetChildren()) do
				if child.Name == Q("TabBtn") then
					local bar = child:FindFirstChild(Q("TabBar"))
					local lbl = child:FindFirstChildOfClass("TextLabel")
					local ico = child:FindFirstChild(Q("TabIco"))
					if child == activeBtn then
						q:Create(child, TweenInfo.new(0.28, m.EasingStyle.Quint, m.EasingDirection.Out), { BackgroundTransparency = 0.14 }):Play()
						if lbl then q:Create(lbl, TweenInfo.new(0.28), { TextTransparency = 0, TextColor3 = cols.Accent }):Play() end
						if ico then q:Create(ico, TweenInfo.new(0.28), { ImageTransparency = 0, ImageColor3 = cols.Accent }):Play() end
						if bar then
							bar.BackgroundColor3 = cols.Accent
							bar.Size = j.new(0, 3, 0, 22)
							q:Create(bar, TweenInfo.new(0.3, m.EasingStyle.Quint, m.EasingDirection.Out), { BackgroundTransparency = 0 }):Play()
						end
					else
						q:Create(child, TweenInfo.new(0.25, m.EasingStyle.Quint, m.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()
						if lbl then q:Create(lbl, TweenInfo.new(0.25), { TextTransparency = 0.42, TextColor3 = cols.Text }):Play() end
						if ico then q:Create(ico, TweenInfo.new(0.25), { ImageTransparency = 0.5, ImageColor3 = cols.Text }):Play() end
						if bar then
							q:Create(bar, TweenInfo.new(0.22), { BackgroundTransparency = 1, Size = j.new(0, 3, 0, 10) }):Play()
						end
					end
				end
			end
		end

		function self.update_sections(_, leftSec, rightSec)
			for _, sec in ipairs(sectionsFolder:GetChildren()) do
				if sec == leftSec or sec == rightSec then
					sec.Visible = true
					sec.Position = j.new(sec.Position.X.Scale, 10, sec.Position.Y.Scale, sec.Position.Y.Offset)
					q:Create(sec, TweenInfo.new(0.28, m.EasingStyle.Quint, m.EasingDirection.Out), {
						Position = j.new(sec.Position.X.Scale, 0, sec.Position.Y.Scale, sec.Position.Y.Offset)
					}):Play()
				else
					sec.Visible = false
				end
			end
		end

		function self.create_tab(sObj, tabTitle, iconName)
			local tabApi = {}
			local boundsParams = makeInst("GetTextBoundsParams")
			boundsParams.Text = tabTitle
			boundsParams.Font = FONT_GOTHAM_SEMIBOLD
			boundsParams.Size = 13
			boundsParams.Width = 10000
			local bounds = s:GetTextBoundsAsync(boundsParams)

			local isFirst = sObj._active_tab_ref == nil
			local btn = makeInst("TextButton")
			btn.Text = ""
			btn.AutoButtonColor = false
			btn.BackgroundTransparency = 1
			btn.Name = Q("TabBtn")
			btn.Size = j.new(0, 129, 0, 38)
			btn.BorderSizePixel = 0
			btn.BackgroundColor3 = cols.CardDeep
			btn.LayoutOrder = sObj._tab
			sObj._tab += 1
			btn.Parent = tabFrame

			local bCorner = makeInst("UICorner")
			bCorner.CornerRadius = k.new(0, 9)
			bCorner.Parent = btn

			local bar = makeInst("Frame")
			bar.Name = Q("TabBar")
			bar.Size = j.new(0, 3, 0, 20)
			bar.Position = j.new(0, 2, 0.5, 0)
			bar.AnchorPoint = Vector2.new(0, 0.5)
			bar.BackgroundColor3 = cols.Accent
			bar.BackgroundTransparency = 1
			bar.BorderSizePixel = 0
			bar.Parent = btn

			local lbl = makeInst("TextLabel")
			lbl.FontFace = FONT_GOTHAM_SEMIBOLD
			lbl.TextColor3 = cols.Text
			lbl.TextTransparency = 0.38
			lbl.Text = tabTitle
			lbl.Size = j.new(0, bounds.X, 0, 16)
			lbl.AnchorPoint = Vector2.new(0, 0.5)
			lbl.Position = j.new(0.24, 0, 0.5, 0)
			lbl.BackgroundTransparency = 1
			lbl.TextXAlignment = m.TextXAlignment.Left
			lbl.TextSize = 13
			lbl.Parent = btn

			local ico = makeInst("ImageLabel")
			ico.ScaleType = m.ScaleType.Fit
			ico.ImageTransparency = 0.45
			ico.AnchorPoint = Vector2.new(0, 0.5)
			ico.BackgroundTransparency = 1
			ico.Position = j.new(0.1, 0, 0.5, 0)
			ico.Name = Q("TabIco")
			ico.Image = resolveIcon(iconName)
			ico.ImageColor3 = cols.Text
			ico.Size = j.new(0, 13, 0, 13)
			ico.BorderSizePixel = 0
			ico.Parent = btn

			local function makeColumn(xScale)
				local sf = makeInst("ScrollingFrame")
				sf.AutomaticCanvasSize = m.AutomaticSize.XY
				sf.ScrollBarThickness = 3
				sf.ScrollBarImageColor3 = cols.AccentDim
				sf.Size = j.new(0, 243, 0, 360)
				sf.Selectable = false
				sf.ScrollBarImageTransparency = 0.25
				sf.BackgroundTransparency = 1
				sf.Position = j.new(xScale, 0, 0.16, 0)
				sf.BorderSizePixel = 0
				sf.CanvasSize = j.new(0, 0, 0.5, 0)
				sf.Visible = false
				sf.Parent = sectionsFolder

				local lay = makeInst("UIListLayout")
				lay.Padding = k.new(0, 10)
				lay.HorizontalAlignment = m.HorizontalAlignment.Center
				lay.SortOrder = m.SortOrder.LayoutOrder
				lay.Parent = sf

				local pad = makeInst("UIPadding")
				pad.PaddingTop = k.new(0, 1)
				pad.PaddingBottom = k.new(0, 8)
				pad.Parent = sf
				return sf
			end

			local leftCol = makeColumn(0.23)
			local rightCol = makeColumn(0.6)

			if isFirst then
				sObj:update_tabs(btn)
				sObj:update_sections(leftCol, rightCol)
			end

			btn.MouseButton1Click:Connect(function()
				sObj:update_tabs(btn)
				sObj:update_sections(leftCol, rightCol)
			end)

			function tabApi.create_module(_, opts)
				local itemOrder = 0
				local modCtrl = { _state = false, _size = 0, _multiplier = 0 }
				local pinned = false
				local targetCol = (opts.section == "right") and rightCol or leftCol

				local function nextOrder()
					local maxOrd = 0
					for _, child in ipairs(targetCol:GetChildren()) do
						if child:IsA("Frame") and maxOrd < child.LayoutOrder then
							maxOrd = child.LayoutOrder
						end
					end
					return maxOrd + 1
				end

				local modFrame = makeInst("Frame")
				modFrame.ClipsDescendants = true
				modFrame.BorderSizePixel = 0
				modFrame.Name = Q("ModFrame")
				modFrame.Size = j.new(1, -8, 0, 93)
				modFrame.BackgroundColor3 = cols.Background
				modFrame.LayoutOrder = nextOrder()
				modFrame.Parent = targetCol
				local baseOrder = modFrame.LayoutOrder

				local mCorner2 = makeInst("UICorner")
				mCorner2.CornerRadius = k.new(0, 10)
				mCorner2.Parent = modFrame

				local mStroke2 = makeInst("UIStroke")
				mStroke2.Color = cols.Stroke
				mStroke2.Transparency = 0.32
				mStroke2.ApplyStrokeMode = m.ApplyStrokeMode.Border
				mStroke2.Parent = modFrame

				table.insert(lib._all_modules, {
					frame = modFrame,
					title = (opts.title or ""):lower(),
					manager = modCtrl,
					flag = opts.flag
				})

				local headBtn = makeInst("TextButton")
				headBtn.Text = ""
				headBtn.AutoButtonColor = false
				headBtn.BackgroundTransparency = 1
				headBtn.Size = j.new(1, 0, 0, 93)
				headBtn.BorderSizePixel = 0
				headBtn.Parent = modFrame

				local accentBar = makeInst("Frame")
				accentBar.Size = j.new(0, 2, 0, 50)
				accentBar.Position = j.new(0, 2, 0.5, 0)
				accentBar.AnchorPoint = Vector2.new(0, 0.5)
				accentBar.BackgroundColor3 = cols.AccentDim
				accentBar.BorderSizePixel = 0
				accentBar.ZIndex = 3
				accentBar.Parent = headBtn

				local pinBtn = makeInst("ImageButton")
				pinBtn.Size = j.new(0, 13, 0, 13)
				pinBtn.AnchorPoint = Vector2.new(1, 0.5)
				pinBtn.Position = j.new(1, -10, 0.5, -23)
				pinBtn.BackgroundTransparency = 1
				pinBtn.Image = resolveIcon("pin")
				pinBtn.ImageColor3 = cols.SubText
				pinBtn.ImageTransparency = 0.55
				pinBtn.BorderSizePixel = 0
				pinBtn.ZIndex = 5
				pinBtn.Parent = headBtn

				pinBtn.MouseButton1Click:Connect(function()
					pinned = not pinned
					modFrame.LayoutOrder = pinned and -1000 or baseOrder
					q:Create(pinBtn, TweenInfo.new(0.25), {
						ImageColor3 = pinned and cols.Accent or cols.SubText,
						ImageTransparency = pinned and 0.08 or 0.55
					}):Play()
				end)

				local titleLbl = makeInst("TextLabel")
				titleLbl.FontFace = FONT_GOTHAM_BOLD
				titleLbl.TextColor3 = cols.Text
				titleLbl.TextTransparency = 0.06
				titleLbl.Text = opts.title or "Module"
				titleLbl.Size = j.new(0, 205, 0, 14)
				titleLbl.AnchorPoint = Vector2.new(0, 0.5)
				titleLbl.Position = j.new(0.073, 0, 0.24, 0)
				titleLbl.BackgroundTransparency = 1
				titleLbl.TextXAlignment = m.TextXAlignment.Left
				titleLbl.TextSize = 13
				titleLbl.Parent = headBtn

				local descLbl = makeInst("TextLabel")
				descLbl.FontFace = FONT_GOTHAM_REGULAR
				descLbl.TextColor3 = cols.SubText
				descLbl.TextTransparency = 0.1
				descLbl.Text = opts.description or ""
				descLbl.Size = j.new(0, 205, 0, 13)
				descLbl.AnchorPoint = Vector2.new(0, 0.5)
				descLbl.Position = j.new(0.073, 0, 0.42, 0)
				descLbl.BackgroundTransparency = 1
				descLbl.TextXAlignment = m.TextXAlignment.Left
				descLbl.TextSize = 10
				descLbl.Parent = headBtn

				-- Pill Switch
				local pillBg = makeInst("Frame")
				pillBg.Position = j.new(0.82, 0, 0.757, 0)
				pillBg.Size = j.new(0, 26, 0, 13)
				pillBg.BorderSizePixel = 0
				pillBg.BackgroundColor3 = i.fromRGB(8, 7, 9)
				pillBg.BackgroundTransparency = 0.6
				pillBg.Parent = headBtn

				local pCorner2 = makeInst("UICorner")
				pCorner2.CornerRadius = k.new(0, 12)
				pCorner2.Parent = pillBg

				local pStroke2 = makeInst("UIStroke")
				pStroke2.Color = cols.Stroke
				pStroke2.Transparency = 0.25
				pStroke2.Parent = pillBg

				local pillKnob = makeInst("Frame")
				pillKnob.AnchorPoint = Vector2.new(0, 0.5)
				pillKnob.BackgroundTransparency = 0.1
				pillKnob.Position = j.new(0, 2, 0.5, 0)
				pillKnob.Size = j.new(0, 9, 0, 9)
				pillKnob.BorderSizePixel = 0
				pillKnob.BackgroundColor3 = cols.SubText
				pillKnob.Parent = pillBg

				local kCorner = makeInst("UICorner")
				kCorner.CornerRadius = k.new(0, 12)
				kCorner.Parent = pillKnob

				-- Keybind Badge
				local kbBox = makeInst("Frame")
				kbBox.BackgroundTransparency = 0.65
				kbBox.Position = j.new(0.15, 0, 0.73, 0)
				kbBox.Size = j.new(0, 33, 0, 15)
				kbBox.BorderSizePixel = 0
				kbBox.BackgroundColor3 = cols.Accent
				kbBox.Parent = headBtn

				local kbCorner = makeInst("UICorner")
				kbCorner.CornerRadius = k.new(0, 3)
				kbCorner.Parent = kbBox

				local kbLbl = makeInst("TextLabel")
				kbLbl.FontFace = FONT_GOTHAM_SEMIBOLD
				kbLbl.TextColor3 = cols.AccentSoft
				kbLbl.Text = "None"
				kbLbl.AnchorPoint = Vector2.new(0.5, 0.5)
				kbLbl.Size = j.new(0, 25, 0, 13)
				kbLbl.BackgroundTransparency = 1
				kbLbl.TextXAlignment = m.TextXAlignment.Left
				kbLbl.Position = j.new(0.5, 0, 0.5, 0)
				kbLbl.TextSize = 10
				kbLbl.Parent = kbBox

				for _, yPos in ipairs({ 0.62, 1 }) do
					local line = makeInst("Frame")
					line.AnchorPoint = Vector2.new(0.5, 0)
					line.BackgroundTransparency = 0.12
					line.Position = j.new(0.5, 0, yPos, 0)
					line.Size = j.new(0, 241, 0, 1)
					line.BorderSizePixel = 0
					line.BackgroundColor3 = cols.Stroke
					line.Parent = headBtn
				end

				local contentHolder = makeInst("Frame")
				contentHolder.BackgroundTransparency = 1
				contentHolder.Position = j.new(0, 0, 1, 0)
				contentHolder.Size = j.new(1, 0, 0, 8)
				contentHolder.BorderSizePixel = 0
				contentHolder.Parent = modFrame

				local cPad = makeInst("UIPadding")
				cPad.PaddingTop = k.new(0, 8)
				cPad.PaddingBottom = k.new(0, 10)
				cPad.Parent = contentHolder

				local cLayout = makeInst("UIListLayout")
				cLayout.Padding = k.new(0, 6)
				cLayout.HorizontalAlignment = m.HorizontalAlignment.Center
				cLayout.SortOrder = m.SortOrder.LayoutOrder
				cLayout.Parent = contentHolder

				local function refreshHeight()
					if modCtrl._state then
						modFrame.Size = j.new(1, -8, 0, 93 + modCtrl._size + modCtrl._multiplier + 16)
					end
					contentHolder.Size = j.new(1, -8, 0, modCtrl._size + modCtrl._multiplier)
				end

				local notifyEnabled = false
				function modCtrl.change_state(selfMod, stateVal)
					selfMod._state = stateVal
					if stateVal then
						q:Create(modFrame, TweenInfo.new(0.45, m.EasingStyle.Quint, m.EasingDirection.Out), {
							Size = j.new(1, -8, 0, 93 + selfMod._size + selfMod._multiplier + 16)
						}):Play()
						q:Create(pillBg, TweenInfo.new(0.4), { BackgroundColor3 = cols.Accent, BackgroundTransparency = 0.3 }):Play()
						q:Create(pillKnob, TweenInfo.new(0.3), {
							Position = j.new(1, -11, 0.5, 0),
							BackgroundColor3 = cols.Background
						}):Play()
						q:Create(accentBar, TweenInfo.new(0.4), { BackgroundColor3 = cols.Accent, BackgroundTransparency = 0.08 }):Play()
						q:Create(mStroke2, TweenInfo.new(0.4), { Color = cols.Accent, Transparency = 0.68 }):Play()
					else
						q:Create(modFrame, TweenInfo.new(0.45, m.EasingStyle.Quint, m.EasingDirection.Out), {
							Size = j.new(1, -8, 0, 93)
						}):Play()
						q:Create(pillBg, TweenInfo.new(0.4), { BackgroundColor3 = i.fromRGB(8, 7, 9), BackgroundTransparency = 0.6 }):Play()
						q:Create(pillKnob, TweenInfo.new(0.3), {
							Position = j.new(0, 2, 0.5, 0),
							BackgroundColor3 = cols.SubText
						}):Play()
						q:Create(accentBar, TweenInfo.new(0.4), { BackgroundColor3 = cols.AccentDim, BackgroundTransparency = 0.45 }):Play()
						q:Create(mStroke2, TweenInfo.new(0.4), { Color = cols.Stroke, Transparency = 0.32 }):Play()
					end
					lib._config._flags[opts.flag] = selfMod._state
					cfgStore:save(b.GameId, lib._config)
					if type(opts.callback) == "function" then
						opts.callback(selfMod._state)
					end
					if notifyEnabled then
						lib.SendNotification({
							title = opts.title or "Module",
							text = selfMod._state and lang.ModuleEnabled or lang.ModuleDisabled,
							icon = selfMod._state and "check" or "x",
							iconColor = selfMod._state and cols.Accent or cols.Danger,
							duration = 2
						})
					end
				end

				function modCtrl.connect_keybind(selfMod)
					conns:disconnect(opts.flag .. "_keybind")
					if not lib._config._keybinds[opts.flag] then return end
					conns[opts.flag .. "_keybind"] = o.InputBegan:Connect(function(inp, gp)
						if gp or lib._choosing_keybind then return end
						if tostring(inp.KeyCode) == lib._config._keybinds[opts.flag] then
							selfMod:change_state(not selfMod._state)
						end
					end)
				end

				function modCtrl.scale_keybind(_, cleared)
					if lib._config._keybinds[opts.flag] and not cleared then
						local txt = lib._config._keybinds[opts.flag]:gsub("Enum.KeyCode.", "")
						local bp = makeInst("GetTextBoundsParams")
						bp.Text = txt
						bp.Font = FONT_MONTSERRAT_BOLD
						bp.Size = 10
						bp.Width = 10000
						local sz = s:GetTextBoundsAsync(bp)
						kbBox.Size = j.fromOffset(sz.X + 6, 15)
						kbLbl.Size = j.fromOffset(sz.X, 13)
					else
						kbBox.Size = j.fromOffset(31, 15)
						kbLbl.Size = j.fromOffset(25, 13)
					end
				end

				local initState = lib._config._flags[opts.flag]
				if typeof(initState) ~= "boolean" then
					initState = false
					lib._config._flags[opts.flag] = false
				end
				modCtrl._state = initState
				if initState then
					modFrame.Size = j.new(1, -8, 0, 93)
					pillBg.BackgroundColor3 = cols.Accent
					pillBg.BackgroundTransparency = 0.3
					pillKnob.BackgroundColor3 = cols.Background
					pillKnob.Position = j.new(1, -11, 0.5, 0)
					accentBar.BackgroundColor3 = cols.Accent
					accentBar.BackgroundTransparency = 0.08
					mStroke2.Color = cols.Accent
					mStroke2.Transparency = 0.68
				end
				if type(opts.callback) == "function" then
					opts.callback(initState)
				end

				if lib._config._keybinds[opts.flag] then
					kbLbl.Text = lib._config._keybinds[opts.flag]:gsub("Enum.KeyCode.", "")
					modCtrl:connect_keybind()
					modCtrl:scale_keybind()
				end

				conns[opts.flag .. "_input_began"] = headBtn.InputBegan:Connect(function(inp)
					if lib._choosing_keybind or inp.UserInputType ~= m.UserInputType.MouseButton1 then return end
					local pos = inp.Position
					local ap = kbBox.AbsolutePosition
					local as = kbBox.AbsoluteSize
					if pos.X < ap.X or pos.X > ap.X + as.X or pos.Y < ap.Y or pos.Y > ap.Y + as.Y then
						return
					end
					lib.start_keybind_capture(kbBox, function(kc)
						lib._config._keybinds[opts.flag] = tostring(kc)
						cfgStore:save(b.GameId, lib._config)
						modCtrl:connect_keybind()
						modCtrl:scale_keybind()
						kbLbl.Text = kc.Name
					end, function()
						lib._config._keybinds[opts.flag] = nil
						cfgStore:save(b.GameId, lib._config)
						conns:disconnect(opts.flag .. "_keybind")
						modCtrl:scale_keybind(true)
						kbLbl.Text = "None"
					end)
				end)

				headBtn.MouseButton1Click:Connect(function()
					if lib._choosing_keybind then return end
					modCtrl:change_state(not modCtrl._state)
				end)

				function modCtrl.create_slider(selfMod, sOpts)
					itemOrder += 1
					if selfMod._size == 0 then selfMod._size = 11 end
					selfMod._size += 28
					refreshHeight()

					local dec = sOpts.decimals or 0
					local mult = 10 ^ dec
					local function fmt(num)
						return dec == 0 and tostring(math.floor(num)) or string.format("%." .. dec .. "f", num)
					end

					local row = makeInst("TextButton")
					row.Text = ""
					row.AutoButtonColor = false
					row.BackgroundTransparency = 1
					row.Size = j.new(0, 207, 0, 22)
					row.BorderSizePixel = 0
					row.Parent = contentHolder
					row.LayoutOrder = itemOrder

					local sLbl = makeInst("TextLabel")
					sLbl.FontFace = FONT_GOTHAM_SEMIBOLD
					sLbl.TextSize = 11
					sLbl.TextColor3 = cols.Text
					sLbl.TextTransparency = 0.16
					sLbl.Text = sOpts.title
					sLbl.Size = j.new(0, 153, 0, 13)
					sLbl.Position = j.new(0, 0, 0.05, 0)
					sLbl.BackgroundTransparency = 1
					sLbl.TextXAlignment = m.TextXAlignment.Left
					sLbl.Parent = row

					local track = makeInst("Frame")
					track.AnchorPoint = Vector2.new(0.5, 1)
					track.BackgroundTransparency = 0.78
					track.Position = j.new(0.5, 0, 0.95, 0)
					track.Size = j.new(0, 207, 0, 4)
					track.BorderSizePixel = 0
					track.BackgroundColor3 = cols.Stroke
					track.Parent = row

					local tCorner = makeInst("UICorner")
					tCorner.CornerRadius = k.new(0, 12)
					tCorner.Parent = track

					local fill = makeInst("Frame")
					fill.AnchorPoint = Vector2.new(0, 0.5)
					fill.BackgroundTransparency = 0.05
					fill.Position = j.new(0, 0, 0.5, 0)
					fill.Size = j.new(0, 103, 0, 4)
					fill.BorderSizePixel = 0
					fill.BackgroundColor3 = cols.Accent
					fill.Parent = track

					local fCorner = makeInst("UICorner")
					fCorner.CornerRadius = k.new(0, 3)
					fCorner.Parent = fill

					local valLbl = makeInst("TextLabel")
					valLbl.FontFace = FONT_GOTHAM_SEMIBOLD
					valLbl.TextColor3 = i.fromRGB(241, 239, 243)
					valLbl.TextTransparency = 0.2
					valLbl.Text = "0"
					valLbl.Size = j.new(0, 42, 0, 13)
					valLbl.AnchorPoint = Vector2.new(1, 0)
					valLbl.Position = j.new(1, 0, 0, 0)
					valLbl.BackgroundTransparency = 1
					valLbl.TextXAlignment = m.TextXAlignment.Right
					valLbl.TextSize = 10
					valLbl.Parent = row

					local api = {}
					function api.set_percentage(_, rawVal)
						local clamped = math.floor(math.clamp(rawVal, sOpts.minimum_value, sOpts.maximum_value) * mult + 0.5) / mult
						local pct = math.clamp((clamped - sOpts.minimum_value) / (sOpts.maximum_value - sOpts.minimum_value), 0.02, 1) * track.Size.X.Offset
						lib._config._flags[sOpts.flag] = clamped
						valLbl.Text = fmt(clamped)
						q:Create(fill, TweenInfo.new(0.25, m.EasingStyle.Quint, m.EasingDirection.Out), {
							Size = j.fromOffset(pct, track.Size.Y.Offset)
						}):Play()
						if type(sOpts.callback) == "function" then
							sOpts.callback(clamped)
						end
					end

					function api.update(selfSl)
						local ratio = math.clamp((mouse.X - track.AbsolutePosition.X) / track.Size.X.Offset, 0, 1)
						selfSl:set_percentage(sOpts.minimum_value + (sOpts.maximum_value - sOpts.minimum_value) * ratio)
					end

					function api.input(selfSl)
						selfSl:update()
						conns["sl_drag_" .. sOpts.flag] = mouse.Move:Connect(function() selfSl:update() end)
						conns["sl_end_" .. sOpts.flag] = o.InputEnded:Connect(function(inp)
							if inp.UserInputType == m.UserInputType.MouseButton1 or inp.UserInputType == m.UserInputType.Touch then
								conns:disconnect("sl_drag_" .. sOpts.flag)
								conns:disconnect("sl_end_" .. sOpts.flag)
								cfgStore:save(b.GameId, lib._config)
							end
						end)
					end

					if lib:flag_type(sOpts.flag, "number") then
						api:set_percentage(lib._config._flags[sOpts.flag])
					else
						api:set_percentage(sOpts.value)
					end

					row.MouseButton1Down:Connect(function() api:input() end)
					return api
				end

				function modCtrl.create_doubleslider(selfMod, dOpts)
					itemOrder += 1
					if selfMod._size == 0 then selfMod._size = 11 end
					selfMod._size += 28
					refreshHeight()

					local minV, maxV = dOpts.minimum_value, dOpts.maximum_value
					local initLow = (type(dOpts.value) == "table" and dOpts.value[1]) or minV
					local initHigh = (type(dOpts.value) == "table" and dOpts.value[2]) or maxV
					if type(lib._config._flags[dOpts.flag]) == "table" then
						initLow = lib._config._flags[dOpts.flag].L or initLow
						initHigh = lib._config._flags[dOpts.flag].H or initHigh
					end
					initLow, initHigh = math.clamp(initLow, minV, maxV), math.clamp(initHigh, minV, maxV)
					if initHigh < initLow then initLow, initHigh = initHigh, initLow end

					local row = makeInst("TextButton")
					row.Text = ""
					row.AutoButtonColor = false
					row.BackgroundTransparency = 1
					row.Size = j.new(0, 207, 0, 22)
					row.BorderSizePixel = 0
					row.Parent = contentHolder
					row.LayoutOrder = itemOrder

					local dLbl = makeInst("TextLabel")
					dLbl.FontFace = FONT_GOTHAM_SEMIBOLD
					dLbl.TextSize = 11
					dLbl.TextColor3 = cols.Text
					dLbl.TextTransparency = 0.16
					dLbl.Text = dOpts.title
					dLbl.Size = j.new(0, 120, 0, 13)
					dLbl.Position = j.new(0, 0, 0.05, 0)
					dLbl.BackgroundTransparency = 1
					dLbl.TextXAlignment = m.TextXAlignment.Left
					dLbl.Parent = row

					local track = makeInst("Frame")
					track.Active = true
					track.AnchorPoint = Vector2.new(0.5, 1)
					track.BackgroundTransparency = 0.78
					track.Position = j.new(0.5, 0, 0.95, 0)
					track.Size = j.new(0, 207, 0, 4)
					track.BorderSizePixel = 0
					track.BackgroundColor3 = cols.Stroke
					track.Parent = row

					local fill = makeInst("Frame")
					fill.AnchorPoint = Vector2.new(0, 0.5)
					fill.BackgroundTransparency = 0.05
					fill.BorderSizePixel = 0
					fill.BackgroundColor3 = cols.Accent
					fill.Parent = track

					local kLow = makeInst("Frame")
					kLow.Active = true
					kLow.AnchorPoint = Vector2.new(0.5, 0.5)
					kLow.Size = j.new(0, 7, 0, 7)
					kLow.BorderSizePixel = 0
					kLow.BackgroundColor3 = cols.AccentSoft
					kLow.ZIndex = 2
					kLow.Parent = track

					local kHigh = makeInst("Frame")
					kHigh.Active = true
					kHigh.AnchorPoint = Vector2.new(0.5, 0.5)
					kHigh.Size = j.new(0, 7, 0, 7)
					kHigh.BorderSizePixel = 0
					kHigh.BackgroundColor3 = cols.AccentSoft
					kHigh.ZIndex = 2
					kHigh.Parent = track

					local rLbl = makeInst("TextLabel")
					rLbl.FontFace = FONT_GOTHAM_SEMIBOLD
					rLbl.TextColor3 = cols.Text
					rLbl.TextTransparency = 0.2
					rLbl.Text = "0 - 0"
					rLbl.Size = j.new(0, 80, 0, 13)
					rLbl.AnchorPoint = Vector2.new(1, 0)
					rLbl.Position = j.new(1, 0, 0, 0)
					rLbl.BackgroundTransparency = 1
					rLbl.TextXAlignment = m.TextXAlignment.Right
					rLbl.TextSize = 9
					rLbl.Parent = row

					local activeThumb = nil
					local api = {}
					function api.set_range(_, vLow, vHigh, skipSave)
						vLow = math.floor(math.clamp(vLow, minV, maxV) + 0.5)
						vHigh = math.floor(math.clamp(vHigh, minV, maxV) + 0.5)
						if vHigh < vLow then vLow, vHigh = vHigh, vLow end
						lib._config._flags[dOpts.flag] = { L = vLow, H = vHigh }
						rLbl.Text = tostring(vLow) .. " - " .. tostring(vHigh)
						local p1 = (vLow - minV) / (maxV - minV)
						local p2 = (vHigh - minV) / (maxV - minV)
						fill.Position = j.new(p1, 0, 0.5, 0)
						fill.Size = j.new(math.max(p2 - p1, 0.02), 0, 1, 0)
						kLow.Position = j.new(p1, 0, 0.5, 0)
						kHigh.Position = j.new(p2, 0, 0.5, 0)
						if type(dOpts.callback) == "function" then
							dOpts.callback(vLow, vHigh)
						end
						if not skipSave then cfgStore:save(b.GameId, lib._config) end
					end

					function api.update_from_mouse(selfDs)
						local cur = lib._config._flags[dOpts.flag]
						if not cur or not activeThumb then return end
						local val = minV + (maxV - minV) * math.clamp((mouse.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
						if activeThumb == "low" then
							selfDs:set_range(math.min(val, cur.H), cur.H, true)
						else
							selfDs:set_range(cur.L, math.max(val, cur.L), true)
						end
					end

					api:set_range(initLow, initHigh, true)

					local function beginDrag(which)
						conns:disconnect("dsl_drag_" .. dOpts.flag)
						conns:disconnect("dsl_end_" .. dOpts.flag)
						activeThumb = which
						api:update_from_mouse()
						conns["dsl_drag_" .. dOpts.flag] = mouse.Move:Connect(function() api:update_from_mouse() end)
						conns["dsl_end_" .. dOpts.flag] = o.InputEnded:Connect(function(inp)
							if inp.UserInputType == m.UserInputType.MouseButton1 or inp.UserInputType == m.UserInputType.Touch then
								conns:disconnect("dsl_drag_" .. dOpts.flag)
								conns:disconnect("dsl_end_" .. dOpts.flag)
								activeThumb = nil
								cfgStore:save(b.GameId, lib._config)
							end
						end)
					end

					kLow.InputBegan:Connect(function(inp)
						if inp.UserInputType == m.UserInputType.MouseButton1 or inp.UserInputType == m.UserInputType.Touch then beginDrag("low") end
					end)
					kHigh.InputBegan:Connect(function(inp)
						if inp.UserInputType == m.UserInputType.MouseButton1 or inp.UserInputType == m.UserInputType.Touch then beginDrag("high") end
					end)
					return api
				end

				function modCtrl.create_dropdown(selfMod, ddOpts)
					ddOpts = ddOpts or {}
					ddOpts.options = type(ddOpts.options) == "table" and ddOpts.options or {}
					itemOrder += 1
					if selfMod._size == 0 then selfMod._size = 11 end
					selfMod._size += 45
					refreshHeight()

					local dd = { _state = false, _size = 0 }
					local unfoldedHeight = 0

					local btn = makeInst("TextButton")
					btn.Text = ""
					btn.AutoButtonColor = false
					btn.BackgroundTransparency = 1
					btn.Size = j.new(0, 207, 0, 39)
					btn.BorderSizePixel = 0
					btn.Parent = contentHolder
					btn.LayoutOrder = itemOrder

					local lbl = makeInst("TextLabel")
					lbl.FontFace = FONT_GOTHAM_SEMIBOLD
					lbl.TextSize = 11
					lbl.TextColor3 = cols.Text
					lbl.TextTransparency = 0.16
					lbl.Text = ddOpts.title or "Dropdown"
					lbl.Size = j.new(0, 207, 0, 13)
					lbl.BackgroundTransparency = 1
					lbl.TextXAlignment = m.TextXAlignment.Left
					lbl.Parent = btn

					local box = makeInst("Frame")
					box.ClipsDescendants = true
					box.AnchorPoint = Vector2.new(0.5, 0)
					box.BackgroundTransparency = 0.9
					box.Position = j.new(0.5, 0, 1.2, 0)
					box.Size = j.new(0, 207, 0, 22)
					box.BorderSizePixel = 0
					box.BackgroundColor3 = cols.Accent
					box.Parent = lbl

					local bCorner = makeInst("UICorner")
					bCorner.CornerRadius = k.new(0, 6)
					bCorner.Parent = box

					local bStroke = makeInst("UIStroke")
					bStroke.Color = cols.StrokeHot
					bStroke.Transparency = 0.42
					bStroke.Parent = box

					local curLbl = makeInst("TextLabel")
					curLbl.FontFace = FONT_GOTHAM_SEMIBOLD
					curLbl.TextColor3 = cols.Text
					curLbl.TextTransparency = 0.1
					curLbl.Text = tostring(ddOpts.value or ddOpts.options[1] or "None")
					curLbl.Size = j.new(0, 161, 0, 13)
					curLbl.AnchorPoint = Vector2.new(0, 0.5)
					curLbl.Position = j.new(0.05, 0, 0, 11)
					curLbl.BackgroundTransparency = 1
					curLbl.TextXAlignment = m.TextXAlignment.Left
					curLbl.TextSize = 10
					curLbl.Parent = box

					local arrow = makeInst("TextLabel")
					arrow.Text = "⇅"
					arrow.FontFace = FONT_GOTHAM_SEMIBOLD
					arrow.TextSize = 10
					arrow.TextColor3 = cols.Accent
					arrow.BackgroundTransparency = 1
					arrow.Size = j.new(0, 10, 0, 10)
					arrow.Position = j.new(0.91, 0, 0, 11)
					arrow.AnchorPoint = Vector2.new(0, 0.5)
					arrow.Parent = box

					local listFrame = makeInst("ScrollingFrame")
					listFrame.Active = true
					listFrame.ScrollBarThickness = 3
					listFrame.ScrollBarImageColor3 = cols.AccentDim
					listFrame.Size = j.new(0, 207, 0, 0)
					listFrame.BackgroundTransparency = 1
					listFrame.Position = j.new(0, 0, 0, 22)
					listFrame.BorderSizePixel = 0
					listFrame.CanvasSize = j.new(0, 0, 0, 0)
					listFrame.Parent = box

					local lLayout = makeInst("UIListLayout")
					lLayout.SortOrder = m.SortOrder.LayoutOrder
					lLayout.Parent = listFrame

					local lPad = makeInst("UIPadding")
					lPad.PaddingLeft = k.new(0, 8)
					lPad.Parent = listFrame

					local optButtons = {}
					local function syncColors()
						for optVal, optBtn in pairs(optButtons) do
							local sel = optVal == curLbl.Text
							optBtn.TextColor3 = sel and cols.AccentSoft or cols.Text
							optBtn.TextTransparency = sel and 0.1 or 0.6
						end
					end

					function dd.update(_, chosen)
						curLbl.Text = tostring(chosen)
						syncColors()
						lib._config._flags[ddOpts.flag] = chosen
						cfgStore:save(b.GameId, lib._config)
						if type(ddOpts.callback) == "function" then
							ddOpts.callback(chosen)
						end
					end

					function dd.unfold_settings(selfDd)
						selfDd._state = not selfDd._state
						local extra = selfDd._size
						if selfDd._state then
							selfMod._multiplier += extra
							unfoldedHeight = extra
						else
							selfMod._multiplier -= extra
							unfoldedHeight = 0
						end
						q:Create(modFrame, TweenInfo.new(0.35, m.EasingStyle.Quint, m.EasingDirection.Out), {
							Size = j.new(1, -8, 0, 93 + selfMod._size + selfMod._multiplier + 16)
						}):Play()
						q:Create(contentHolder, TweenInfo.new(0.35, m.EasingStyle.Quint, m.EasingDirection.Out), {
							Size = j.new(1, -8, 0, selfMod._size + selfMod._multiplier)
						}):Play()
						q:Create(btn, TweenInfo.new(0.35, m.EasingStyle.Quint, m.EasingDirection.Out), {
							Size = j.fromOffset(207, selfDd._state and (39 + extra) or 39)
						}):Play()
						q:Create(box, TweenInfo.new(0.35, m.EasingStyle.Quint, m.EasingDirection.Out), {
							Size = j.fromOffset(207, selfDd._state and (22 + extra) or 22)
						}):Play()
						q:Create(arrow, TweenInfo.new(0.35), { Rotation = selfDd._state and 180 or 0 }):Play()
					end

					local maxShow = math.min(#ddOpts.options, 5)
					for idx, optVal in ipairs(ddOpts.options) do
						local ob = makeInst("TextButton")
						ob.FontFace = FONT_GOTHAM_SEMIBOLD
						ob.TextSize = 10
						ob.Size = j.new(0, 186, 0, 16)
						ob.TextColor3 = cols.Text
						ob.TextTransparency = 0.6
						ob.Text = tostring(optVal)
						ob.AutoButtonColor = false
						ob.BackgroundTransparency = 1
						ob.TextXAlignment = m.TextXAlignment.Left
						ob.BorderSizePixel = 0
						ob.Parent = listFrame
						optButtons[tostring(optVal)] = ob

						ob.MouseButton1Click:Connect(function()
							dd:update(optVal)
							dd:unfold_settings()
						end)

						if idx <= maxShow then
							dd._size += 16
						end
					end
					listFrame.Size = j.fromOffset(207, dd._size)
					listFrame.CanvasSize = j.fromOffset(0, #ddOpts.options * 16)

					local savedOpt = lib._config._flags[ddOpts.flag]
					if type(savedOpt) == "string" and optButtons[savedOpt] then
						dd:update(savedOpt)
					elseif ddOpts.value then
						dd:update(ddOpts.value)
					elseif ddOpts.options[1] then
						dd:update(ddOpts.options[1])
					end

					btn.MouseButton1Click:Connect(function()
						dd:unfold_settings()
					end)
					return dd
				end

				function modCtrl.create_checkbox(selfMod, cbOpts)
					itemOrder += 1
					if selfMod._size == 0 then selfMod._size = 11 end
					selfMod._size += 21
					refreshHeight()

					local cb = { _state = false }
					local row = makeInst("TextButton")
					row.Text = ""
					row.AutoButtonColor = false
					row.BackgroundTransparency = 1
					row.Size = j.new(0, 207, 0, 15)
					row.BorderSizePixel = 0
					row.Parent = contentHolder
					row.LayoutOrder = itemOrder

					local lbl = makeInst("TextLabel")
					lbl.FontFace = FONT_GOTHAM_SEMIBOLD
					lbl.TextSize = 11
					lbl.TextColor3 = cols.Text
					lbl.TextTransparency = 0.16
					lbl.Text = cbOpts.title or ""
					lbl.Size = j.new(0, 175, 0, 13)
					lbl.AnchorPoint = Vector2.new(0, 0.5)
					lbl.Position = j.new(0, 0, 0.5, 0)
					lbl.BackgroundTransparency = 1
					lbl.TextXAlignment = m.TextXAlignment.Left
					lbl.Parent = row

					local box = makeInst("Frame")
					box.AnchorPoint = Vector2.new(1, 0.5)
					box.BackgroundTransparency = 0.86
					box.Position = j.new(1, 0, 0.5, 0)
					box.Size = j.new(0, 15, 0, 15)
					box.BorderSizePixel = 0
					box.BackgroundColor3 = cols.Accent
					box.Parent = row

					local bCorner = makeInst("UICorner")
					bCorner.CornerRadius = k.new(0, 4)
					bCorner.Parent = box

					local bStroke = makeInst("UIStroke")
					bStroke.Color = cols.StrokeHot
					bStroke.Transparency = 0.3
					bStroke.Parent = box

					local inner = makeInst("Frame")
					inner.AnchorPoint = Vector2.new(0.5, 0.5)
					inner.BackgroundTransparency = 0.08
					inner.Position = j.new(0.5, 0, 0.5, 0)
					inner.Size = j.fromOffset(0, 0)
					inner.BorderSizePixel = 0
					inner.BackgroundColor3 = cols.Accent
					inner.Parent = box

					function cb.change_state(selfCb, st)
						selfCb._state = st
						q:Create(box, TweenInfo.new(0.3), { BackgroundTransparency = st and 0.62 or 0.86 }):Play()
						q:Create(inner, TweenInfo.new(0.3), { Size = st and j.fromOffset(9, 9) or j.fromOffset(0, 0) }):Play()
						lib._config._flags[cbOpts.flag] = selfCb._state
						cfgStore:save(b.GameId, lib._config)
						if type(cbOpts.callback) == "function" then
							cbOpts.callback(selfCb._state)
						end
					end

					if lib:flag_type(cbOpts.flag, "boolean") then
						cb:change_state(lib._config._flags[cbOpts.flag])
					elseif cbOpts.value ~= nil then
						cb:change_state(cbOpts.value)
					end

					row.MouseButton1Click:Connect(function()
						cb:change_state(not cb._state)
					end)
					return cb
				end

				return modCtrl
			end

			return tabApi
		end

		task.defer(function()
			self:get_device()
		end)

		conns.library_visibility = o.InputBegan:Connect(function(inp, gp)
			if gp or lib._choosing_keybind then return end
			if inp.KeyCode == m.KeyCode.LeftControl then
				self._ui_open = not self._ui_open
				self:change_visiblity(self._ui_open)
			end
		end)

		toggleBtn.MouseButton1Click:Connect(function()
			self._ui_open = not self._ui_open
			self:change_visiblity(self._ui_open)
		end)

		return self
	end

	return lib
end)()

-- =========================
-- PlaintextCore (Auto Parry & Detections)
-- =========================
local PlaintextCore = {
	[45] = function(f)
		return function()
			local p = f[1]
			return function()
				local ab = p.services_.players_.LocalPlayer.PlayerGui.Hotbar.Ability
				if ab.Vector.Image == "rbxassetid://14852765927" then
					p.ability_.infinity_ = ab.Duration.Visible == true
				else
					p.ability_.infinity_ = false
				end
			end
		end
	end,
	[26] = function(f)
		return function()
			local p = f[1]
			return function()
				local ball = p.get_ball_actual()
				if ball and ball:FindFirstChild("zoomies") then
					local dist = p.services_.players_.LocalPlayer:DistanceFromCharacter(ball.CFrame.Position)
					local spamDist = 17 + ball.zoomies.VectorVelocity.Magnitude / 250 * p.auto_spam_.multiplier_spam_ - math.min(dist / 2000)
					if dist <= spamDist and p.local_normal_.parries_ > p.auto_spam_.parries_spam_ then
						p.parry_function_()
					end
				end
			end
		end
	end,
	[103] = function(f)
		return function()
			local p = f[1]
			return function()
				local ab = p.services_.players_.LocalPlayer.PlayerGui.Hotbar.Ability
				if ab.Red.Visible then
					p.ability_.auto_ability_ = false
				elseif table.find({ "rbxassetid://18472377817", "rbxassetid://15572578968", "rbxassetid://14521129740", "rbxassetid://14722857062" }, ab.Vector.Image) then
					p.ability_.auto_ability_ = (ab.UIGradient.Offset == Vector2.new(0, 0.5))
				else
					p.ability_.auto_ability_ = false
				end
			end
		end
	end,
	[3] = function(f)
		return function()
			local p = f[1]
			return function()
				local alive = p.services_.alive_
				local dead = p.services_.dead_
				local myName = p.services_.name_
				local ball = p.get_ball_actual()
				local char = alive and alive:FindFirstChild(myName)
				if not char then
					ball = p.get_ball_lobby()
					char = dead and dead:FindFirstChild(myName)
				end
				if ball then
					if char and char:FindFirstChild("Highlight") and not p.tigger_bot_ap__ then
						local dist = p.services_.players_.LocalPlayer:DistanceFromCharacter(ball.CFrame.Position)
						local spd = ball:FindFirstChild("zoomies") and ball.zoomies.VectorVelocity.Magnitude or 0
						local reach = p.get_ping_() / 10 + math.max(
							spd / (2.4 + math.min(math.max(spd - 2.4, 0), 650) * 0.002 * p.auto_parry_.accuracy_),
							2.4
						)
						if p.ability_.time_hole_ or p.ability_.infinity_ or p.ability_.forcefield_ or p.ability_.slash_of_fury_ or p.ability_.death_slash_ then
							return
						end
						if dist <= reach and not p.get_curve_actual(ball) and not p.auto_parry_.parried_ then
							if p.cooldown_protection_ then
								local ok, yOff = pcall(function()
									return p.services_.players_.LocalPlayer.PlayerGui.Hotbar.Block.UIGradient.Offset.Y
								end)
								if ok and yOff < 0.4 then
									p.parry_ability_cframe()
									return
								end
							end
							p.auto_parry_.parried_ = true
							if p.ability_.auto_ability_ then
								p.parry_ability_cframe()
							else
								p.parry_function_()
							end
						end
					end
					local t0 = tick()
					while true do
						p.services_.run_service_.PreSimulation:Wait()
						if tick() - t0 >= 0.7 or not p.auto_parry_.parried_ then
							break
						end
					end
					p.auto_parry_.parried_ = false
				end
			end
		end
	end,
	[6] = function(f)
		return function()
			local p = f[1]
			return function()
				local ab = p.services_.players_.LocalPlayer.PlayerGui.Hotbar.Ability
				if ab.Vector.Image == "rbxassetid://16125258147" then
					p.ability_.time_hole_ = ab.Duration.Visible == true
				else
					p.ability_.time_hole_ = false
				end
			end
		end
	end,
	[110] = function(f)
		return function()
			local p = f[1]
			return function()
				local ab = p.services_.players_.LocalPlayer.PlayerGui.Hotbar.Ability
				if ab.Vector.Image == "rbxassetid://18259309193" then
					if ab.Duration.Visible then
						p.ability_.slash_of_fury_ = true
						if not p.slash_of_fury_.only_detection_ and p.services_.balls_ then
							for _, desc in ipairs(p.services_.balls_:GetDescendants()) do
								if desc.Name == "ComboCounter" and desc:FindFirstChild("TextLabel") then
									local cnt = tonumber(desc.TextLabel.Text)
									if cnt and cnt < p.slash_of_fury_.combo_counter_ and cnt ~= p.slash_of_fury_.slashes_ then
										if tick() - p.slash_of_fury_.time_slash_ >= p.slash_of_fury_.speed_time_ then
											p.parry_function_()
											p.slash_of_fury_.time_slash_ = tick()
											p.slash_of_fury_.slashes_ = cnt
										end
									end
								end
							end
						end
					else
						p.slash_of_fury_.time_slash_ = 0
						p.ability_.slash_of_fury_ = false
					end
				else
					p.ability_.slash_of_fury_ = false
				end
			end
		end
	end,
	[49] = function(f)
		return function()
			local p = f[1]
			return function()
				local alive = p.services_.alive_
				local dead = p.services_.dead_
				local myName = p.services_.name_
				local ball = p.get_ball_actual()
				local char = alive and alive:FindFirstChild(myName)
				if not char then
					ball = p.get_ball_lobby()
					char = dead and dead:FindFirstChild(myName)
				end
				if ball and char and char:FindFirstChild("Highlight") then
					if p.ability_.time_hole_ or p.ability_.infinity_ or p.ability_.forcefield_ or p.ability_.slash_of_fury_ or p.ability_.death_slash_ then
						return
					end
					local curved = p.get_curve_actual(ball)
					local allow = curved and p.tigger_bot_ap_.anti_curve_ or (not curved)
					if allow and not p.tigger_bot_ap_.parried_tigger_ then
						p.tigger_bot_ap_.parried_tigger_ = true
						if p.ability_.auto_ability_ then
							p.parry_ability_cframe()
						else
							p.parry_function_()
						end
					end
					local t0 = tick()
					while true do
						p.services_.run_service_.PreSimulation:Wait()
						if tick() - t0 >= 0.7 or not p.tigger_bot_ap_.parried_tigger_ then
							break
						end
					end
					p.tigger_bot_ap_.parried_tigger_ = false
				end
			end
		end
	end,
	[11] = function(f)
		return function()
			local p = f[1]
			return function()
				local pg = p.services_.players_.LocalPlayer:FindFirstChild("PlayerGui")
				local dsGui = pg and pg:FindFirstChild("DeathSlashTimer")
				if p.death_slash_.enabled_ and dsGui and dsGui:FindFirstChild("Frame") and dsGui.Frame.Visible then
					if tick() - p.death_slash_.last_death_ >= p.death_slash_.parries_ and not p.death_slash_.parried_ then
						p.death_slash_.parried_ = true
						if typeof(hookmetamethod) == "function" and p.death_slash_.remote_ then
							local c = p.get_curve_type()
							p.death_slash_.remote_:FireServer(false, c[1], c[2], c[3])
						else
							local keyTxt = p.services_.players_.LocalPlayer.PlayerGui.Hotbar.Ability.HotkeyFrame.Q.Text
							local kc = Enum.KeyCode[keyTxt] or Enum.KeyCode.Q
							p.services_.input_manager:SendKeyEvent(true, kc, false, game)
							p.services_.input_manager:SendKeyEvent(false, kc, false, game)
						end
					end
				else
					p.death_slash_.last_death_ = tick()
					p.death_slash_.parried_ = false
				end
			end
		end
	end,
	[40] = function(f)
		return function()
			local p = f[1]
			return function()
				local ab = p.services_.players_.LocalPlayer.PlayerGui.Hotbar.Ability
				if ab.Vector.Image == "rbxassetid://14521165734" then
					p.ability_.forcefield_ = ab.Duration.Visible == true
				else
					p.ability_.forcefield_ = false
				end
			end
		end
	end,
}

-- =========================
-- Runtime State & Auto Parry Engine
-- =========================
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local VIM = game:GetService("VirtualInputManager")
local lp = Players.LocalPlayer

local p = {
	services_ = {
		players_ = Players,
		run_service_ = RunService,
		user_input_service_ = UIS,
		input_manager = VIM,
		balls_ = workspace:FindFirstChild("Balls"),
		alive_ = workspace:FindFirstChild("Alive"),
		dead_ = workspace:FindFirstChild("Dead"),
		name_ = lp and lp.Name or "",
	},
	ability_ = {
		auto_ability_ = false,
		death_slash_ = false,
		forcefield_ = false,
		infinity_ = false,
		slash_of_fury_ = false,
		time_hole_ = false,
	},
	auto_parry_ = {
		enabled_ = false,
		parried_ = false,
		accuracy_ = 0.65 + 99 * 0.003535353535353535,
		curve_type_ = "Camera  [ LEGIT ]",
		type_parry_ = "RemoteEvent  [ BEST ]",
		random_parry_accuracy = false,
		random_min_ = 50,
		random_max_ = 100,
	},
	auto_spam_ = {
		enabled_ = false,
		multiplier_spam_ = 3,
		parries_spam_ = 3,
	},
	tigger_bot_ap_ = {
		enabled_ = false,
		anti_curve_ = false,
		parried_tigger_ = false,
		delay_ = 0.1,
	},
	tigger_bot_ap__ = false,
	manual_spam_ = false,
	cooldown_protection_ = false,
	local_normal_ = {
		parries_ = 0,
	},
	death_slash_ = {
		enabled_ = false,
		only_detection_ = false,
		last_death_ = 0,
		parried_ = false,
		parries_ = 0.25,
		remote_ = nil,
	},
	slash_of_fury_ = {
		enabled_ = false,
		only_detection_ = false,
		combo_counter_ = 36,
		slashes_ = 0,
		speed_time_ = 0.25,
		time_slash_ = 0,
	},
	auto_ability_ = {
		enabled_ = false,
	},
	infinity_enabled_ = false,
	time_hole_enabled_ = false,
	forcefield_enabled_ = false,
	parry_remotes_ = {},
	device_spoof_ = {
		enabled_ = false,
		mode_ = "PC", -- "PC", "Mobile", "Console"
	},
}

-- Device Spoof Hook (Infinity style)
do
	local envTable = getgenv()
	if not envTable.InfinityDeviceSpoofHooked and typeof(hookmetamethod) == "function" then
		envTable.InfinityDeviceSpoofHooked = true
		local oldNamecall
		oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
			if not checkcaller() and p.device_spoof_.enabled_ then
				local method = getnamecallmethod()
				local mode = p.device_spoof_.mode_
				if self == UIS and method == "GetPlatform" then
					if mode == "Mobile" then return Enum.Platform.Android end
					if mode == "Console" then return Enum.Platform.XBoxOne end
					return Enum.Platform.Windows
				elseif self == GuiService and method == "IsTenFootInterface" then
					return mode == "Console"
				end
			end
			return oldNamecall(self, ...)
		end)

		local oldIndex
		oldIndex = hookmetamethod(game, "__index", function(self, key)
			if not checkcaller() and p.device_spoof_.enabled_ then
				local mode = p.device_spoof_.mode_
				if self == UIS then
					if key == "TouchEnabled" then return mode == "Mobile" end
					if key == "KeyboardEnabled" then return mode == "PC" end
					if key == "MouseEnabled" then return mode == "PC" end
					if key == "GamepadEnabled" then return mode == "Console" end
				elseif self == GuiService and key == "TenFootInterface" then
					return mode == "Console"
				end
			end
			return oldIndex(self, key)
		end)
	end
end

function p.get_ball_actual()
	local f = p.services_.balls_ or workspace:FindFirstChild("Balls")
	p.services_.balls_ = f
	if not f then return nil end
	for _, b in ipairs(f:GetChildren()) do
		if b:GetAttribute("realBall") then return b end
	end
	return f:GetChildren()[1]
end

function p.get_ball_lobby()
	local f = workspace:FindFirstChild("TrainingBalls")
	if not f then return nil end
	for _, b in ipairs(f:GetChildren()) do
		if b:GetAttribute("realBall") then return b end
	end
	return f:GetChildren()[1]
end

function p.get_ping_()
	local ok, v = pcall(function()
		return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	return ok and tonumber(v) or 40
end

function p.get_curve_actual(b)
	if not b or not b:FindFirstChild("zoomies") then return false end
	local hrp = lp and lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
	if not hrp then return false end
	local vel = b.zoomies.VectorVelocity
	if vel.Magnitude < 10 then return false end
	local diff = hrp.Position - b.CFrame.Position
	if diff.Magnitude <= 22 then return false end
	return vel.Unit:Dot(diff.Unit) < 0
end

function p.get_curve_type()
	local cam = workspace.CurrentCamera
	local cf = cam and cam.CFrame or CFrame.new()
	local mMode = p.auto_parry_.curve_type_
	if mMode == "Backwards  [ BLATANT ]" then
		cf = cf * CFrame.Angles(0, math.pi, 0)
	elseif mMode == "High  [ BLATANT ]" then
		cf = cf * CFrame.Angles(math.rad(65), 0, 0)
	elseif mMode == "Down  [ BLATANT ]" then
		cf = cf * CFrame.Angles(math.rad(-65), 0, 0)
	elseif mMode == "Left  [ BLATANT ]" then
		cf = cf * CFrame.Angles(0, math.rad(75), 0)
	elseif mMode == "Right  [ BLATANT ]" then
		cf = cf * CFrame.Angles(0, math.rad(-75), 0)
	elseif mMode == "Random  [ BLATANT ]" then
		cf = cf * CFrame.Angles(math.rad(math.random(-60, 60)), math.rad(math.random(-180, 180)), 0)
	end
	local ml = UIS:GetMouseLocation()
	return { cf, {}, { ml.X, ml.Y } }
end

function p.parry_function_()
	p.local_normal_.parries_ += 1
	if p.auto_parry_.random_parry_accuracy then
		local rVal = math.random(p.auto_parry_.random_min_, p.auto_parry_.random_max_)
		p.auto_parry_.accuracy_ = 0.65 + (math.clamp(rVal, 1, 100) - 1) * 0.003535353535353535
	end
	if p.auto_parry_.type_parry_ == "RemoteEvent  [ BEST ]" and p.parry_remotes_.remote_ then
		local c = p.get_curve_type()
		pcall(function()
			p.parry_remotes_.remote_:FireServer(0.5, c[1], c[2], c[3], false)
		end)
		return
	end
	pcall(function()
		local kCode = Enum.KeyCode.F
		local ok, txt = pcall(function()
			return lp.PlayerGui.Hotbar.Block.HotkeyFrame.F.Text
		end)
		if ok and type(txt) == "string" and Enum.KeyCode[txt] then
			kCode = Enum.KeyCode[txt]
		end
		VIM:SendKeyEvent(true, kCode, false, game)
		VIM:SendKeyEvent(false, kCode, false, game)
	end)
end

function p.parry_ability_cframe()
	pcall(function()
		VIM:SendKeyEvent(true, Enum.KeyCode.Q, false, game)
		VIM:SendKeyEvent(false, Enum.KeyCode.Q, false, game)
	end)
end

local box = { p }
local f_ap = PlaintextCore[3]()(box, box, box)
local f_tb = PlaintextCore[49]()(box, box)
local f_as = PlaintextCore[26]()(box, box)
local f_ds = PlaintextCore[11]()(box, box, box)
local f_sof = PlaintextCore[110]()(box, box, box)
local f_aa = PlaintextCore[103]()(box, box, box)
local f_inf = PlaintextCore[45]()(box, box, box)
local f_th = PlaintextCore[6]()(box, box)
local f_ff = PlaintextCore[40]()(box, box, box, box)

-- =========================
-- UI (Auto Parry + Device Spoof Only)
-- =========================
local ui = UILibrary.new()
local combat = ui:create_tab("Auto Parry", "swords")
local detect = ui:create_tab("Detections & Spoof", "shield")

local ap_mod = combat:create_module({
	title = "Auto Parry [ BALL ]",
	flag = "auto_parry_",
	description = "blocks all the balls.",
	section = "left",
	callback = function(v) p.auto_parry_.enabled_ = v end,
})

ap_mod:create_dropdown({
	title = "Curve Type  [ BALL ]",
	flag = "curve_type_",
	options = {
		"Camera  [ LEGIT ]", "LocalPlayer  [ LEGIT ]", "Normal  [ LEGIT ]",
		"Random  [ BLATANT ]", "Backwards  [ BLATANT ]", "High  [ BLATANT ]",
		"Down  [ BLATANT ]", "Left  [ BLATANT ]", "Right  [ BLATANT ]", "Speed  [ BLATANT ]",
	},
	value = "Camera  [ LEGIT ]",
	callback = function(v) p.auto_parry_.curve_type_ = v end,
})

ap_mod:create_dropdown({
	title = "Parry",
	flag = "type_parry_",
	options = { "RemoteEvent  [ BEST ]", "SendKeyEvent  [ LEGIT ]" },
	value = "RemoteEvent  [ BEST ]",
	callback = function(v) p.auto_parry_.type_parry_ = v end,
})

ap_mod:create_slider({
	title = "Parry Accuracy [ PARRY ]",
	flag = "accuracy_",
	minimum_value = 1,
	maximum_value = 100,
	value = 100,
	decimals = 0,
	callback = function(v)
		p.auto_parry_.accuracy_ = 0.65 + (math.clamp(v, 1, 100) - 1) * 0.003535353535353535
	end,
})

ap_mod:create_checkbox({
	title = "Random Parry Accuracy",
	flag = "random_parry_accuracy",
	value = false,
	callback = function(v) p.auto_parry_.random_parry_accuracy = v end,
})

ap_mod:create_doubleslider({
	title = "Parry Accuracy [ RANDOM ]",
	flag = "random_parry_accuracy_range",
	minimum_value = 0,
	maximum_value = 100,
	value = { 50, 100 },
	callback = function(aMin, bMax)
		p.auto_parry_.random_min_ = aMin
		p.auto_parry_.random_max_ = bMax
	end,
})

local as_mod = combat:create_module({
	title = "Auto Spam [ BALL ]",
	flag = "auto_spam_",
	description = "spams parries.",
	section = "right",
	callback = function(v) p.auto_spam_.enabled_ = v end,
})

as_mod:create_slider({
	title = "Parries Threshold [ PARRY ]",
	flag = "parries_spam_",
	minimum_value = 1,
	maximum_value = 10,
	value = 3,
	decimals = 0,
	callback = function(v) p.auto_spam_.parries_spam_ = v end,
})

as_mod:create_slider({
	title = "Multiplier Distance [ BALL ]",
	flag = "multiplier_spam_",
	minimum_value = 1,
	maximum_value = 10,
	value = 3,
	decimals = 1,
	callback = function(v) p.auto_spam_.multiplier_spam_ = v end,
})

local tb_mod = combat:create_module({
	title = "Tigger Bot [ BALL ]",
	flag = "tigger_bot_module_",
	description = "blocks all the balls.",
	section = "left",
	callback = function(v)
		p.tigger_bot_ap_.enabled_ = v
		p.tigger_bot_ap__ = v
	end,
})

tb_mod:create_slider({
	title = "Tigger Delay [ PARRY ]",
	flag = "tigger_delay_",
	minimum_value = 0,
	maximum_value = 1,
	value = 0.1,
	decimals = 2,
	callback = function(v) p.tigger_bot_ap_.delay_ = v end,
})

tb_mod:create_checkbox({
	title = "Disable Anti Curve [ TIGGER ]",
	flag = "anti_curve_",
	value = false,
	callback = function(v) p.tigger_bot_ap_.anti_curve_ = v end,
})

combat:create_module({
	title = "Manual Spam [ PARRY ]",
	flag = "manual_spam_",
	description = "spams parries.",
	section = "right",
	callback = function(v) p.manual_spam_ = v end,
})

local aa_mod = combat:create_module({
	title = "Auto Ability [ PARRY ]",
	flag = "auto_ability__",
	description = "activates ability automatically.",
	section = "left",
	callback = function(v) p.auto_ability_.enabled_ = v end,
})

aa_mod:create_checkbox({
	title = "Cooldown Protection [ ABILITY ]",
	flag = "cooldown_protection_",
	value = false,
	callback = function(v) p.cooldown_protection_ = v end,
})

-- Device Spoof Module (Infinity style)
local spoof_mod = detect:create_module({
	title = "Device Spoof [ INFINITY ]",
	flag = "device_spoof_",
	description = "spoofs device input & platform.",
	section = "right",
	callback = function(v) p.device_spoof_.enabled_ = v end,
})

spoof_mod:create_dropdown({
	title = "Spoof Device",
	flag = "device_spoof_mode",
	options = { "PC", "Mobile", "Console" },
	value = "PC",
	callback = function(v) p.device_spoof_.mode_ = v end,
})

local ds_mod = detect:create_module({
	title = "Death Slash Detection",
	flag = "deteah_slash_detection_",
	description = "stops the ap and fire.",
	section = "left",
	callback = function(v) p.death_slash_.enabled_ = v end,
})

ds_mod:create_checkbox({
	title = "Only Detection [ NO SHOOT ]",
	flag = "only_detection_slashes_death_",
	value = false,
	callback = function(v) p.death_slash_.only_detection_ = v end,
})

ds_mod:create_slider({
	title = "Slashes Speed [ TIME ]",
	flag = "slashes_delay_time_death__",
	minimum_value = 0,
	maximum_value = 1,
	value = 0.25,
	decimals = 2,
	callback = function(v) p.death_slash_.parries_ = v end,
})

local sof_mod = detect:create_module({
	title = "Slash of Fury Detection",
	flag = "slash_of_fury__detection_",
	description = "stops the ap and parries.",
	section = "right",
	callback = function(v) p.slash_of_fury_.enabled_ = v end,
})

sof_mod:create_checkbox({
	title = "Only Detection [ NO SLASHES ]",
	flag = "only_detection_",
	value = false,
	callback = function(v) p.slash_of_fury_.only_detection_ = v end,
})

sof_mod:create_slider({
	title = "Slashes Counter [ PARRY ]",
	flag = "shasles_counter_parry_",
	minimum_value = 1,
	maximum_value = 50,
	value = 36,
	decimals = 0,
	callback = function(v) p.slash_of_fury_.combo_counter_ = v end,
})

sof_mod:create_slider({
	title = "Slashes Speed [ TIME ]",
	flag = "slashes_speed_time_",
	minimum_value = 0,
	maximum_value = 1,
	value = 0.25,
	decimals = 2,
	callback = function(v) p.slash_of_fury_.speed_time_ = v end,
})

detect:create_module({
	title = "Infinity Detection",
	flag = "infinity_detection_check_",
	description = "stops the ap and parries.",
	section = "left",
	callback = function(v) p.infinity_enabled_ = v end,
})

detect:create_module({
	title = "Time Hole Detection [ STOP ]",
	flag = "time_hole_detection_",
	description = "stops the ap and parries.",
	section = "right",
	callback = function(v) p.time_hole_enabled_ = v end,
})

detect:create_module({
	title = "Forcefield Detection [ STOP ]",
	flag = "forcefield_",
	description = "stops the ap and parries.",
	section = "left",
	callback = function(v) p.forcefield_enabled_ = v end,
})

local function hook_hl(folder)
	if not folder then return end
	folder.DescendantRemoving:Connect(function(d)
		if d.Name == "Highlight" and d.Parent and d.Parent.Name == p.services_.name_ then
			p.auto_parry_.parried_ = false
			p.tigger_bot_ap_.parried_tigger_ = false
		end
	end)
end
hook_hl(p.services_.alive_)
hook_hl(p.services_.dead_)

if p.services_.balls_ then
	p.services_.balls_.ChildRemoved:Connect(function()
		p.local_normal_.parries_ = 0
		p.auto_parry_.parried_ = false
		p.tigger_bot_ap_.parried_tigger_ = false
	end)
end

local ap_busy, tb_busy = false, false

RunService.PreSimulation:Connect(function()
	if not p.services_.alive_ then p.services_.alive_ = workspace:FindFirstChild("Alive") end
	if not p.services_.dead_ then p.services_.dead_ = workspace:FindFirstChild("Dead") end
	if not p.services_.balls_ then p.services_.balls_ = workspace:FindFirstChild("Balls") end

	if p.auto_parry_.enabled_ and not ap_busy then
		ap_busy = true
		task.spawn(function()
			pcall(f_ap)
			ap_busy = false
		end)
	end
	if p.tigger_bot_ap_.enabled_ and not tb_busy then
		tb_busy = true
		task.spawn(function()
			pcall(f_tb)
			tb_busy = false
		end)
	end
	if p.auto_spam_.enabled_ then pcall(f_as) end
	if p.manual_spam_ then p.parry_function_() end
	if p.death_slash_.enabled_ then pcall(f_ds) end
	if p.slash_of_fury_.enabled_ then pcall(f_sof) end
	if p.auto_ability_.enabled_ then pcall(f_aa) end
	if p.infinity_enabled_ then pcall(f_inf) end
	if p.time_hole_enabled_ then pcall(f_th) end
	if p.forcefield_enabled_ then pcall(f_ff) end
end)
