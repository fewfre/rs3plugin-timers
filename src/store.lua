-- src/store.lua — PersistentDB access: the timer list and the overlay settings.
--
-- The only module that touches PersistentDB, so the model (src/timers.lua) stays
-- pure. Stored values hold only strings, numbers, booleans and tables, the
-- types PersistentDB keeps.

local Timers = require("src/timers")

local M = {}

local TIMERS_KEY = "persistent-timers"
local OVERLAY_KEY = "persistent-timers-overlay"
local CLOCK_KEY = "persistent-timers-clock"
local DEV_GRANT_KEY = "persistent-timers-dev-chat-grant"

-- Default overlay placement, in plugin-layer interface units (top-left area,
-- clear of the minimap/ribbon on the right).
M.OVERLAY_DEFAULTS = {
	x = 40,
	y = 120,
	width = 300,
	visible = true,
	showHeader = true,
	layout = "column",
	popupSeconds = 5,
	masterAlarms = false,
	opacity = 60, -- the overlay's background, in percent
	manualHeight = false, -- the overlay's height set by hand (else it fits its timers)
}
local LAYOUT_NAMES = { column = true, multi = true, row = true, compact = true } -- src/overlay.lua's layouts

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
function M.popupSeconds(value)
	local n = tonumber(value)
	if not n or n < 0 or n ~= math.floor(n) then
		return nil
	end
	return n
end

function M.loadTimers()
	return Timers.normalise(PersistentDB:GetStructuredData(TIMERS_KEY))
end

-- `wall` (wall-clock seconds, from src/clock.lua) is when the list was saved, so the
-- next session can count down the time away. nil leaves the stored time as is.
--
-- PersistentDB keeps numbers as 32-bit floats (seen in the client's store: 34.86
-- comes back as 34.86000061035156), which near today's Unix time (~1.8e9 s) can
-- only hold multiples of 128 s. So `wall` is stored as a string, which is exact;
-- loadClock reads either form. (Timer seconds are small enough for floats.)
function M.saveTimers(list, wall)
	PersistentDB:SetStructuredData(TIMERS_KEY, list)
	if wall then
		PersistentDB:SetStructuredData(CLOCK_KEY, { wall = string.format("%.3f", wall) })
	end
end

-- Wall-clock seconds of the last save, or nil.
function M.loadClock()
	local stored = PersistentDB:GetStructuredData(CLOCK_KEY)
	return type(stored) == "table" and tonumber(stored.wall) or nil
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

-- { x, y, width, visible, showHeader, layout, opacity, manualHeight, height?, popupX?,
-- popupY?, popupSeconds, masterAlarms }: the overlay panel (opacity: its background, in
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
