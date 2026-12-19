--[[
	Example.client.lua  (LocalScript)

	Folder layout (StarterPlayer > StarterPlayerScripts):

		ModernUI        (Folder)
		├─ Theme        (ModuleScript)  <- Theme.lua
		├─ Library      (ModuleScript)  <- Library.lua
		└─ Example      (LocalScript)   <- this file
]]

local Library = require(script.Parent:WaitForChild("Library"))
local Theme = Library.Theme

-- 1) Your own theme: list only what differs, the rest comes from "Dark".
Theme:AddPreset("Sunset", {
	Accent = "#FF7A59",
	AccentSecondary = "#FFC94D",
	ToggleOn = "#FF7A59",
	OnAccent = "#1A0E08",
}, "Dark")

-- 2) Create the window.
local Window = Library.new({
	Title = "Aurora",
	Subtitle = "Modern UI",
	Theme = "Dark",                       -- any preset name
	ToggleKey = Enum.KeyCode.RightShift,  -- show / hide (mobile uses the floating button)
})

---------------------------------------------------------------------
-- Home
---------------------------------------------------------------------
local home = Window:Tab("Home")

local welcome = home:Section("Welcome")
welcome:Label("Every color, corner, border, text size and animation speed comes from Theme.lua. Open the Settings tab to try it live.")
welcome:Button({
	Name = "Show a notification",
	Tooltip = "Notifications slide in, show a timer bar, and click to dismiss.",
	Callback = function()
		Window:Notify({ Title = "Hello!", Content = "Click me to dismiss.", Type = "Info", Duration = 5 })
	end,
})

local status = home:Section("Notification types")
status:Button({ Name = "Success", Callback = function() Window:Notify({ Title = "Saved", Content = "Your changes were saved.", Type = "Success" }) end })
status:Button({ Name = "Warning", Callback = function() Window:Notify({ Title = "Careful", Content = "This action can't be undone.", Type = "Warning" }) end })
status:Button({ Name = "Error",   Callback = function() Window:Notify({ Title = "Oops", Content = "Something went wrong.", Type = "Error" }) end })

---------------------------------------------------------------------
-- Controls showcase
---------------------------------------------------------------------
local controls = Window:Tab("Controls")

local toggles = controls:Section("Toggles & sliders")
toggles:Toggle({
	Name = "Show hints", Default = true, Flag = "hints",
	Tooltip = "Toggles are smooth, tappable across the whole row.",
	Callback = function(on) print("Hints:", on) end,
})
toggles:Toggle({ Name = "Compact mode", Callback = function(on) print("Compact:", on) end })
toggles:Slider({
	Name = "Volume", Min = 0, Max = 100, Increment = 1, Default = 60, Suffix = "%", Flag = "volume",
	Callback = function(v) print("Volume:", v) end,
})
toggles:Slider({ Name = "Sensitivity", Min = 0.1, Max = 2, Increment = 0.1, Default = 1, Callback = print })

local pickers = controls:Section("Pickers & input")
pickers:Dropdown({
	Name = "Quality", Options = { "Low", "Medium", "High", "Ultra" }, Default = "High", Flag = "quality",
	Callback = function(choice) print("Quality:", choice) end,
})
pickers:Dropdown({
	Name = "Region", Options = { "Auto", "North America", "Europe", "Asia", "Oceania", "South America", "Africa" },
	Placeholder = "Choose a region…", Callback = print,
})
pickers:Input({
	Name = "Nickname", Placeholder = "Enter a name", Flag = "nickname",
	Callback = function(text, enter) print("Nickname:", text, enter) end,
})
pickers:Input({ Name = "Amount", Numeric = true, Default = "10", Callback = print })

---------------------------------------------------------------------
-- Settings (theme picker, transparency, roundness, borders, text size, speed)
---------------------------------------------------------------------
Window:CreateSettingsTab("Settings")

Window:Notify({ Title = "Ready", Content = "Press RightShift to hide or show the UI.", Type = "Success" })

-- Handy at any time from any script:
--   Theme:SetTheme("Purple Neon")
--   Theme:Set("Accent", Color3.fromRGB(255, 90, 120))
--   Theme:SetSetting("CornerRadius", 6)
--   print(Window.Flags.volume)
