-- src/settings.lua — The plugin's settings: their defaults and what's valid (no API calls).
--
-- One table, app.overlaySettings: the overlay, the finish popup, alarms and the
-- default bar colours (the plugin window's options). Pure, so the rules are the
-- same for what's loaded (src/store.lua) and what the plugin window sets (main.lua's
-- actions). Stored values hold only strings, numbers, booleans and tables, the
-- types PersistentDB keeps.

local Timers = require("src/timers") -- cleanColour

local M = {}

-- Default overlay placement, in plugin-layer interface units (top-left area,
-- clear of the minimap/ribbon on the right).
M.DEFAULTS = {
	x = 60,
	y = 60,
	width = 300,
	visible = true,
	showHeader = true,
	showBorder = true, -- the overlay's frame (off: faint, only while it can be moved or resized)
	layout = "list", -- or "cards"
	compact = false, -- the smaller version of the layout
	columns = 10, -- the list's most columns: more show as the overlay widens, up to it
	popupSeconds = 5,
	masterAlarms = false,
	opacity = 60, -- the overlay's background, in percent
	manualHeight = false, -- the overlay's height set by hand (else it fits its timers)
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

-- A valid popup duration: a whole number of seconds >= 0 (0 = until closed), or nil.
-- An integer, so it shows as "5", not "5.0": PersistentDB hands numbers back as floats.
function M.popupSeconds(value)
	local n = tonumber(value)
	if not n or n < 0 or n ~= math.floor(n) then
		return nil
	end
	return math.tointeger(n) -- nil for inf
end

-- The settings from what was stored (nil or anything else: the defaults):
-- { x, y, width, visible, showHeader, showBorder, layout, compact, columns, opacity,
-- manualHeight, height?, popupX?, popupY?, popupSeconds, masterAlarms, fillColour?,
-- doneColour? }: the overlay panel (columns: the list's columns; opacity: its
-- background, in percent; height: as last set by hand, nil = fit the timers), the
-- finish popup's spot (nil = default, top centre) and how long it stays (0 = until
-- closed), whether alarms play at master volume, and the bar colours of timers
-- without their own ("RRGGBB", nil = src/ui/colour.lua's DEFAULT_FILL / DEFAULT_DONE).
-- Missing or invalid fields take the defaults.
function M.fromStored(stored)
	if type(stored) ~= "table" then
		stored = {}
	end
	local d = M.DEFAULTS
	return {
		x = tonumber(stored.x) or d.x,
		y = tonumber(stored.y) or d.y,
		width = tonumber(stored.width) or d.width,
		visible = stored.visible ~= false,
		showHeader = stored.showHeader ~= false,
		showBorder = stored.showBorder ~= false,
		layout = LAYOUT_NAMES[stored.layout] and stored.layout or d.layout,
		compact = stored.compact == true,
		columns = M.columns(stored.columns) or d.columns,
		opacity = M.opacity(stored.opacity) or d.opacity,
		manualHeight = stored.manualHeight == true,
		height = tonumber(stored.height),
		popupX = tonumber(stored.popupX),
		popupY = tonumber(stored.popupY),
		popupSeconds = M.popupSeconds(stored.popupSeconds) or d.popupSeconds,
		masterAlarms = stored.masterAlarms == true,
		fillColour = Timers.cleanColour(stored.fillColour),
		doneColour = Timers.cleanColour(stored.doneColour),
	}
end

-- The settings as stored: only the fields above, in the types PersistentDB keeps.
function M.toStored(settings)
	return {
		x = settings.x,
		y = settings.y,
		width = settings.width,
		visible = settings.visible,
		showHeader = settings.showHeader ~= false,
		showBorder = settings.showBorder ~= false,
		layout = settings.layout,
		compact = settings.compact == true,
		columns = settings.columns,
		opacity = settings.opacity,
		manualHeight = settings.manualHeight == true,
		height = settings.height,
		popupX = settings.popupX,
		popupY = settings.popupY,
		popupSeconds = settings.popupSeconds,
		masterAlarms = settings.masterAlarms == true,
		fillColour = Timers.cleanColour(settings.fillColour),
		doneColour = Timers.cleanColour(settings.doneColour),
	}
end

return M
