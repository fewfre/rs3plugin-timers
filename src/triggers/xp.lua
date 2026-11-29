-- src/triggers/xp.lua — XP gains, for timers that restart on them (the plugin window's
-- "Add XP timer", under the caret button beside "Add timer"): it finishes once
-- you've gone its length without gaining XP, say when AFK skilling stops. A timer
-- with a skill (its `xpSkill`) restarts only on XP in that skill, so combat XP
-- doesn't keep a "fletching stopped" timer going.
--
-- Event.SkillTransmit fires when a skill changes, with its old and new XP and the
-- skill (a SkillType number). Only a rise in XP counts: a level boost or drain
-- changes the gameplay level alone. Gaining XP restarts the timer, and a timer
-- with a skill only on XP in it (seen in the client, Nov 2026). ponytail: whether
-- it fires for every skill at login is unknown (harmless: these timers start over
-- at load anyway), and the `skill` numbers are from the docs, checked in the
-- client for only a few skills.
--
-- Listening only while some timer restarts on XP (`setActive`); the same shape as
-- src/triggers/activity.lua.

local Timers = require("src/timers") -- SKILL_BY_KEY

local M = {}

local SUB = "persistent-timers-xp"

local active = false
local gained = {} -- the skills (SkillType numbers) that gained XP since the last `take`
local any = false -- some XP gain since the last `take`, whatever its skill

local function onSkill(event)
	if (tonumber(event.newXP) or 0) > (tonumber(event.oldXP) or 0) then
		any = true
		local skill = tonumber(event.skill)
		if skill then
			gained[skill] = true
		end
	end
end

-- Listen for XP gains while `on`, else not at all.
function M.setActive(on)
	on = on == true
	if on == active then
		return
	end
	active = on
	gained, any = {}, false
	if on then
		Event.SkillTransmit.Subscribe(SUB, onSkill)
	else
		Event.SkillTransmit.Unsubscribe(SUB)
	end
end

-- Per Event.Logic tick: the skills that gained XP since the last call (a set of
-- SkillType numbers, maybe empty), or nil for no XP gain.
function M.take()
	local was = active and any and gained or nil
	gained, any = {}, false
	return was
end

-- Whether what take() returned restarts timer `t`: any gain for a timer without
-- a skill, else a gain in its skill.
function M.matches(t, skills)
	local skill = t.xpSkill and Timers.SKILL_BY_KEY[t.xpSkill]
	return not skill or skills[skill.id] == true
end

-- PluginShutdown: stop listening (a direct unsubscribe, as AGENTS.md asks).
function M.stop()
	M.setActive(false)
end

return M
