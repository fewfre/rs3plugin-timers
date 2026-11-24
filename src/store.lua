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
local DEV_GRANT_KEY = "persistent-timers-dev-chat-grant"

-- Default overlay placement, in plugin-layer interface units (top-left area,
-- clear of the minimap/ribbon on the right).
M.OVERLAY_DEFAULTS = {
	x = 40,
	y = 120,
	width = 300,
	visible = true,
	showHeader = true,
	layout = "list",
	columnWidth = 0, -- the column list's column width (columns near it); 0 = one column
	popupSeconds = 5,
	masterAlarms = false,
	opacity = 60, -- the overlay's background, in percent
	manualHeight = false, -- the overlay's height set by hand (else it fits its timers)
}
local LAYOUT_NAMES = { list = true, row = true, compact = true } -- src/overlay.lua's layouts

-- The plugin window's column width slider: COLUMN_MIN to COLUMN_MAX in
-- COLUMN_STEP steps, and one step more for one column (stored as 0). COLUMN_MIN is
-- src/overlay.lua's COLUMN_MIN_W, the narrowest a column gets.
M.COLUMN_MIN = 200
M.COLUMN_MAX = 800
M.COLUMN_STEP = 20
M.COLUMN_ONE_STOP = M.COLUMN_MAX + M.COLUMN_STEP -- the slider's last stop: one column

-- A valid column width: 0 (one column) for 0 or less, or anything past
-- COLUMN_MAX; else COLUMN_MIN to COLUMN_MAX in COLUMN_STEP steps. nil if `value`
-- isn't a number.
function M.columnWidth(value)
	local n = tonumber(value)
	if not n or n ~= n then
		return nil
	end
	if n <= 0 or n > M.COLUMN_MAX then
		return 0
	end
	n = math.max(M.COLUMN_MIN, n)
	return M.COLUMN_MIN + math.floor((n - M.COLUMN_MIN) / M.COLUMN_STEP + 0.5) * M.COLUMN_STEP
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
	return Timers.normalise(stored.timers), tonumber(stored.savedAt)
end

-- Save the timers: running ones by their end time, `now` + what's left (wall
-- seconds; nil if the time isn't known), and `savedAt` (wall seconds, or nil) with
-- them. PersistentDB keeps numbers as 32-bit floats (seen in the client's store:
-- 34.86 comes back as 34.86000061035156), which near today's Unix time (~1.8e9 s)
-- can only hold multiples of 128 s, so times are stored as strings, which are exact.
function M.saveTimers(list, now, savedAt)
	PersistentDB:SetStructuredData(TIMERS_KEY, {
		savedAt = savedAt and string.format("%.3f", savedAt) or nil,
		timers = Timers.toStored(list, now),
	})
end

-- Dev plugins only (src/chat_clock.lua): whether chatAccess was self-granted once.
function M.devChatGrantDone()
	local stored = PersistentDB:GetStructuredData(DEV_GRANT_KEY)
	return type(stored) == "table" and stored.done == true
end

function M.markDevChatGrantDone()
	if not M.devChatGrantDone() then
		PersistentDB:SetStructuredData(DEV_GRANT_KEY, { done = true })
	end
end

-- { x, y, width, visible, showHeader, layout, columnWidth, opacity, manualHeight, height?,
-- popupX?, popupY?, popupSeconds, masterAlarms }: the overlay panel (columnWidth: the
-- column list's column width, 0 = one column; opacity: its background, in
-- percent; height: as last set by hand, nil = fit the timers), the finish popup's spot
-- (nil = default, top centre) and how long it stays (0 = until closed), and whether
-- alarms play at master volume. Missing or invalid fields take the defaults.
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
			layout = d.layout,
			columnWidth = d.columnWidth,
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
		layout = LAYOUT_NAMES[stored.layout] and stored.layout or d.layout,
		columnWidth = M.columnWidth(stored.columnWidth) or d.columnWidth,
		opacity = M.opacity(stored.opacity) or d.opacity,
		manualHeight = stored.manualHeight == true,
		height = tonumber(stored.height),
		popupX = tonumber(stored.popupX),
		popupY = tonumber(stored.popupY),
		popupSeconds = M.popupSeconds(stored.popupSeconds) or d.popupSeconds,
		masterAlarms = stored.masterAlarms == true,
	}
end

function M.saveOverlay(settings)
	PersistentDB:SetStructuredData(OVERLAY_KEY, {
		x = settings.x,
		y = settings.y,
		width = settings.width,
		visible = settings.visible,
		showHeader = settings.showHeader ~= false,
		layout = settings.layout,
		columnWidth = settings.columnWidth,
		opacity = settings.opacity,
		manualHeight = settings.manualHeight == true,
		height = settings.height,
		popupX = settings.popupX,
		popupY = settings.popupY,
		popupSeconds = settings.popupSeconds,
		masterAlarms = settings.masterAlarms == true,
	})
end

return M
