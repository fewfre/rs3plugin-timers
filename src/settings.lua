-- src/settings.lua — The plugin's settings: their defaults and what's valid (no API calls).
--
-- One table, app.settings: the overlay, the finish popup, alarms, and the
-- default bar colours (the plugin window's options). Pure, so the rules are the
-- same for what's loaded (src/store.lua) and what the plugin window sets
-- (src/settings_actions.lua). Stored values hold only strings, numbers, booleans,
-- and tables, the types PersistentDB keeps.

local Timers = require("src/timers") -- cleanColour

local M = {}

---@class Settings
---@field overlayX number the overlay's spot, in plugin-layer interface units
---@field overlayY number
---@field overlayWidth number
---@field overlayHeight number? as last set by hand (nil: fit the timers)
---@field overlayVisible boolean
---@field overlayHeader boolean its header (the buttons) shown
---@field overlayBorder boolean its frame shown (off: faint, only while it can be moved or resized)
---@field overlayLayout string "list" or "cards" (src/ui/overlay/layout.lua)
---@field overlayCompact boolean the smaller version of the layout
---@field overlayColumns integer the list's most columns: more show as the overlay widens, up to it
---@field overlayOpacity integer its background, in percent
---@field overlayManualHeight boolean its height set by hand (else it fits its timers)
---@field popupX number? the finish popup's spot (nil: the default, top centre)
---@field popupY number?
---@field popupSeconds integer how long the finish popup stays (0: until closed)
---@field alarmVolume "game"|"full"|"custom" how alarms and previews play (Settings.ALARM_VOLUMES)
---@field customVolume integer "custom": their volume, in percent (CUSTOM_VOLUME_STEP steps)
---@field repeatSoundSeconds integer how often "Repeat sound until dismissed" plays the alarm again
---@field defaultFillColour string? "RRGGBB", running timers without their own (nil: Colour.DEFAULT_FILL)
---@field defaultDoneColour string? "RRGGBB", finished timers without their own (nil: Colour.DEFAULT_DONE)

-- The defaults. The overlay's spot is in plugin-layer interface units: the top-left
-- area, clear of the minimap/ribbon on the right.
M.DEFAULTS = {
	overlayX = 60,
	overlayY = 60,
	overlayWidth = 300,
	overlayVisible = true,
	overlayHeader = true,
	overlayBorder = true,
	overlayLayout = "list",
	overlayCompact = false,
	overlayColumns = 10,
	overlayOpacity = 60,
	overlayManualHeight = false,
	popupSeconds = 5,
	alarmVolume = "game",
	customVolume = 100,
	repeatSoundSeconds = 5,
}
local LAYOUT_NAMES = { list = true, cards = true } -- src/ui/overlay/layout.lua's layouts

-- The plugin window's max columns slider: 1 to COLUMNS_MAX.
M.COLUMNS_MAX = 10

-- A valid number of columns: a whole number, 1 to COLUMNS_MAX (rounded and held
-- in range), or nil if `value` isn't a number.
function M.columns(value)
	local n = tonumber(value)
	if not n or n ~= n then
		return nil
	end
	return math.tointeger(math.max(1, math.min(M.COLUMNS_MAX, math.floor(n + 0.5))))
end

-- The plugin window's opacity slider moves in these steps.
M.OPACITY_STEP = 5

-- A valid overlay background opacity: a percentage, 0 to 100, in OPACITY_STEP
-- steps (rounded to the nearest and held in range, so it always matches a slider
-- position), or nil if `value` isn't a number.
function M.opacity(value)
	local n = tonumber(value)
	if not n or n ~= n then
		return nil
	end
	n = math.max(0, math.min(100, n))
	return math.floor(n / M.OPACITY_STEP + 0.5) * M.OPACITY_STEP
end

-- How alarms and previews can play (src/sound/controller.lua): "game", as the
-- game's own sound effects; "full", at the game's master volume; "custom", at their
-- custom volume (customVolume). A set: the plugin window's AUDIO_CHOICES gives their order.
M.ALARM_VOLUMES = { game = true, full = true, custom = true }

-- The plugin window's custom volume slider moves in these steps.
M.CUSTOM_VOLUME_STEP = 5

-- A valid custom volume: a percentage, 0 to 100, in CUSTOM_VOLUME_STEP steps (rounded
-- and held in range, as the opacity is), or nil if `value` isn't a number.
function M.customVolume(value)
	local n = tonumber(value)
	if not n or n ~= n then
		return nil
	end
	n = math.max(0, math.min(100, n))
	return math.tointeger(math.floor(n / M.CUSTOM_VOLUME_STEP + 0.5) * M.CUSTOM_VOLUME_STEP)
end

-- "Repeat sound until dismissed" plays the alarm again every REPEAT_SOUND_MIN to
-- REPEAT_SOUND_MAX seconds (the plugin window's slider). Shorter, a longer game sound
-- would run into itself; longer, it no longer nags.
M.REPEAT_SOUND_MIN = 2
M.REPEAT_SOUND_MAX = 60

-- A valid repeat interval: whole seconds, REPEAT_SOUND_MIN to REPEAT_SOUND_MAX
-- (rounded and held in range), or nil if `value` isn't a number.
function M.repeatSoundSeconds(value)
	local n = tonumber(value)
	if not n or n ~= n then
		return nil
	end
	n = math.max(M.REPEAT_SOUND_MIN, math.min(M.REPEAT_SOUND_MAX, math.floor(n + 0.5)))
	return math.tointeger(n)
end

-- A valid popup duration: a whole number of seconds >= 0 (0 = until closed), or nil.
-- An integer, so it shows as "5", not "5.0": PersistentDB hands numbers back as floats.
function M.popupSeconds(value)
	local n = tonumber(value)
	if not n or n < 0 or n ~= math.floor(n) then
		return nil
	end
	return math.tointeger(n) -- nil for inf
end

-- The settings from what was stored (nil or anything else: the defaults). Missing
-- or invalid fields take the defaults.
---@return Settings
function M.fromStored(stored)
	if type(stored) ~= "table" then
		stored = {}
	end
	local d = M.DEFAULTS
	return {
		overlayX = tonumber(stored.overlayX) or d.overlayX,
		overlayY = tonumber(stored.overlayY) or d.overlayY,
		overlayWidth = tonumber(stored.overlayWidth) or d.overlayWidth,
		overlayHeight = tonumber(stored.overlayHeight),
		overlayVisible = stored.overlayVisible ~= false,
		overlayHeader = stored.overlayHeader ~= false,
		overlayBorder = stored.overlayBorder ~= false,
		overlayLayout = LAYOUT_NAMES[stored.overlayLayout] and stored.overlayLayout or d.overlayLayout,
		overlayCompact = stored.overlayCompact == true,
		overlayColumns = M.columns(stored.overlayColumns) or d.overlayColumns,
		overlayOpacity = M.opacity(stored.overlayOpacity) or d.overlayOpacity,
		overlayManualHeight = stored.overlayManualHeight == true,
		popupX = tonumber(stored.popupX),
		popupY = tonumber(stored.popupY),
		popupSeconds = M.popupSeconds(stored.popupSeconds) or d.popupSeconds,
		alarmVolume = M.ALARM_VOLUMES[stored.alarmVolume] and stored.alarmVolume or d.alarmVolume,
		customVolume = M.customVolume(stored.customVolume) or d.customVolume,
		repeatSoundSeconds = M.repeatSoundSeconds(stored.repeatSoundSeconds) or d.repeatSoundSeconds,
		defaultFillColour = Timers.cleanColour(stored.defaultFillColour),
		defaultDoneColour = Timers.cleanColour(stored.defaultDoneColour),
	}
end

-- The settings as stored: only the fields above, in the types PersistentDB keeps.
---@param settings Settings
function M.toStored(settings)
	return {
		overlayX = settings.overlayX,
		overlayY = settings.overlayY,
		overlayWidth = settings.overlayWidth,
		overlayHeight = settings.overlayHeight,
		overlayVisible = settings.overlayVisible,
		overlayHeader = settings.overlayHeader ~= false,
		overlayBorder = settings.overlayBorder ~= false,
		overlayLayout = settings.overlayLayout,
		overlayCompact = settings.overlayCompact == true,
		overlayColumns = settings.overlayColumns,
		overlayOpacity = settings.overlayOpacity,
		overlayManualHeight = settings.overlayManualHeight == true,
		popupX = settings.popupX,
		popupY = settings.popupY,
		popupSeconds = settings.popupSeconds,
		alarmVolume = settings.alarmVolume,
		customVolume = settings.customVolume,
		repeatSoundSeconds = settings.repeatSoundSeconds,
		defaultFillColour = Timers.cleanColour(settings.defaultFillColour),
		defaultDoneColour = Timers.cleanColour(settings.defaultDoneColour),
	}
end

return M
