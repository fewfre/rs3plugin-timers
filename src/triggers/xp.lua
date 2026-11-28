-- src/triggers/xp.lua — XP gains, for timers that restart on them (the plugin window's
-- "Add XP timer", under the caret button beside "Add timer"): it finishes once
-- you've gone its length without gaining XP, say when AFK skilling stops.
--
-- Event.SkillTransmit fires when a skill changes, with its old and new XP. Only a
-- rise in XP counts: a level boost or drain changes the gameplay level alone.
-- Gaining XP restarts the timer (seen in the client, Nov 2026). ponytail: whether
-- it fires for every skill at login is unknown (harmless: these timers start over
-- at load anyway).
--
-- Listening only while some timer restarts on XP (`setActive`); the same shape as
-- src/triggers/activity.lua.

local M = {}

local SUB = "persistent-timers-xp"

local active = false
local seen = false -- an XP gain since the last `take`

local function onSkill(event)
	if (tonumber(event.newXP) or 0) > (tonumber(event.oldXP) or 0) then
		seen = true
	end
end

-- Listen for XP gains while `on`, else not at all.
function M.setActive(on)
	on = on == true
	if on == active then
		return
	end
	active = on
	seen = false
	if on then
		Event.SkillTransmit.Subscribe(SUB, onSkill)
	else
		Event.SkillTransmit.Unsubscribe(SUB)
	end
end

-- Per Event.Logic tick: whether XP was gained since the last call.
function M.take()
	local was = active and seen
	seen = false
	return was
end

-- PluginShutdown: stop listening (a direct unsubscribe, as AGENTS.md asks).
function M.stop()
	M.setActive(false)
end

return M
