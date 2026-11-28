-- src/triggers/activity.lua — Player activity, for timers that restart on it (the plugin
-- window's "Add logout timer", under the caret button beside "Add timer"), and the
-- game's idle logout length.
--
-- The game logs an idle player out to the lobby (out of combat) after a hidden
-- timer runs out. Per the RS3 wiki it restarts on clicks, on moving the cursor
-- within the game window (even while the window isn't focused) and on key
-- presses while it is. What the plugin can see, checked in the client (Nov 2026)
-- with a dev probe:
--   * key presses: Event.KeyDown, also while typing in chat;
--   * clicks that do something: Event.MiniMenuEntrySelected, plain left-clicks
--     included ("Walk here");
--   * the cursor moving within the game window: Mouse.GetPosition, polled each
--     tick, also while the window isn't focused. Camera drags and clicks on empty
--     interface space show up only as this movement.
-- Left idle (the window unfocused, nothing touched), the beta logged out 903 s
-- after the last cursor movement, with LOGOUT_TIMER_MINUTES at 15. A click or
-- camera drag without moving the cursor resets the game's timer but isn't seen
-- here: the warning then comes early, never late.
--
-- Listening only while some timer restarts on activity (`setActive`).

local M = {}

local SUB = "persistent-timers-activity"
local LOGOUT_VAR = "LOGOUT_TIMER_MINUTES"

local active = false
local seen = false -- activity since the last `take`
local lastMouse -- { x, y }

local function mark()
	seen = true
end

-- The game's idle logout, in minutes: 5, plus 5 for members and 5 with a Jagex
-- Account (the wiki); 15 read in the client. nil while it can't be read, or reads 0
-- (it does once logging out has begun).
function M.logoutMinutes()
	local ok, value = pcall(function()
		return var.VarPlayer[LOGOUT_VAR].value
	end)
	if ok and math.type(value) == "integer" and value > 0 then
		return value
	end
	return nil
end

-- Listen for activity while `on`, else not at all.
function M.setActive(on)
	on = on == true
	if on == active then
		return
	end
	active = on
	seen, lastMouse = false, nil
	if on then
		Event.KeyDown.Subscribe(SUB, mark)
		Event.MiniMenuEntrySelected.Subscribe(SUB, mark)
	else
		Event.KeyDown.Unsubscribe(SUB)
		Event.MiniMenuEntrySelected.Unsubscribe(SUB)
	end
end

-- Per Event.Logic tick: whether there was activity since the last call.
function M.take()
	if not active then
		return false
	end
	local ok, pos = pcall(Mouse.GetPosition)
	if ok and pos then
		if lastMouse and (pos.x ~= lastMouse.x or pos.y ~= lastMouse.y) then
			seen = true
		end
		lastMouse = { x = pos.x, y = pos.y }
	end
	local was = seen
	seen = false
	return was
end

-- PluginShutdown: stop listening (direct unsubscribes, as AGENTS.md asks).
function M.stop()
	M.setActive(false)
end

return M
