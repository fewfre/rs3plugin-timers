-- src/clock.lua — Wall-clock tracking for catching timers up after time away.
--
-- Pure (no API calls) so spec/clock_spec.lua runs on plain Lua. The sandbox has
-- no `os`; the only wall clock is the game's var.VarPlayer.CLOCK_TIME_DATE_MINUTES,
-- minutes since the Unix epoch, and it only updates while the game clock is shown.
-- main.lua feeds it to observe(), and an exact time from a chat line's timestamp
-- (src/chat_clock.lua) to observeSeconds().
--
-- `wall` is the wall-clock time, in seconds, that the timers have been counted
-- down to: advanced by every logic tick's dt and by every catch-up. It never runs
-- ahead of the real time, so a timer may finish a little late but never early:
--   * at the first reading, the time away is (now's minute start) - (saved wall),
--     and wall becomes the later of the two (plus any ticks already run);
--   * at a minute change, wall is behind by the seconds the ticks didn't cover
--     (at first, how far into the minute we came back): those are added;
--   * a save stores wall itself. Real time is at or past it, so the next
--     session's time away can only come out short, never long.
-- Every reading also catches up on time the logic ticks missed (e.g. a loading
-- screen or a stall).

local M = {}

local MINUTE = 60

---@class Clock
---@field saved number? wall seconds stored by the previous session
---@field wall number? counted-to wall time in seconds; nil until the first reading
---@field ticked number seconds advanced before the first reading

---@param saved number? the value M.saveValue returned last session, if any
---@return Clock
function M.new(saved)
	return { saved = tonumber(saved), wall = nil, ticked = 0 }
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
-- the seconds that running timers should additionally count down: time away on
-- the first reading, otherwise whatever the ticks didn't cover. Never negative,
-- and never moves `wall` back, so readings can come in any order.
---@param c Clock
---@param seconds number?
---@return number
function M.observeSeconds(c, seconds)
	seconds = tonumber(seconds)
	if not seconds or seconds <= 0 then
		return 0 -- not available yet
	end
	if not c.wall then
		if not c.saved then
			c.wall = seconds
			return 0 -- first run: nothing to catch up
		end
		-- Timers already ran for `ticked` seconds of this session before the reading.
		local away = math.max(0, seconds - c.saved - c.ticked)
		-- `wall` must match the time the timers have been counted up to: the saved
		-- time plus everything counted since, or the reading if later. Just the
		-- reading would make the next one count again the seconds since the save
		-- (a reload within the same minute finished timers early).
		c.wall = math.max(seconds, c.saved + c.ticked)
		return away
	end
	if seconds > c.wall then
		local behind = seconds - c.wall
		c.wall = seconds
		return behind
	end
	return 0
end

-- Feed a game clock reading (epoch minutes): it is now at least the minute's start.
---@param c Clock
---@param minute number?
---@return number
function M.observe(c, minute)
	minute = tonumber(minute)
	if not minute or minute <= 0 then
		return 0 -- not transmitted yet
	end
	return M.observeSeconds(c, minute * MINUTE)
end

-- The value to store with the timers (wall seconds), or nil if unknown.
---@param c Clock
---@return number?
function M.saveValue(c)
	if c.wall then
		-- Not "+ a minute to be safe": wall is already at or behind real time, and
		-- the next session builds on what is saved, so padding would push each
		-- short session's save further ahead (timers caught up less and less).
		return c.wall
	end
	if c.saved then
		return c.saved + c.ticked
	end
	return nil
end

return M
