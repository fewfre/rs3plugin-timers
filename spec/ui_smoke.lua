-- Headless smoke test: runs main.lua against a mock of the RS3 plugin API and
-- PrettyUI 1.3.0. From the plugin root:  lua spec/ui_smoke.lua
--
-- The mock (spec/smoke/mock.lua) models client behaviour found in the beta client,
-- so regressions show up here first. The checks are split by area into
-- spec/smoke/*.lua, run here in order: each is its own chunk (Lua allows 200
-- locals per function, which one file reached), sharing the mock's globals. Later
-- areas don't rely on earlier ones' state beyond the mock's, but run them through
-- this file, not alone.

dofile("spec/smoke/mock.lua")
-- Count the guard.runs under way, for the mock's check that no unsubscribe runs in one.
local guard = require("src/guard")
local run = guard.run
---@diagnostic disable-next-line: duplicate-set-field
guard.run = function(...)
	GUARD_DEPTH = GUARD_DEPTH + 1
	local ok = run(...)
	GUARD_DEPTH = GUARD_DEPTH - 1
	return ok
end
for _, area in ipairs({
	"walkthrough", -- the first load, end to end
	"catch_up", -- time logged out, from the game clock
	"missing_alarms",
	"chat_clock", -- the exact catch-up from the chat line
	"pc_clock", -- the time at load from the PC's clock (math.randomseed)
	"overlay_layouts", -- layouts, scrollbar, height, the countdown's width
	"audio", -- the Audio choice: game, full, or custom volume
	"overlay_lock_opacity", -- the interface lock, dragging, opacity, and border
	"overlay_layer", -- the clock warning's place, an unloaded plugin layer
	"popup", -- the finish popup across reloads
	"dev", -- dev logging and "Reset all settings"
	"colours", -- bar colours and the buff bar
	"timer_kinds", -- logout and XP timers
	"editor",
	"repeat", -- Repeat and the repeated sound
	"bulk", -- the plugin window's bulk actions
	"alarms", -- a time of day, daily or weekly
	"stopwatch",
	"guards", -- a PrettyUI internal that changed: only its part drops out
	"no_timers", -- last: it unsets prettyui
}) do
	dofile("spec/smoke/" .. area .. ".lua")
	-- A guarded part that failed (src/guard.lua) carries on quietly: fail here instead.
	for name, err in pairs(guard.failures) do
		error(area .. ": " .. name .. " failed: " .. err, 0)
	end
end
