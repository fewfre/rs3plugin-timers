-- src/clock.lua — The wall-clock time, as far as the plugin can know it.
--
-- Pure (no API calls) so spec/clock_spec.lua runs on plain Lua. The sandbox has
-- no `os`. The real time comes from, in order:
--   * the PC's clock at load, through Lua (os.time() if the sandbox has it, else
--     math.randomseed(): src/monitors/system_clock.lua), checked with
--     plausibleNow() and fed to observeSeconds(): known at once, to the second;
--   * a chat line's timestamp at login (src/monitors/chat_clock.lua), fed to
--     observeSeconds();
--   * the game's var.VarPlayer.CLOCK_TIME_DATE_MINUTES (minutes since the Unix
--     epoch; it only updates while the game clock is shown, and keeps an old
--     minute while hidden), fed to observe(). Read all along: it also catches up
--     any ticks missed.
-- The rest of this note is for when the first fails: the time waits for the others.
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
-- Known from a game clock reading, now is also before the minute's end: `slack`
-- is how far past `wall` it can be (latest()), down to 0 as the minute runs out,
-- and 0 once the minute changes. A chat line's timestamp is whole seconds, so after
-- one it's at most a second (the PC's clock, through Lua, likewise). End times of
-- timers that counted real ticks are based on it, so they err late too.
-- ponytail: that the chat timestamp is cut to whole seconds (not rounded) isn't
-- confirmed; a second of slack covers either.
-- Seen in the client: after `prl`, WAITING until the minute changed.

local M = {}

local MINUTE = 60

---@class Clock
---@field saved number? wall seconds of the last save, if any
---@field wall number? now in wall seconds; nil until known
---@field ticked number seconds advanced before it was known
---@field hidden boolean the game clock's reading was older than the last save (hidden)
---@field confirming boolean the game clock's reading is the save's own minute: wait for a change
---@field slack number seconds now can be past `wall` (see latest)
---@field firstMinute number? the first game clock reading this load (epoch minutes)

---@param saved number? when the timers were last saved (wall seconds), if ever
---@return Clock
function M.new(saved)
	return { saved = tonumber(saved), wall = nil, ticked = 0, hidden = false, confirming = false, slack = 0,
		firstMinute = nil }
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
		c.slack = math.max(0, c.slack - dt)
	else
		c.ticked = c.ticked + dt
	end
end

-- It is now at least `seconds` (Unix seconds): see observeSeconds. `saveAhead`: the
-- last save is known to be ahead of real time (a clock that was ahead wrote it), so
-- it isn't a floor for `wall`: timers then err late by the difference, once.
local function observeAt(c, seconds, saveAhead)
	if not c.wall then
		c.wall = (c.saved and not saveAhead) and math.max(seconds, c.saved + c.ticked) or seconds
		c.hidden = false
		c.confirming = false
		return 0, true
	end
	if seconds > c.wall then
		-- A game clock reading past `wall` is a minute that just changed: now is its start.
		local behind = seconds - c.wall
		c.wall = seconds
		c.slack = 0
		return behind, false
	end
	return 0, false
end

-- Feed a reading that it is now at least `seconds` (Unix seconds): the time from the
-- PC's clock or a chat line's timestamp, to the second (observe() for the game clock's minutes). Returns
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
	local before = M.latest(c)
	local behind, known = observeAt(c, seconds)
	-- Whole seconds (the timestamp is cut, not rounded): now is before the next one,
	-- and before what was already the latest.
	local latest = seconds + 1
	if before and before < latest then
		latest = before
	end
	c.slack = math.max(0, latest - c.wall)
	return behind, known
end

-- Feed a game clock reading (epoch minutes): it is now at least the minute's start,
-- unless the minute ended before the last save (the clock is hidden: ignored), or
-- is the save's own minute (maybe hidden: ignored until it changes). Once the
-- reading has changed this load, the clock is shown and live: the save's own
-- minute is then current (the save is a floor, as usual), and a minute that ended
-- before the save means the save came from a clock that was ahead (the PC's, set
-- back since): the clock is taken over the save, or the time would stay unknown
-- until real time passed the save.
-- The first reading this load isn't a minute change: with the time already known
-- (the PC's clock), now is somewhere in that minute, so it only narrows `slack`
-- (or, ahead of `wall`, moves `wall` up to the minute's start, with the rest of
-- the minute as slack).
---@param c Clock
---@param minute number?
---@return number behind, boolean known
function M.observe(c, minute)
	minute = tonumber(minute)
	if not minute or minute <= 0 then
		return 0, false -- not transmitted yet
	end
	local first = c.firstMinute == nil
	if first then
		c.firstMinute = minute
	end
	local saveAhead = false
	if not c.wall and c.saved and minute * MINUTE <= c.saved then
		if minute == c.firstMinute then
			c.hidden = (minute + 1) * MINUTE <= c.saved
			c.confirming = not c.hidden
			return 0, false
		end
		-- Changed since the first reading: live. Ended before the save: the save is ahead.
		saveAhead = (minute + 1) * MINUTE <= c.saved
	end
	local behind, known = observeAt(c, minute * MINUTE, saveAhead)
	local minuteEnd = (minute + 1) * MINUTE
	if known then
		c.slack = math.max(0, minuteEnd - c.wall) -- somewhere in this minute
	elseif first and minuteEnd > c.wall then
		-- observeAt took a reading ahead of `wall` for a minute change (slack 0): undo
		c.slack = behind > 0 and minuteEnd - c.wall or math.min(c.slack, minuteEnd - c.wall)
	end
	return behind, known
end

-- The latest now can be (wall seconds), or nil while unknown: `wall` once the
-- minute has changed.
---@param c Clock
---@return number?
function M.latest(c)
	return c.wall and c.wall + c.slack
end

-- A plausible Unix time: 2020 to 2096. Anything else is treated as missing.
M.EPOCH_MIN, M.EPOCH_MAX = 1577836800, 4000000000

-- How far the PC's clock may be off the last save or the game clock's minute
-- before plausibleNow() refuses it.
M.PC_TOLERANCE = 120

-- The longest time away plausibleNow() believes (a year and a day). Mostly against
-- Lua 5.5's hashed seed (src/monitors/system_clock.lua): about half its range is
-- after the last save, but under 1% within this of it. Someone back after longer
-- gets the game clock's time instead, at that first load.
M.PC_MAX_AWAY = 366 * 86400

-- Whether a reading of the PC's clock (src/monitors/system_clock.lua, Unix
-- seconds) can be trusted as now, given the last save (`saved`, wall seconds) and
-- the game clock's reading (`minute`, epoch minutes; nil or 0 if not sent yet).
-- Each by more than PC_TOLERANCE, it's refused:
--   * behind the clock's minute (a hidden clock keeps an old minute, so only
--     behind it is a sign of trouble);
--   * ahead of the clock's minute when that minute is after the save (so the clock
--     is current): a PC clock running ahead, or not a time at all (Lua 5.5's seed
--     is a hash, as likely ahead as behind);
--   * over PC_MAX_AWAY after the save (Lua 5.5's hash, or a PC clock set far ahead);
--   * before the save (a PC clock set back). Even when the game clock's minute
--     agrees with it (the save came from a clock that was ahead, since corrected),
--     at load that minute can't be told from a hidden clock's old one: then the
--     game clock gives the time once its minute changes, which shows it's live
--     (observe).
-- Returns true, or false and why.
---@param seconds number?
---@param saved number?
---@param minute number?
---@return boolean ok, string? why
function M.plausibleNow(seconds, saved, minute)
	seconds = tonumber(seconds)
	if not seconds or seconds ~= seconds or seconds < M.EPOCH_MIN or seconds > M.EPOCH_MAX then
		return false, "not a plausible time: " .. tostring(seconds)
	end
	minute = tonumber(minute)
	local start = minute and minute > 0 and minute * MINUTE or nil
	if start and seconds < start - M.PC_TOLERANCE then
		return false, string.format("%.0f s behind the game clock", start - seconds)
	end
	-- Current: after the save (with no save, a hidden clock's old minute can't be told apart)
	local current = start and saved and start > saved
	if current and seconds > start + MINUTE + M.PC_TOLERANCE then
		return false, string.format("%.0f s ahead of the game clock", seconds - start - MINUTE)
	end
	if saved and seconds > saved + M.PC_MAX_AWAY then
		return false, string.format("%.0f days after the last save", (seconds - saved) / 86400)
	end
	if saved and seconds < saved - M.PC_TOLERANCE then
		return false, string.format("%.0f s before the last save", saved - seconds)
	end
	return true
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
