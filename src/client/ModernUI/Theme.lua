--[[
	Theme.lua  (ModuleScript)

	ONE place that controls how the whole UI looks.

	  Theme:SetTheme("Emerald")                 -- switch preset (everything animates to the new colors)
	  Theme:Set("Accent", Color3.fromRGB(255, 80, 80))   -- change one color
	  Theme:SetSetting("CornerRadius", 14)      -- change a global setting
	  Theme:AddPreset("MyTheme", { Accent = "#FF7A59" }, "Dark")  -- your own theme (missing keys come from "Dark")

	Every component in Library.lua is created through Theme:Bind(), so any change
	made here is pushed to every live element automatically.
]]

local TweenService = game:GetService("TweenService")

local Theme = {}

---------------------------------------------------------------------
-- Global (non-color) settings
---------------------------------------------------------------------
Theme.Settings = {
	Transparency = 0,           -- added to every panel/row/button background (0 = opaque, 1 = invisible)
	BackgroundTransparency = 0, -- main window background only
	CornerRadius = 10,          -- base corner radius in pixels (components scale it)
	BorderThickness = 1,        -- outline thickness in pixels (0 hides outlines)
	AnimationSpeed = 1,         -- 2 = twice as fast, 0.5 = half speed
	TextScale = 1,              -- multiplies every text size
	Font = Enum.Font.GothamMedium,
	FontBold = Enum.Font.GothamBold,
}

local DEFAULT_SETTINGS = table.clone(Theme.Settings)

---------------------------------------------------------------------
-- Presets
---------------------------------------------------------------------
-- "Dark" is the reference: it defines every key. Other presets only
-- need to list what differs (anything missing falls back to the base).
local DARK = {
	Background      = "#121216", -- main window
	Secondary       = "#1A1A20", -- cards / sections
	Sidebar         = "#16161B",
	Accent          = "#5B8CFF", -- primary accent
	AccentSecondary = "#8A63FF", -- gradient partner / secondary accent
	OnAccent        = "#FFFFFF", -- text drawn on top of the accent color
	Text            = "#F2F3F7",
	TextSecondary   = "#9A9CAB",
	Button          = "#24242C",
	ButtonHover     = "#2E2E38",
	ButtonPressed   = "#1C1C23",
	Border          = "#2C2C36",
	Notification    = "#1C1C23",
	Success         = "#3DD68C",
	Warning         = "#F5B544",
	Error           = "#F2555A",
	ToggleOn        = "#5B8CFF",
	ToggleOff       = "#3A3A46",
	Input           = "#101014",
	Scrollbar       = "#3A3A46",
	TabSelected     = "#252530",
	Hover           = "#2A2A34",
}

local function toColor(value)
	if typeof(value) == "Color3" then
		return value
	elseif type(value) == "string" then
		return Color3.fromHex(value)
	end
	error("Theme colors must be Color3 values or hex strings", 3)
end

local function build(definition, base)
	local out = {}
	for key, darkValue in pairs(DARK) do
		out[key] = toColor(definition[key] or (base and base[key]) or darkValue)
	end
	return out
end

Theme.Presets = { Dark = build(DARK) }
Theme._order = { "Dark" }
Theme.Name = "Dark"
Theme.Colors = table.clone(Theme.Presets.Dark)

local changedEvent = Instance.new("BindableEvent")
Theme.Changed = changedEvent.Event -- fires (themeName) after any change

---------------------------------------------------------------------
-- Live bindings
---------------------------------------------------------------------
local binds = {} -- set of refresh functions

local TWEENABLE = {
	number = true, Color3 = true, UDim = true, UDim2 = true,
	Vector2 = true, Vector3 = true, CFrame = true, Rect = true,
}

local activeTweens = setmetatable({}, { __mode = "k" }) -- [instance] = { [property] = tween }

function Theme:Time(duration)
	return duration / math.max(self.Settings.AnimationSpeed, 0.05)
end

-- Tweens properties. Re-tweening a property cancels the previous tween of that
-- property, so rapid hovers/clicks can never fight each other.
function Theme:Tween(inst, props, duration, style, direction)
	local dur = self:Time(duration or 0.2)
	local running = activeTweens[inst]
	if not running then
		running = {}
		activeTweens[inst] = running
	end

	local last
	for prop, value in pairs(props) do
		local old = running[prop]
		if old then
			old:Cancel()
			running[prop] = nil
		end

		if dur <= 0.01 or not TWEENABLE[typeof(value)] then
			inst[prop] = value
		else
			local tween = TweenService:Create(
				inst,
				TweenInfo.new(dur, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out),
				{ [prop] = value }
			)
			running[prop] = tween
			tween.Completed:Once(function()
				if running[prop] == tween then
					running[prop] = nil
				end
			end)
			tween:Play()
			last = tween
		end
	end
	return last
end

-- Binds an instance to the theme.
-- fn(colors, settings, Theme) must return a table of {Property = value}.
-- Returns refresh(animated, duration) so components can re-apply on state changes.
function Theme:Bind(inst, fn)
	local function refresh(animated, duration)
		local props = fn(self.Colors, self.Settings, self)
		if animated then
			self:Tween(inst, props, duration or 0.25)
		else
			for key, value in pairs(props) do
				inst[key] = value
			end
		end
	end

	refresh(false)
	binds[refresh] = true
	inst.Destroying:Once(function()
		binds[refresh] = nil
	end)
	return refresh
end

function Theme:TextSize(base)
	return math.max(8, math.floor(base * self.Settings.TextScale + 0.5))
end

function Theme:Transparency(base)
	return math.clamp((base or 0) + self.Settings.Transparency, 0, 1)
end

-- Rounded corners that follow Settings.CornerRadius (scale = relative roundness).
function Theme:Round(inst, scale)
	local corner = Instance.new("UICorner")
	corner.Parent = inst
	self:Bind(corner, function(_, S)
		return { CornerRadius = UDim.new(0, math.floor(S.CornerRadius * (scale or 1) + 0.5)) }
	end)
	return corner
end

-- Outline that follows Settings.BorderThickness. `color` is a color key or a function(T, S) -> Color3.
function Theme:Stroke(inst, color, transparency)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = inst
	local refresh = self:Bind(stroke, function(T, S)
		local c = type(color) == "function" and color(T, S) or T[color or "Border"]
		return {
			Color = c,
			Thickness = S.BorderThickness,
			Transparency = transparency or 0,
			Enabled = S.BorderThickness > 0,
		}
	end)
	return stroke, refresh
end

---------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------
local function notify(self)
	for refresh in pairs(binds) do
		local ok, err = pcall(refresh, true, 0.3)
		if not ok then
			warn("[Theme] refresh failed: " .. tostring(err))
		end
	end
	changedEvent:Fire(self.Name)
end

function Theme:GetPresetNames()
	return table.clone(self._order)
end

function Theme:AddPreset(name, colors, baseName)
	local base = self.Presets[baseName or "Dark"] or self.Presets.Dark
	self.Presets[name] = build(colors or {}, base)
	if not table.find(self._order, name) then
		table.insert(self._order, name)
	end
	if self.Name == name then
		self:SetTheme(name)
	end
end

function Theme:SetTheme(name)
	local preset = self.Presets[name]
	if not preset then
		warn(("[Theme] Unknown theme '%s'"):format(tostring(name)))
		return false
	end
	self.Name = name
	for key, color in pairs(preset) do
		self.Colors[key] = color
	end
	notify(self)
	return true
end

function Theme:Set(key, color)
	if DARK[key] == nil then
		warn(("[Theme] Unknown color key '%s'"):format(tostring(key)))
		return
	end
	self.Colors[key] = toColor(color)
	notify(self)
end

function Theme:SetSetting(key, value)
	if self.Settings[key] == nil then
		warn(("[Theme] Unknown setting '%s'"):format(tostring(key)))
		return
	end
	self.Settings[key] = value
	notify(self)
end

function Theme:ResetSettings()
	for key, value in pairs(DEFAULT_SETTINGS) do
		self.Settings[key] = value
	end
	notify(self)
end

---------------------------------------------------------------------
-- Built-in presets (edit freely, or add yours with Theme:AddPreset)
---------------------------------------------------------------------
Theme:AddPreset("Light", {
	Background = "#F4F5F8", Secondary = "#FFFFFF", Sidebar = "#EBECF1",
	Accent = "#3B6CF5", AccentSecondary = "#7A5BF5", OnAccent = "#FFFFFF",
	Text = "#1B1C22", TextSecondary = "#6B6E7D",
	Button = "#E6E8EF", ButtonHover = "#DADDE7", ButtonPressed = "#CDD1DE",
	Border = "#D3D6E0", Notification = "#FFFFFF",
	Success = "#1FA866", Warning = "#D98A0B", Error = "#D93A40",
	ToggleOn = "#3B6CF5", ToggleOff = "#C3C7D4",
	Input = "#FFFFFF", Scrollbar = "#C3C7D4", TabSelected = "#DDE3F7", Hover = "#E1E4EE",
})

Theme:AddPreset("Midnight Blue", {
	Background = "#0A1224", Secondary = "#101C36", Sidebar = "#0C172E",
	Accent = "#4FA3FF", AccentSecondary = "#22D3EE", OnAccent = "#06101F",
	Text = "#E8F0FF", TextSecondary = "#8396B8",
	Button = "#17274A", ButtonHover = "#1F3361", ButtonPressed = "#121F3C",
	Border = "#1E2F55", Notification = "#0F1B35",
	Success = "#34D399", Warning = "#FBBF24", Error = "#F87171",
	ToggleOn = "#4FA3FF", ToggleOff = "#27375E",
	Input = "#08101F", Scrollbar = "#2A3C66", TabSelected = "#1A2B52", Hover = "#1C2E57",
})

Theme:AddPreset("Purple Neon", {
	Background = "#0D0816", Secondary = "#150D24", Sidebar = "#110A1E",
	Accent = "#B84DFF", AccentSecondary = "#FF4DD2", OnAccent = "#FFFFFF",
	Text = "#F5EBFF", TextSecondary = "#A58DC4",
	Button = "#22143A", ButtonHover = "#2D1B4D", ButtonPressed = "#1A0F2E",
	Border = "#3A2164", Notification = "#170E29",
	Success = "#4DFFB0", Warning = "#FFD24D", Error = "#FF4D6D",
	ToggleOn = "#B84DFF", ToggleOff = "#35224F",
	Input = "#0A0612", Scrollbar = "#4A2C7A", TabSelected = "#2A1850", Hover = "#301D58",
})

Theme:AddPreset("Emerald", {
	Background = "#0B1512", Secondary = "#11201B", Sidebar = "#0E1B17",
	Accent = "#2ECC8F", AccentSecondary = "#7AE582", OnAccent = "#04130D",
	Text = "#E9FBF3", TextSecondary = "#86A99B",
	Button = "#183028", ButtonHover = "#1F3E34", ButtonPressed = "#12251F",
	Border = "#1F3A31", Notification = "#102019",
	Success = "#2ECC8F", Warning = "#F2C14E", Error = "#EF6461",
	ToggleOn = "#2ECC8F", ToggleOff = "#2A4439",
	Input = "#0A110F", Scrollbar = "#2F5446", TabSelected = "#1B362D", Hover = "#1E3C32",
})

Theme:AddPreset("Crimson", {
	Background = "#150A0C", Secondary = "#1F1013", Sidebar = "#1A0D10",
	Accent = "#E63946", AccentSecondary = "#FF7A59", OnAccent = "#FFFFFF",
	Text = "#FBECEE", TextSecondary = "#B38D92",
	Button = "#2E171B", ButtonHover = "#3B1E23", ButtonPressed = "#240F13",
	Border = "#4A242A", Notification = "#1D0F12",
	Success = "#4CD08A", Warning = "#F4B942", Error = "#FF5A66",
	ToggleOn = "#E63946", ToggleOff = "#432127",
	Input = "#0F0709", Scrollbar = "#5A2C33", TabSelected = "#3A1B21", Hover = "#42222A",
})

Theme:AddPreset("Minimal Gray", {
	Background = "#1E1E1E", Secondary = "#252526", Sidebar = "#1A1A1A",
	Accent = "#CFCFCF", AccentSecondary = "#9E9E9E", OnAccent = "#111111",
	Text = "#EDEDED", TextSecondary = "#8C8C8C",
	Button = "#2F2F30", ButtonHover = "#3A3A3C", ButtonPressed = "#262627",
	Border = "#3A3A3A", Notification = "#242424",
	Success = "#7FC8A0", Warning = "#D9B26A", Error = "#D77A7A",
	ToggleOn = "#8A8A90", ToggleOff = "#444446",
	Input = "#181818", Scrollbar = "#4A4A4C", TabSelected = "#333335", Hover = "#353537",
})

return Theme
