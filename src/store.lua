-- src/store.lua — PersistentDB access: the timer list and the overlay settings.
--
-- The only module that touches PersistentDB, so the model (src/timers.lua) stays
-- pure. Stored values hold only strings, numbers, booleans and tables, the
-- types PersistentDB keeps.

local Timers = require("src/timers")

local M = {}

-- The timers and when they were saved, in one value: one write, so they always
-- match. (Earlier builds kept them under two keys, "persistent-timers" and
-- "persistent-timers-clock", no longer read.)
local TIMERS_KEY = "persistent-timers-saved"
local OVERLAY_KEY = "persistent-timers-overlay"
local DEV_CHAT_KEY = "persistent-timers-dev-chat-access"
local DEV_PC_CLOCK_KEY = "persistent-timers-dev-pc-clock"

-- Default overlay placement, in plugin-layer interface units (top-left area,
-- clear of the minimap/ribbon on the right).
M.OVERLAY_DEFAULTS = {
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
local LAYOUT_NAMES = { list = true, cards = true } -- src/overlay.lua's layouts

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

-- The saved timers (src/timers.lua's Timers.normalise: running ones wait for the
-- time with their end time), and when they were saved (wall seconds) or nil.
function M.loadTimers()
	local stored = PersistentDB:GetStructuredData(TIMERS_KEY)
	if type(stored) ~= "table" then
		return {}, nil
	end
	return Timers.normalise(stored.timers), Timers.finite(stored.savedAt)
end

-- Save the timers: running ones by their end time, `now` + what's left (wall
-- seconds; nil if the time isn't known), and `savedAt` (wall seconds, or nil) with
-- them. PersistentDB keeps numbers as 32-bit floats (seen in the client's store:
-- 34.86 comes back as 34.86000061035156), which near today's Unix time (~1.8e9 s)
-- can only hold multiples of 128 s, so times are stored as strings, which are exact.
-- `nowFor(t)` (optional): a timer's own `now` (Timers.toStored).
function M.saveTimers(list, now, savedAt, nowFor)
	PersistentDB:SetStructuredData(TIMERS_KEY, {
		savedAt = savedAt and string.format("%.3f", savedAt) or nil,
		timers = Timers.toStored(list, now, nowFor),
	})
end

-- Dev plugins only (src/monitors/chat_clock.lua): the plugin window's "Chat access"
-- checkbox, whether chatAccess is granted at every load (else revoked). On until
-- unticked. Not one of the overlay settings: "Reset all settings" keeps it.
-- DORMANT with the chat fallback (src/monitors/chat_clock.lua).
function M.devChatAccess()
	local stored = PersistentDB:GetStructuredData(DEV_CHAT_KEY)
	return not (type(stored) == "table" and stored.on == false)
end

function M.setDevChatAccess(on)
	PersistentDB:SetStructuredData(DEV_CHAT_KEY, { on = on == true })
end

-- Dev plugins only (main.lua readSystemTime): the plugin window's "Use PC clock"
-- checkbox. Unticked, the PC's clock is skipped at load, to test the fallbacks (the
-- game clock, the chat line). On until unticked; "Reset all settings" keeps it.
function M.devPcClock()
	local stored = PersistentDB:GetStructuredData(DEV_PC_CLOCK_KEY)
	return not (type(stored) == "table" and stored.on == false)
end

function M.setDevPcClock(on)
	PersistentDB:SetStructuredData(DEV_PC_CLOCK_KEY, { on = on == true })
end

-- { x, y, width, visible, showHeader, showBorder, layout, compact, columns, opacity, manualHeight, height?,
-- popupX?, popupY?, popupSeconds, masterAlarms, fillColour?, doneColour? }: the overlay panel (columns: the
-- list's columns; opacity: its background, in
-- percent; height: as last set by hand, nil = fit the timers), the finish popup's spot
-- (nil = default, top centre) and how long it stays (0 = until closed), and whether
-- alarms play at master volume, and the bar colours of timers without their own
-- ("RRGGBB", nil = Timers.DEFAULT_FILL / DEFAULT_DONE). Missing or invalid fields take the defaults.
function M.loadOverlay()
	local stored = PersistentDB:GetStructuredData(OVERLAY_KEY)
	local d = M.OVERLAY_DEFAULTS
	if type(stored) ~= "table" then
		return {
			x = d.x,
			y = d.y,
			width = d.width,
			visible = d.visible,
			showHeader = d.showHeader,
			showBorder = d.showBorder,
			layout = d.layout,
			compact = d.compact,
			columns = d.columns,
			opacity = d.opacity,
			manualHeight = d.manualHeight,
			popupSeconds = d.popupSeconds,
			masterAlarms = d.masterAlarms,
		}
	end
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

function M.saveOverlay(settings)
	PersistentDB:SetStructuredData(OVERLAY_KEY, {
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
	})
end

-- Forget the saved settings (overlay, popups, alarms, default colours): loadOverlay() gives the
-- defaults again, as for a fresh install. Timers are kept.
function M.resetOverlay()
	PersistentDB:Delete(OVERLAY_KEY)
end

return M
