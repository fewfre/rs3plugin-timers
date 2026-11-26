-- src/clock.lua — The wall-clock time, as far as the plugin can know it.
--
-- Pure (no API calls) so spec/clock_spec.lua runs on plain Lua. The sandbox has
-- no `os`. The real time comes from the game's var.VarPlayer.CLOCK_TIME_DATE_MINUTES
-- (minutes since the Unix epoch; it only updates while the game clock is shown,
-- and keeps an old minute while hidden), fed to observe(), and from a chat line's
-- timestamp at login (src/monitors/chat_clock.lua), fed to observeSeconds().
--
-- `wall` is now, in Unix seconds, once known: set by the first good reading, then
-- advanced by every logic tick (Event.Logic keeps real time) and by any later
-- reading past it. It never runs ahead of the real time, so timers may finish a
-- little late but never early:
--   * a reading is the start of its minute (or the chat line's exact second), and
--     now is also at least the last save (`saved`) plus the ticks since load, so
--     wall starts at the later of the two;
--   * at each minute change, wall moves up to the minute's start if it's behind
--     (at first, by how far into the minute we came back): `behind` is returned,
--     for running timers to count down too.
-- A game clock reading whose minute ended before the last save can't be current:
-- the clock was hidden (`hidden`), and the time stays unknown until it changes.
-- One in the save's own minute might be current (a quick relog) or kept from when
-- the clock was hidden that minute: the time stays unknown until the minute
-- changes (`confirming`), at most a minute while the clock is shown.
-- Seen in the client: after `prl`, WAITING until the minute changed.

local M = {}

local MINUTE = 60

---@class Clock
---@field saved number? wall seconds of the last save, if any
---@field wall number? now in wall seconds; nil until known
---@field ticked number seconds advanced before it was known
---@field hidden boolean the game clock's reading was older than the last save (hidden)
---@field confirming boolean the game clock's reading is the save's own minute: wait for a change

---@param saved number? when the timers were last saved (wall seconds), if ever
---@return Clock
function M.new(saved)
	return { saved = tonumber(saved), wall = nil, ticked = 0, hidden = false, confirming = false }
end

-- Whether the time is known.
---@param c Clock
function M.known(c)
	return c.wall ~= nil
end

-- Advance by one logic tick.
---@param c Clock
---@param dt number seconds
function M.advance(c, dt)
	if c.wall then
		c.wall = c.wall + dt
	else
		c.ticked = c.ticked + dt
	end
end

-- Feed a reading that it is now at least `seconds` (Unix seconds): the exact time
-- from a chat line's timestamp, or a minute's start from the game clock. Returns
-- the seconds running timers should count down for what the ticks didn't cover
-- (0 the first time), and true when this reading made the time known. Never moves
-- `wall` back, so readings can come in any order.
---@param c Clock
---@param seconds number?
---@return number behind, boolean known
function M.observeSeconds(c, seconds)
	seconds = tonumber(seconds)
	if not seconds or seconds <= 0 then
		return 0, false -- not available yet
	end
	if not c.wall then
		c.wall = c.saved and math.max(seconds, c.saved + c.ticked) or seconds
		c.hidden = false
		c.confirming = false
		return 0, true
	end
	if seconds > c.wall then
		local behind = seconds - c.wall
		c.wall = seconds
		return behind, false
	end
	return 0, false
end

-- Feed a game clock reading (epoch minutes): it is now at least the minute's start,
-- unless the minute ended before the last save (the clock is hidden: ignored), or
-- is the save's own minute (maybe hidden: ignored until it changes).
---@param c Clock
---@param minute number?
---@return number behind, boolean known
function M.observe(c, minute)
	minute = tonumber(minute)
	if not minute or minute <= 0 then
		return 0, false -- not transmitted yet
	end
	if not c.wall and c.saved and minute * MINUTE <= c.saved then
		c.hidden = (minute + 1) * MINUTE <= c.saved
		c.confirming = not c.hidden
		return 0, false
	end
	return M.observeSeconds(c, minute * MINUTE)
end

-- The time to store as the save's (wall seconds), or nil if never known: now, or
-- the last save plus the ticks since, which real time is at or past.
---@param c Clock
---@return number?
function M.saveValue(c)
	if c.wall then
		return c.wall
	end
	if c.saved then
		return c.saved + c.ticked
	end
	return nil
end

return M
