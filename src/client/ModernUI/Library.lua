--[[
	Library.lua  (ModuleScript, sits next to Theme.lua)

	local Library = require(script.Parent.Library)
	local Window  = Library.new({ Title = "My Game", Subtitle = "v1.0" })
	local Tab     = Window:Tab("General")
	local Section = Tab:Section("Gameplay")
	Section:Toggle({ Name = "Show hints", Default = true, Callback = function(on) end })

	Controls: Button, Toggle, Slider, Dropdown, Input, Label
	Window:  Tab, Notify, SetVisible, Toggle, CreateSettingsTab, AddTooltip, Destroy
	Window.Flags[flagName] holds the current value of every control created with `Flag = "..."`.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Theme = require(script.Parent:WaitForChild("Theme"))

local Library = { Theme = Theme }

local Window, Tab, Section = {}, {}, {}
Window.__index = Window
Tab.__index = Tab
Section.__index = Section

-- Layout constants (design size; UIScale handles every screen size)
local WIN_W, WIN_H = 620, 400
local SIDEBAR_W = 150
local TOP_H = 52

local Sine, Quad, Quart, Quint = Enum.EasingStyle.Sine, Enum.EasingStyle.Quad, Enum.EasingStyle.Quart, Enum.EasingStyle.Quint
local EaseIn = Enum.EasingDirection.In
local Left, Right, Center = Enum.TextXAlignment.Left, Enum.TextXAlignment.Right, Enum.TextXAlignment.Center

---------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------
local function make(class, props, parent)
	local inst = Instance.new(class)
	if inst:IsA("GuiObject") then
		inst.BorderSizePixel = 0
	end
	if inst:IsA("GuiButton") then
		inst.AutoButtonColor = false
	end
	if inst:IsA("TextLabel") or inst:IsA("TextButton") then
		inst.Text = ""
	end
	for key, value in pairs(props or {}) do
		inst[key] = value
	end
	inst.Parent = parent
	return inst
end

local function padding(parent, top, right, bottom, left)
	return make("UIPadding", {
		PaddingTop = UDim.new(0, top), PaddingRight = UDim.new(0, right),
		PaddingBottom = UDim.new(0, bottom), PaddingLeft = UDim.new(0, left),
	}, parent)
end

local function listLayout(parent, gap, direction)
	return make("UIListLayout", {
		Padding = UDim.new(0, gap or 0),
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = direction or Enum.FillDirection.Vertical,
	}, parent)
end

local function circle(parent)
	return make("UICorner", { CornerRadius = UDim.new(1, 0) }, parent)
end

local function isPress(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local function isMove(input)
	return input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch
end

local function fire(callback, ...)
	if type(callback) == "function" then
		task.spawn(callback, ...)
	end
end

local function bindText(inst, colorKey, size, bold)
	return Theme:Bind(inst, function(T, S)
		return {
			TextColor3 = T[colorKey],
			TextSize = Theme:TextSize(size),
			Font = bold and S.FontBold or S.Font,
		}
	end)
end

-- Gives a button themed hover / pressed feedback.
-- styleFn(T, S, state) returns the properties for the current state.
local function interactive(btn, styleFn, onClick, pressScale)
	local state = { hover = false, down = false }
	local refresh = Theme:Bind(btn, function(T, S)
		return styleFn(T, S, state)
	end)

	local scale
	if pressScale then
		scale = make("UIScale", {}, btn)
	end

	btn.MouseEnter:Connect(function()
		state.hover = true
		refresh(true, 0.12)
	end)
	btn.MouseLeave:Connect(function()
		state.hover, state.down = false, false
		refresh(true, 0.12)
		if scale then
			Theme:Tween(scale, { Scale = 1 }, 0.12)
		end
	end)
	btn.InputBegan:Connect(function(input)
		if isPress(input) then
			state.down = true
			refresh(true, 0.08)
			if scale then
				Theme:Tween(scale, { Scale = pressScale }, 0.08, Quad)
			end
		end
	end)
	btn.InputEnded:Connect(function(input)
		if isPress(input) then
			state.down = false
			if input.UserInputType == Enum.UserInputType.Touch then
				state.hover = false -- touch has no hover
			end
			refresh(true, 0.12)
			if scale then
				Theme:Tween(scale, { Scale = 1 }, 0.16, Quint)
			end
		end
	end)
	if onClick then
		btn.Activated:Connect(function()
			task.spawn(onClick)
		end)
	end
	return state, refresh
end

---------------------------------------------------------------------
-- Window
---------------------------------------------------------------------
function Library.new(config)
	config = config or {}
	local self = setmetatable({}, Window)

	self.Title = config.Title or "Modern UI"
	self.Subtitle = config.Subtitle or ""
	self.ToggleKey = config.ToggleKey or Enum.KeyCode.RightShift
	self.IsTouch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	self.RowHeight = self.IsTouch and 42 or 34 -- bigger tap targets on mobile
	self.UserScale = 1
	self.Flags = {}
	self.Tabs = {}
	self.Visible = false
	self._conns = {}
	self._notifs = {}
	self._notifId = 0
	self._visToken, self._selToken, self._tipToken = 0, 0, 0
	self._query = ""

	if config.Theme then
		Theme:SetTheme(config.Theme)
	end

	local parent = config.Parent or Players.LocalPlayer:WaitForChild("PlayerGui")
	local guiName = config.Name or "ModernUI"
	local previous = parent:FindFirstChild(guiName)
	if previous then
		previous:Destroy()
	end

	local gui = make("ScreenGui", {
		Name = guiName,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = config.DisplayOrder or 100,
		IgnoreGuiInset = true,
	})
	self.Gui = gui

	-- Holder: sized in "design pixels", scaled to the screen by UIScale (drag moves this)
	local holder = make("Frame", {
		Name = "Holder",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(WIN_W, WIN_H),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)
	self.Holder = holder
	self._holderScale = make("UIScale", {}, holder)
	make("UIAspectRatioConstraint", { AspectRatio = WIN_W / WIN_H }, holder)

	local shadow = make("ImageLabel", {
		Name = "Shadow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 8),
		Size = UDim2.new(1, 60, 1, 60),
		BackgroundTransparency = 1,
		Image = "rbxassetid://1316045217", -- soft 9-slice shadow
		ImageColor3 = Color3.new(0, 0, 0),
		ImageTransparency = 1,
		ScaleType = Enum.ScaleType.Slice,
		SliceCenter = Rect.new(10, 10, 118, 118),
		ZIndex = 0,
	}, holder)
	self._shadow = shadow

	-- Main window (CanvasGroup so the whole window can fade as one piece)
	local main = make("CanvasGroup", {
		Name = "Main",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		GroupTransparency = 1,
		Active = true, -- stop clicks falling through to the game world
		ZIndex = 1,
	}, holder)
	self.Main = main
	self._pop = make("UIScale", { Scale = 0.94 }, main)
	Theme:Bind(main, function(T, S)
		return { BackgroundColor3 = T.Background, BackgroundTransparency = math.clamp(S.BackgroundTransparency, 0, 1) }
	end)
	Theme:Round(main, 1.4)
	Theme:Stroke(main, "Border")

	-- Sidebar ---------------------------------------------------------
	local sidebar = make("Frame", { Name = "Sidebar", Size = UDim2.new(0, SIDEBAR_W, 1, 0) }, main)
	Theme:Bind(sidebar, function(T)
		return { BackgroundColor3 = T.Sidebar, BackgroundTransparency = Theme:Transparency(0) }
	end)
	local divider = make("Frame", { Size = UDim2.new(0, 1, 1, 0), Position = UDim2.new(1, -1, 0, 0) }, sidebar)
	Theme:Bind(divider, function(T) return { BackgroundColor3 = T.Border } end)

	local brand = make("Frame", { Name = "Brand", Size = UDim2.new(1, 0, 0, 66), BackgroundTransparency = 1, Active = true }, sidebar)
	local logo = make("Frame", {
		Size = UDim2.fromOffset(34, 34), Position = UDim2.fromOffset(14, 16), BackgroundColor3 = Color3.new(1, 1, 1),
	}, brand)
	Theme:Round(logo, 0.9)
	local logoGradient = make("UIGradient", { Rotation = 45 }, logo)
	Theme:Bind(logoGradient, function(T) return { Color = ColorSequence.new(T.Accent, T.AccentSecondary) } end)
	local logoText = make("TextLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
		Text = string.upper(string.sub(self.Title, 1, 1)),
	}, logo)
	bindText(logoText, "OnAccent", 17, true)

	local titleLabel = make("TextLabel", {
		Position = UDim2.fromOffset(56, 15), Size = UDim2.new(1, -62, 0, 18), BackgroundTransparency = 1,
		Text = self.Title, TextXAlignment = Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, brand)
	bindText(titleLabel, "Text", 15, true)
	local subtitleLabel = make("TextLabel", {
		Position = UDim2.fromOffset(56, 34), Size = UDim2.new(1, -62, 0, 14), BackgroundTransparency = 1,
		Text = self.Subtitle, TextXAlignment = Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, brand)
	bindText(subtitleLabel, "Accent", 12)

	local tabList = make("ScrollingFrame", {
		Name = "Tabs", Position = UDim2.fromOffset(0, 66), Size = UDim2.new(1, 0, 1, -66),
		BackgroundTransparency = 1, ScrollBarThickness = 0, CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y,
	}, sidebar)
	padding(tabList, 4, 10, 10, 10)
	listLayout(tabList, 4)
	self._tabList = tabList

	-- Content -----------------------------------------------------------
	local content = make("Frame", {
		Name = "Content", Position = UDim2.fromOffset(SIDEBAR_W, 0), Size = UDim2.new(1, -SIDEBAR_W, 1, 0),
		BackgroundTransparency = 1, ClipsDescendants = true,
	}, main)

	local top = make("Frame", { Name = "TopBar", Size = UDim2.new(1, 0, 0, TOP_H), BackgroundTransparency = 1, Active = true }, content)
	local pageTitle = make("TextLabel", {
		Position = UDim2.fromOffset(18, 0), Size = UDim2.new(0, 130, 1, 0), BackgroundTransparency = 1,
		Text = "", TextXAlignment = Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, top)
	bindText(pageTitle, "Text", 18, true)
	self._pageTitle = pageTitle

	local controls = make("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
	}, top)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center,
	}, controls)

	-- Search box
	local searchFrame = make("Frame", { Size = UDim2.fromOffset(176, 30), LayoutOrder = 1 }, controls)
	Theme:Bind(searchFrame, function(T)
		return { BackgroundColor3 = T.Input, BackgroundTransparency = Theme:Transparency(0) }
	end)
	Theme:Round(searchFrame, 0.8)
	local searchFocused = false
	local _, searchStrokeRefresh = Theme:Stroke(searchFrame, function(T)
		return searchFocused and T.Accent or T.Border
	end)
	local searchBox = make("TextBox", {
		Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -20, 1, 0), BackgroundTransparency = 1,
		Text = "", PlaceholderText = "Search options", ClearTextOnFocus = false, TextXAlignment = Left,
	}, searchFrame)
	Theme:Bind(searchBox, function(T, S)
		return {
			TextColor3 = T.Text, PlaceholderColor3 = T.TextSecondary,
			TextSize = Theme:TextSize(13), Font = S.Font,
		}
	end)
	searchBox.Focused:Connect(function()
		searchFocused = true
		searchStrokeRefresh(true, 0.15)
	end)
	searchBox.FocusLost:Connect(function()
		searchFocused = false
		searchStrokeRefresh(true, 0.15)
	end)
	searchBox:GetPropertyChangedSignal("Text"):Connect(function()
		self._query = searchBox.Text
		self:_applySearch()
	end)
	self._searchBox = searchBox

	-- Minimize / close
	local function windowButton(glyph, order, hoverKey, onClick)
		local btn = make("TextButton", { Size = UDim2.fromOffset(28, 28), LayoutOrder = order, Text = glyph }, controls)
		Theme:Round(btn, 0.8)
		interactive(btn, function(T, S, state)
			local fill = state.down and T.ButtonPressed or state.hover and (hoverKey and T[hoverKey] or T.ButtonHover) or T.Button
			return {
				BackgroundColor3 = fill, BackgroundTransparency = Theme:Transparency(0),
				TextColor3 = (state.hover and hoverKey) and T.OnAccent or T.Text,
				TextSize = Theme:TextSize(16), Font = S.FontBold,
			}
		end, onClick)
		return btn
	end
	windowButton("–", 2, nil, function() self:SetVisible(false) end)
	windowButton("×", 3, "Error", function() self:Destroy() end)

	local pages = make("Frame", {
		Name = "Pages", Position = UDim2.fromOffset(0, TOP_H), Size = UDim2.new(1, 0, 1, -TOP_H),
		BackgroundTransparency = 1, ClipsDescendants = true,
	}, content)
	self._pages = pages

	-- Overlay (tooltips) and notifications ---------------------------------
	local overlay = make("Frame", { Name = "Overlay", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 100 }, gui)
	self._overlay = overlay

	local tip = make("CanvasGroup", {
		Name = "Tooltip", Size = UDim2.new(0, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.XY,
		GroupTransparency = 1, Visible = false, ZIndex = 101,
	}, overlay)
	Theme:Bind(tip, function(T) return { BackgroundColor3 = T.Secondary } end)
	Theme:Round(tip, 0.6)
	Theme:Stroke(tip, "Border")
	padding(tip, 6, 10, 6, 10)
	local tipLabel = make("TextLabel", {
		Size = UDim2.new(0, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1,
		TextWrapped = true, TextXAlignment = Left,
	}, tip)
	make("UISizeConstraint", { MaxSize = Vector2.new(260, math.huge) }, tipLabel)
	bindText(tipLabel, "Text", 12)
	self._tip, self._tipLabel = tip, tipLabel

	local notifHolder = make("Frame", {
		Name = "Notifications", BackgroundTransparency = 1, ZIndex = 90,
		AnchorPoint = self.IsTouch and Vector2.new(0.5, 0) or Vector2.new(1, 0),
		Position = self.IsTouch and UDim2.new(0.5, 0, 0, 14) or UDim2.new(1, -16, 0, 16),
		Size = UDim2.new(0, 300, 1, -32),
	}, gui)
	make("UIListLayout", {
		Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = self.IsTouch and Enum.HorizontalAlignment.Center or Enum.HorizontalAlignment.Right,
	}, notifHolder)
	self._notifHolder = notifHolder
	self._notifScale = make("UIScale", {}, notifHolder)

	-- Launcher (visible when the window is hidden; essential on mobile) -------
	local launcher = make("TextButton", {
		Name = "Launcher", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, -60, 0.5, 0),
		Size = UDim2.fromOffset(44, 44), Text = string.upper(string.sub(self.Title, 1, 1)),
		BackgroundColor3 = Color3.new(1, 1, 1), Visible = false,
	}, gui)
	circle(launcher)
	local launcherGradient = make("UIGradient", { Rotation = 45 }, launcher)
	Theme:Bind(launcherGradient, function(T) return { Color = ColorSequence.new(T.Accent, T.AccentSecondary) } end)
	interactive(launcher, function(T, S)
		return { TextColor3 = T.OnAccent, TextSize = Theme:TextSize(18), Font = S.FontBold }
	end, function() self:SetVisible(true) end, 0.92)
	self._launcher = launcher

	-- Dragging, scaling, keybind -------------------------------------------------
	self:_makeDraggable(top, holder)
	self:_makeDraggable(brand, holder)

	local function watchCamera()
		local camera = workspace.CurrentCamera
		if camera then
			self:_connect(camera:GetPropertyChangedSignal("ViewportSize"), function() self:_updateScale() end)
		end
	end
	watchCamera()
	self:_connect(workspace:GetPropertyChangedSignal("CurrentCamera"), function()
		watchCamera()
		self:_updateScale()
	end)

	self:_connect(UserInputService.InputBegan, function(input, processed)
		if not processed and input.KeyCode == self.ToggleKey then
			self:Toggle()
		end
	end)

	gui.Parent = parent
	self:_updateScale()
	self:SetVisible(true)
	return self
end

-- Responsive scale: never larger than the screen, never smaller than readable.
function Window:_updateScale()
	local camera = workspace.CurrentCamera
	local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)

	local fit = math.min(viewport.X * 0.94 / WIN_W, viewport.Y * 0.92 / WIN_H)
	local base = math.clamp(fit, 0.35, self.IsTouch and 1.1 or 1)
	self._holderScale.Scale = math.min(base * self.UserScale, fit)

	local small = viewport.X < 700
	self._notifScale.Scale = math.clamp(viewport.X / 1100, small and 0.75 or 0.85, 1.1)
end

function Window:_connect(signal, fn, owner)
	local conn = signal:Connect(fn)
	table.insert(self._conns, conn)
	if owner then
		owner.Destroying:Once(function()
			conn:Disconnect()
		end)
	end
	return conn
end

function Window:_makeDraggable(handle, target)
	local dragging, dragStart, startPos = false, Vector3.zero, UDim2.new()
	handle.InputBegan:Connect(function(input)
		if isPress(input) then
			dragging, dragStart, startPos = true, input.Position, target.Position
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
				end
			end)
		end
	end)
	self:_connect(UserInputService.InputChanged, function(input)
		if dragging and isMove(input) then
			local delta = input.Position - dragStart
			local camera = workspace.CurrentCamera
			local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)
			local x = math.clamp(startPos.X.Offset + delta.X, -viewport.X / 2 + 60, viewport.X / 2 - 60)
			local y = math.clamp(startPos.Y.Offset + delta.Y, -viewport.Y / 2 + 40, viewport.Y / 2 - 40)
			target.Position = UDim2.new(startPos.X.Scale, x, startPos.Y.Scale, y)
		end
	end)
end

function Window:SetVisible(visible)
	if visible == self.Visible then
		return
	end
	self.Visible = visible
	self._visToken += 1
	local token = self._visToken

	if visible then
		self.Holder.Visible = true
		Theme:Tween(self.Main, { GroupTransparency = 0 }, 0.28, Sine)
		Theme:Tween(self._pop, { Scale = 1 }, 0.4, Quint)
		Theme:Tween(self._shadow, { ImageTransparency = 0.55 }, 0.35, Sine)
		Theme:Tween(self._launcher, { Position = UDim2.new(0, -60, 0.5, 0) }, 0.2, Quad, EaseIn)
		task.delay(Theme:Time(0.21), function()
			if self._visToken == token then
				self._launcher.Visible = false
			end
		end)
	else
		Theme:Tween(self.Main, { GroupTransparency = 1 }, 0.2, Sine)
		Theme:Tween(self._pop, { Scale = 0.95 }, 0.22, Quad, EaseIn)
		Theme:Tween(self._shadow, { ImageTransparency = 1 }, 0.2, Sine)
		task.delay(Theme:Time(0.23), function()
			if self._visToken == token then
				self.Holder.Visible = false
			end
		end)
		self._launcher.Visible = true
		Theme:Tween(self._launcher, { Position = UDim2.new(0, 14, 0.5, 0) }, 0.35, Quint)
	end
end

function Window:Toggle()
	self:SetVisible(not self.Visible)
end

function Window:Destroy()
	if self._destroyed then
		return
	end
	self._destroyed = true
	for _, conn in ipairs(self._conns) do
		conn:Disconnect()
	end
	Theme:Tween(self.Main, { GroupTransparency = 1 }, 0.2, Sine)
	Theme:Tween(self._pop, { Scale = 0.95 }, 0.2, Quad, EaseIn)
	Theme:Tween(self._shadow, { ImageTransparency = 1 }, 0.2, Sine)
	task.delay(Theme:Time(0.22), function()
		self.Gui:Destroy()
	end)
end

---------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------
function Window:_moveTip()
	local mouse = UserInputService:GetMouseLocation()
	local origin = self._overlay.AbsolutePosition
	local limit = self._overlay.AbsoluteSize
	local size = self._tip.AbsoluteSize
	local x = math.clamp(mouse.X - origin.X + 14, 4, math.max(4, limit.X - size.X - 4))
	local y = math.clamp(mouse.Y - origin.Y + 20, 4, math.max(4, limit.Y - size.Y - 4))
	self._tip.Position = UDim2.fromOffset(x, y)
end

function Window:AddTooltip(obj, text)
	if not text or text == "" then
		return
	end
	local hovering = false
	obj.MouseEnter:Connect(function()
		hovering = true
		task.delay(0.4, function()
			if hovering and not self._destroyed then
				self._tipToken += 1
				self._tipLabel.Text = text
				self._tip.Visible = true
				self:_moveTip()
				Theme:Tween(self._tip, { GroupTransparency = 0 }, 0.15, Sine)
			end
		end)
	end)
	obj.MouseMoved:Connect(function()
		if self._tip.Visible then
			self:_moveTip()
		end
	end)
	obj.MouseLeave:Connect(function()
		hovering = false
		self._tipToken += 1
		local token = self._tipToken
		Theme:Tween(self._tip, { GroupTransparency = 1 }, 0.12, Sine)
		task.delay(Theme:Time(0.13), function()
			if self._tipToken == token then
				self._tip.Visible = false
			end
		end)
	end)
end

---------------------------------------------------------------------
-- Notifications
---------------------------------------------------------------------
function Window:Notify(opts)
	opts = type(opts) == "string" and { Content = opts } or (opts or {})
	local kind = opts.Type or "Info" -- Info | Success | Warning | Error
	local duration = opts.Duration or 4

	local function kindColor(T)
		return kind == "Success" and T.Success or kind == "Warning" and T.Warning or kind == "Error" and T.Error or T.Accent
	end

	-- keep the stack short
	if #self._notifs >= 5 then
		self._notifs[1]()
	end

	self._notifId += 1
	local wrapper = make("Frame", {
		Name = "Notification", Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1, LayoutOrder = -self._notifId,
	}, self._notifHolder)

	local card = make("CanvasGroup", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(40, 0), GroupTransparency = 1,
	}, wrapper)
	Theme:Bind(card, function(T)
		return { BackgroundColor3 = T.Notification, BackgroundTransparency = Theme:Transparency(0) }
	end)
	Theme:Round(card, 1.1)
	Theme:Stroke(card, "Border")

	local accent = make("Frame", { Size = UDim2.new(0, 3, 1, 0) }, card)
	Theme:Bind(accent, function(T) return { BackgroundColor3 = kindColor(T) } end)

	local body = make("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 }, card)
	padding(body, 10, 14, 14, 16)
	listLayout(body, 3)

	local title = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
		Text = opts.Title or kind, TextWrapped = true, TextXAlignment = Left, LayoutOrder = 1,
	}, body)
	bindText(title, "Text", 14, true)

	if opts.Content and opts.Content ~= "" then
		local text = make("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
			Text = opts.Content, TextWrapped = true, TextXAlignment = Left, LayoutOrder = 2,
		}, body)
		bindText(text, "TextSecondary", 13)
	end

	local bar = make("Frame", {
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 2),
		BackgroundTransparency = 0.35,
	}, card)
	Theme:Bind(bar, function(T) return { BackgroundColor3 = kindColor(T) } end)

	local dismissed = false
	local function dismiss()
		if dismissed then
			return
		end
		dismissed = true
		local index = table.find(self._notifs, dismiss)
		if index then
			table.remove(self._notifs, index)
		end
		if not wrapper.Parent then
			return
		end

		Theme:Tween(card, { Position = UDim2.fromOffset(40, 0), GroupTransparency = 1 }, 0.25, Quart, EaseIn)
		task.delay(Theme:Time(0.22), function()
			if not wrapper.Parent then
				return
			end
			local height = wrapper.AbsoluteSize.Y / math.max(self._notifScale.Scale, 0.01)
			wrapper.AutomaticSize = Enum.AutomaticSize.None
			wrapper.Size = UDim2.new(1, 0, 0, height)
			Theme:Tween(wrapper, { Size = UDim2.new(1, 0, 0, 0) }, 0.2, Quad)
			task.delay(Theme:Time(0.22), function()
				wrapper:Destroy()
			end)
		end)
	end
	table.insert(self._notifs, dismiss)

	card.InputBegan:Connect(function(input)
		if isPress(input) then
			dismiss()
		end
	end)

	Theme:Tween(card, { Position = UDim2.fromOffset(0, 0), GroupTransparency = 0 }, 0.35, Quart)
	TweenService:Create(bar, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = UDim2.new(0, 0, 0, 2) }):Play()
	task.delay(duration, dismiss)

	return { Dismiss = dismiss }
end

---------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------
function Window:Tab(name)
	local tab = setmetatable({ Window = self, Name = name, Sections = {}, Selected = false, Matches = 0 }, Tab)
	local refreshers = {}

	local btn = make("TextButton", {
		Name = name, Size = UDim2.new(1, 0, 0, self.RowHeight + 2), LayoutOrder = #self.Tabs + 1,
	}, self._tabList)
	Theme:Round(btn, 0.8)
	local _, btnRefresh = interactive(btn, function(T, _, state)
		return {
			BackgroundColor3 = tab.Selected and T.TabSelected or T.Hover,
			BackgroundTransparency = tab.Selected and Theme:Transparency(0) or (state.hover and 0.5 or 1),
		}
	end, function()
		self:_select(tab)
	end)
	table.insert(refreshers, btnRefresh)

	local label = make("TextLabel", {
		Position = UDim2.fromOffset(18, 0), Size = UDim2.new(1, -22, 1, 0), BackgroundTransparency = 1,
		Text = name, TextXAlignment = Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, btn)
	table.insert(refreshers, Theme:Bind(label, function(T, S)
		return {
			TextColor3 = tab.Selected and T.Text or T.TextSecondary,
			TextSize = Theme:TextSize(14), Font = S.Font,
		}
	end))

	local indicator = make("Frame", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 5, 0.5, 0), Size = UDim2.fromOffset(3, 0),
	}, btn)
	circle(indicator)
	table.insert(refreshers, Theme:Bind(indicator, function(T)
		return { BackgroundColor3 = T.Accent, Size = UDim2.fromOffset(3, tab.Selected and 18 or 0) }
	end))

	function tab:_refresh()
		for _, refresh in ipairs(refreshers) do
			refresh(true, 0.18)
		end
	end

	-- Page: CanvasGroup (fades) > ScrollingFrame (scrolls)
	local page = make("CanvasGroup", {
		Name = name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 1, Visible = false,
	}, self._pages)
	local scroll = make("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4,
		ScrollingDirection = Enum.ScrollingDirection.Y, VerticalScrollBarInset = Enum.ScrollBarInset.None,
	}, page)
	Theme:Bind(scroll, function(T) return { ScrollBarImageColor3 = T.Scrollbar } end)
	padding(scroll, 4, 16, 18, 16)
	listLayout(scroll, 10)

	local empty = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 60), BackgroundTransparency = 1, Text = "No matching options",
		LayoutOrder = 1000000, Visible = false,
	}, scroll)
	bindText(empty, "TextSecondary", 14)

	tab.Button, tab.Page, tab.Scroll, tab.Empty = btn, page, scroll, empty
	table.insert(self.Tabs, tab)

	if #self.Tabs == 1 then
		self:_select(tab, true)
	end
	return tab
end

function Window:_select(tab, instant)
	if self.Current == tab then
		return
	end
	self.Current = tab
	self._selToken += 1
	local token = self._selToken

	for _, other in ipairs(self.Tabs) do
		local was = other.Selected
		other.Selected = (other == tab)
		if was ~= other.Selected then
			other:_refresh()
		end
		-- fade out whatever is on screen
		if other ~= tab and other.Page.Visible then
			Theme:Tween(other.Page, { GroupTransparency = 1 }, 0.12, Sine)
			task.delay(Theme:Time(0.13), function()
				if self.Current ~= other then
					other.Page.Visible = false
				end
			end)
		end
	end
	self._pageTitle.Text = tab.Name

	local page = tab.Page
	if instant then
		page.Visible = true
		page.GroupTransparency = 0
		page.Position = UDim2.new()
	else
		-- wait for the old page to fade so the two never overlap
		task.delay(Theme:Time(0.1), function()
			if self._selToken ~= token then
				return
			end
			page.Position = UDim2.fromOffset(0, 12)
			page.Visible = true
			Theme:Tween(page, { GroupTransparency = 0, Position = UDim2.new() }, 0.3, Quart)
		end)
	end
	self:_applySearch(true)
end

function Window:_applySearch(noJump)
	local query = string.lower((self._query or ""):match("^%s*(.-)%s*$"))
	for _, tab in ipairs(self.Tabs) do
		local total = 0
		for _, section in ipairs(tab.Sections) do
			local count = 0
			for _, row in ipairs(section.Rows) do
				local show = query == "" or string.find(row.Key, query, 1, true) ~= nil
				row.Frame.Visible = show
				if show then
					count += 1
				end
			end
			section.Frame.Visible = query == "" or count > 0
			total += count
		end
		tab.Matches = total
		tab.Empty.Visible = (query ~= "" and total == 0)
	end

	-- if the current tab has nothing, hop to the first tab that does
	if query ~= "" and not noJump and self.Current and self.Current.Matches == 0 then
		for _, tab in ipairs(self.Tabs) do
			if tab.Matches > 0 then
				self:_select(tab)
				break
			end
		end
	end
end

---------------------------------------------------------------------
-- Sections
---------------------------------------------------------------------
function Tab:Section(title)
	local section = setmetatable({
		Tab = self, Window = self.Window, Title = title or "", Rows = {}, _order = 0, Scroll = self.Scroll,
	}, Section)

	local frame = make("Frame", {
		Name = title or "Section", Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = #self.Sections + 1,
	}, self.Scroll)
	Theme:Bind(frame, function(T)
		return { BackgroundColor3 = T.Secondary, BackgroundTransparency = Theme:Transparency(0) }
	end)
	Theme:Round(frame, 1.2)
	Theme:Stroke(frame, "Border")
	padding(frame, 10, 10, 10, 10)
	listLayout(frame, 6)

	if title and title ~= "" then
		local label = make("TextLabel", {
			Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, Text = title, TextXAlignment = Left, LayoutOrder = 0,
		}, frame)
		bindText(label, "Accent", 13, true)
	end

	section.Frame = frame
	table.insert(self.Sections, section)
	return section
end

function Section:_row(name, height, tooltip, noSearch)
	self._order += 1
	local row = make("Frame", {
		Name = name, Size = UDim2.new(1, 0, 0, height or 0),
		AutomaticSize = height and Enum.AutomaticSize.None or Enum.AutomaticSize.Y,
		BackgroundTransparency = 1, LayoutOrder = self._order,
	}, self.Frame)
	if not noSearch then
		table.insert(self.Rows, { Frame = row, Key = string.lower(name .. " " .. self.Title) })
	end
	if tooltip then
		self.Window:AddTooltip(row, tooltip)
	end
	return row
end

local function parse(opts)
	return type(opts) == "string" and { Name = opts } or (opts or {})
end

local function rowHover(T, _, state)
	return { BackgroundColor3 = T.Hover, BackgroundTransparency = state.hover and 0.55 or 1 }
end

---------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------
function Section:Button(opts)
	opts = parse(opts)
	local row = self:_row(opts.Name or "Button", self.Window.RowHeight, opts.Tooltip)
	local btn = make("TextButton", { Size = UDim2.fromScale(1, 1), Text = opts.Name or "Button" }, row)
	Theme:Round(btn, 0.8)
	Theme:Stroke(btn, "Border", 0.4)
	interactive(btn, function(T, S, state)
		return {
			BackgroundColor3 = state.down and T.ButtonPressed or state.hover and T.ButtonHover or T.Button,
			BackgroundTransparency = Theme:Transparency(0),
			TextColor3 = T.Text, TextSize = Theme:TextSize(14), Font = S.Font,
		}
	end, function()
		fire(opts.Callback)
	end, 0.97)

	local obj = { Frame = row }
	function obj:SetText(text)
		btn.Text = text
	end
	return obj
end

function Section:Toggle(opts)
	opts = parse(opts)
	local win = self.Window
	local row = self:_row(opts.Name or "Toggle", win.RowHeight, opts.Tooltip)
	local value = opts.Default == true
	local set

	local btn = make("TextButton", { Size = UDim2.fromScale(1, 1) }, row)
	Theme:Round(btn, 0.8)
	interactive(btn, rowHover, function()
		set(not value)
	end)

	local label = make("TextLabel", {
		Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -70, 1, 0), BackgroundTransparency = 1,
		Text = opts.Name or "Toggle", TextXAlignment = Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, btn)
	bindText(label, "Text", 14)

	local track = make("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(40, 22),
	}, btn)
	circle(track)
	local trackRefresh = Theme:Bind(track, function(T)
		return { BackgroundColor3 = value and T.ToggleOn or T.ToggleOff }
	end)
	local knob = make("Frame", {
		AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.fromOffset(16, 16), BackgroundColor3 = Color3.new(1, 1, 1),
		Position = UDim2.new(0, value and 21 or 3, 0.5, 0),
	}, track)
	circle(knob)

	set = function(v, silent)
		v = v and true or false
		if v == value then
			return
		end
		value = v
		trackRefresh(true, 0.18)
		Theme:Tween(knob, { Position = UDim2.new(0, v and 21 or 3, 0.5, 0) }, 0.22, Quint)
		if opts.Flag then
			win.Flags[opts.Flag] = v
		end
		if not silent then
			fire(opts.Callback, v)
		end
	end
	if opts.Flag then
		win.Flags[opts.Flag] = value
	end

	local obj = { Frame = row }
	function obj:Set(v, silent) set(v, silent) end
	function obj:Get() return value end
	return obj
end

function Section:Slider(opts)
	opts = parse(opts)
	local win = self.Window
	local min, max = opts.Min or 0, opts.Max or 100
	if max <= min then
		max = min + 1
	end
	local increment = opts.Increment or 1
	local suffix = opts.Suffix or ""
	local value = math.clamp(opts.Default or min, min, max)
	local top = win.RowHeight - 8

	local row = self:_row(opts.Name or "Slider", win.RowHeight + 14, opts.Tooltip)

	local label = make("TextLabel", {
		Position = UDim2.fromOffset(10, 0), Size = UDim2.new(0.6, -10, 0, top), BackgroundTransparency = 1,
		Text = opts.Name or "Slider", TextXAlignment = Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, row)
	bindText(label, "Text", 14)
	local valueLabel = make("TextLabel", {
		Position = UDim2.new(0.6, 0, 0, 0), Size = UDim2.new(0.4, -10, 0, top), BackgroundTransparency = 1, TextXAlignment = Right,
	}, row)
	bindText(valueLabel, "TextSecondary", 13)

	local track = make("Frame", { Position = UDim2.new(0, 10, 1, -17), Size = UDim2.new(1, -20, 0, 6) }, row)
	circle(track)
	Theme:Bind(track, function(T) return { BackgroundColor3 = T.ToggleOff } end)
	local fill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1) }, track)
	circle(fill)
	local fillGradient = make("UIGradient", {}, fill)
	Theme:Bind(fillGradient, function(T) return { Color = ColorSequence.new(T.Accent, T.AccentSecondary) } end)
	local knob = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(14, 14), Position = UDim2.fromScale(0, 0.5),
		BackgroundColor3 = Color3.new(1, 1, 1), ZIndex = 2,
	}, track)
	circle(knob)
	Theme:Stroke(knob, "Accent")

	local function render(animated)
		local alpha = (value - min) / (max - min)
		if animated then
			Theme:Tween(fill, { Size = UDim2.fromScale(alpha, 1) }, 0.15, Quad)
			Theme:Tween(knob, { Position = UDim2.fromScale(alpha, 0.5) }, 0.15, Quad)
		else
			fill.Size = UDim2.fromScale(alpha, 1)
			knob.Position = UDim2.fromScale(alpha, 0.5)
		end
		valueLabel.Text = tostring(value) .. suffix
	end

	local function snap(v)
		v = min + math.floor((v - min) / increment + 0.5) * increment
		v = math.clamp(v, min, max)
		return math.floor(v * 10000 + 0.5) / 10000
	end

	local function setValue(v, silent, animated)
		v = snap(v)
		if v == value then
			return
		end
		value = v
		render(animated)
		if opts.Flag then
			win.Flags[opts.Flag] = v
		end
		if not silent then
			fire(opts.Callback, v)
		end
	end
	render(false)
	if opts.Flag then
		win.Flags[opts.Flag] = value
	end

	-- Input: big invisible hit area (comfortable on touch)
	local hit = make("TextButton", { Position = UDim2.new(0, 0, 1, -28), Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1 }, row)
	local dragging = false
	local function update(x)
		local alpha = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		setValue(min + alpha * (max - min), false, false)
	end
	hit.InputBegan:Connect(function(input)
		if isPress(input) then
			dragging = true
			self.Scroll.ScrollingEnabled = false -- don't scroll the page while sliding
			Theme:Tween(knob, { Size = UDim2.fromOffset(18, 18) }, 0.12, Quad)
			update(input.Position.X)
		end
	end)
	win:_connect(UserInputService.InputChanged, function(input)
		if dragging and isMove(input) then
			update(input.Position.X)
		end
	end, row)
	win:_connect(UserInputService.InputEnded, function(input)
		if dragging and isPress(input) then
			dragging = false
			self.Scroll.ScrollingEnabled = true
			Theme:Tween(knob, { Size = UDim2.fromOffset(14, 14) }, 0.15, Quad)
		end
	end, row)

	local obj = { Frame = row }
	function obj:Set(v, silent) setValue(v, silent, true) end
	function obj:Get() return value end
	return obj
end

function Section:Dropdown(opts)
	opts = parse(opts)
	local win = self.Window
	local H = win.RowHeight
	local OPT_H = H - 4
	local options = opts.Options or {}
	local value = opts.Default
	local open, token = false, 0
	local optionRefreshers = {}
	local select

	local row = self:_row(opts.Name or "Dropdown", nil, opts.Tooltip)
	listLayout(row, 4)

	local header = make("TextButton", { Size = UDim2.new(1, 0, 0, H), LayoutOrder = 1 }, row)
	Theme:Round(header, 0.8)

	local label = make("TextLabel", {
		Position = UDim2.fromOffset(10, 0), Size = UDim2.new(0.5, -10, 1, 0), BackgroundTransparency = 1,
		Text = opts.Name or "Dropdown", TextXAlignment = Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, header)
	bindText(label, "Text", 14)

	local box = make("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.new(0.5, -8, 0, H - 8),
	}, header)
	Theme:Bind(box, function(T)
		return { BackgroundColor3 = T.Input, BackgroundTransparency = Theme:Transparency(0) }
	end)
	Theme:Round(box, 0.7)
	Theme:Stroke(box, "Border")
	local valueLabel = make("TextLabel", {
		Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -32, 1, 0), BackgroundTransparency = 1,
		TextXAlignment = Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, box)
	bindText(valueLabel, "Text", 13)
	local arrow = make("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(14, 14),
		BackgroundTransparency = 1, Text = "▼",
	}, box)
	bindText(arrow, "TextSecondary", 9)

	local list = make("ScrollingFrame", {
		Size = UDim2.new(1, 0, 0, 0), LayoutOrder = 2, Visible = false, ClipsDescendants = true,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
		VerticalScrollBarInset = Enum.ScrollBarInset.None,
	}, row)
	Theme:Bind(list, function(T)
		return {
			BackgroundColor3 = T.Input, BackgroundTransparency = Theme:Transparency(0),
			ScrollBarImageColor3 = T.Scrollbar,
		}
	end)
	Theme:Round(list, 0.8)
	Theme:Stroke(list, "Border")
	padding(list, 4, 4, 4, 4)
	listLayout(list, 2)

	local function targetHeight()
		local n = math.min(#options, 5)
		return n == 0 and 0 or (n * OPT_H + (n - 1) * 2 + 8)
	end

	local function updateLabel()
		valueLabel.Text = value ~= nil and tostring(value) or (opts.Placeholder or "Select…")
	end

	local function setOpen(state)
		open = state
		token += 1
		local mine = token
		Theme:Tween(arrow, { Rotation = state and 180 or 0 }, 0.22, Quart)
		if state then
			list.Visible = true
			Theme:Tween(list, { Size = UDim2.new(1, 0, 0, targetHeight()) }, 0.28, Quart)
		else
			Theme:Tween(list, { Size = UDim2.new(1, 0, 0, 0) }, 0.22, Quart)
			task.delay(Theme:Time(0.23), function()
				if token == mine and not open then
					list.Visible = false
				end
			end)
		end
	end

	interactive(header, rowHover, function()
		setOpen(not open)
	end)

	local function build()
		for _, child in ipairs(list:GetChildren()) do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
		table.clear(optionRefreshers)
		for i, option in ipairs(options) do
			local b = make("TextButton", {
				Name = tostring(option), Size = UDim2.new(1, 0, 0, OPT_H), LayoutOrder = i,
				Text = tostring(option), TextXAlignment = Left,
			}, list)
			padding(b, 0, 0, 0, 10)
			Theme:Round(b, 0.6)
			local _, refresh = interactive(b, function(T, S, state)
				local selected = (option == value)
				return {
					BackgroundColor3 = T.Hover,
					BackgroundTransparency = selected and 0.35 or (state.hover and 0.6 or 1),
					TextColor3 = selected and T.Accent or T.Text,
					TextSize = Theme:TextSize(13), Font = S.Font,
				}
			end, function()
				select(option)
			end)
			table.insert(optionRefreshers, refresh)
		end
	end

	select = function(option, silent)
		if option == value then
			setOpen(false)
			return
		end
		value = option
		updateLabel()
		for _, refresh in ipairs(optionRefreshers) do
			refresh(true, 0.15)
		end
		if opts.Flag then
			win.Flags[opts.Flag] = value
		end
		setOpen(false)
		if not silent then
			fire(opts.Callback, value)
		end
	end

	build()
	updateLabel()
	if opts.Flag then
		win.Flags[opts.Flag] = value
	end

	local obj = { Frame = row }
	function obj:Set(option, silent) select(option, silent) end
	function obj:Get() return value end
	function obj:Refresh(newOptions)
		options = newOptions or {}
		if not table.find(options, value) then
			value = nil
		end
		build()
		updateLabel()
		if open then
			Theme:Tween(list, { Size = UDim2.new(1, 0, 0, targetHeight()) }, 0.2, Quart)
		end
	end
	return obj
end

function Section:Input(opts)
	opts = parse(opts)
	local win = self.Window
	local H = win.RowHeight
	local row = self:_row(opts.Name or "Input", H, opts.Tooltip)

	local label = make("TextLabel", {
		Position = UDim2.fromOffset(10, 0), Size = UDim2.new(0.45, -10, 1, 0), BackgroundTransparency = 1,
		Text = opts.Name or "Input", TextXAlignment = Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, row)
	bindText(label, "Text", 14)

	local frame = make("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.new(0.55, -8, 0, H - 6),
	}, row)
	Theme:Bind(frame, function(T)
		return { BackgroundColor3 = T.Input, BackgroundTransparency = Theme:Transparency(0) }
	end)
	Theme:Round(frame, 0.7)
	local focused = false
	local _, strokeRefresh = Theme:Stroke(frame, function(T)
		return focused and T.Accent or T.Border
	end)

	local box = make("TextBox", {
		Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -20, 1, 0), BackgroundTransparency = 1,
		Text = opts.Default or "", PlaceholderText = opts.Placeholder or "Type here…",
		ClearTextOnFocus = false, TextXAlignment = Left,
	}, frame)
	Theme:Bind(box, function(T, S)
		return {
			TextColor3 = T.Text, PlaceholderColor3 = T.TextSecondary,
			TextSize = Theme:TextSize(13), Font = S.Font,
		}
	end)

	box.Focused:Connect(function()
		focused = true
		strokeRefresh(true, 0.15)
	end)
	box.FocusLost:Connect(function(enterPressed)
		focused = false
		strokeRefresh(true, 0.15)
		if opts.Flag then
			win.Flags[opts.Flag] = box.Text
		end
		fire(opts.Callback, box.Text, enterPressed)
	end)
	if opts.Numeric then
		box:GetPropertyChangedSignal("Text"):Connect(function()
			local cleaned = box.Text:gsub("[^%d%.%-]", "")
			if cleaned ~= box.Text then
				box.Text = cleaned
			end
		end)
	end
	if opts.Flag then
		win.Flags[opts.Flag] = box.Text
	end

	local obj = { Frame = row }
	function obj:Set(text) box.Text = tostring(text) end
	function obj:Get() return box.Text end
	return obj
end

function Section:Label(text)
	local row = self:_row("Label", nil, nil, true)
	padding(row, 2, 10, 2, 10)
	local label = make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
		Text = text or "", TextWrapped = true, TextXAlignment = Left,
	}, row)
	bindText(label, "TextSecondary", 13)

	local obj = { Frame = row }
	function obj:Set(newText) label.Text = newText end
	return obj
end

---------------------------------------------------------------------
-- Built-in settings tab (theme picker + every appearance setting)
---------------------------------------------------------------------
function Window:CreateSettingsTab(name)
	local tab = self:Tab(name or "Settings")

	local look = tab:Section("Appearance")
	look:Dropdown({
		Name = "Theme", Options = Theme:GetPresetNames(), Default = Theme.Name,
		Tooltip = "Switch the color scheme for the whole interface.",
		Callback = function(v) Theme:SetTheme(v) end,
	})
	look:Slider({
		Name = "UI Scale", Min = 0.6, Max = 1.4, Increment = 0.05, Default = self.UserScale, Suffix = "x",
		Tooltip = "Resize the whole window. It can never grow larger than your screen.",
		Callback = function(v)
			self.UserScale = v
			self:_updateScale()
		end,
	})
	look:Slider({
		Name = "UI Transparency", Min = 0, Max = 0.6, Increment = 0.01, Default = Theme.Settings.Transparency,
		Callback = function(v) Theme:SetSetting("Transparency", v) end,
	})
	look:Slider({
		Name = "Window Transparency", Min = 0, Max = 0.8, Increment = 0.01, Default = Theme.Settings.BackgroundTransparency,
		Callback = function(v) Theme:SetSetting("BackgroundTransparency", v) end,
	})
	look:Slider({
		Name = "Corner Roundness", Min = 0, Max = 20, Increment = 1, Default = Theme.Settings.CornerRadius, Suffix = "px",
		Callback = function(v) Theme:SetSetting("CornerRadius", v) end,
	})
	look:Slider({
		Name = "Border Thickness", Min = 0, Max = 3, Increment = 0.5, Default = Theme.Settings.BorderThickness, Suffix = "px",
		Callback = function(v) Theme:SetSetting("BorderThickness", v) end,
	})
	look:Slider({
		Name = "Text Size", Min = 0.8, Max = 1.3, Increment = 0.05, Default = Theme.Settings.TextScale, Suffix = "x",
		Callback = function(v) Theme:SetSetting("TextScale", v) end,
	})
	look:Slider({
		Name = "Animation Speed", Min = 0.25, Max = 3, Increment = 0.25, Default = Theme.Settings.AnimationSpeed, Suffix = "x",
		Callback = function(v) Theme:SetSetting("AnimationSpeed", v) end,
	})

	local misc = tab:Section("Interface")
	misc:Label(("Press %s to show or hide the window."):format(self.ToggleKey.Name))
	misc:Button({
		Name = "Send test notification", Tooltip = "Preview how notifications look in this theme.",
		Callback = function()
			self:Notify({ Title = "Looking good", Content = "This is a test notification.", Type = "Success" })
		end,
	})
	return tab
end

return Library
