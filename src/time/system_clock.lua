-- src/time/system_clock.lua — The time at load from the PC's clock, through Lua.
--
-- The primary time source. Lua's own way is os.time(), used if it's there, but the
-- client's sandbox has no `os` (nil, Nov 2026; Jagex's docs don't mention it).
-- So, in its place, Lua 5.4's math.randomseed(), called with no arguments, which
-- reseeds the random generator from the C library's time(NULL), the Unix time in
-- whole seconds, and returns the seeds it used: the first is that time.
-- os.time() is checked first in case the client ever offers it: the manual
-- promises it's the current time, it would survive a move to Lua 5.5 (below), and
-- it doesn't reseed anything. Only a plausible Unix time from it is taken (a stub
-- giving 0 or milliseconds falls through to math.randomseed()).
-- ponytail: the os.time() route is never seen in the client (it has no `os`).
--
-- Where this comes from (all checked, Nov 2026):
--   * Lua 5.4's source, lmathlib.c: randseed() sets `seed1 = (lua_Unsigned)time(NULL)`
--     (its comment: "use the current time and the address of 'L'"), and
--     math_randomseed() returns both seeds ("return 2; /* return seeds */"). The
--     same in 5.4.0 (June 2020), 5.4.2, 5.4.3, 5.4.4 and 5.4.8. Lua 5.3's returned
--     nothing.
--   * The Lua 5.4 reference manual (§6.7, math.randomseed) documents the return
--     ("returns the two seed components that were effectively used"), but not that
--     the seed is the time: it says only "a weak attempt for randomness". So the
--     time is an implementation detail of the reference Lua, not a promise.
--   * The client runs Lua 5.4.8 ("The API uses Lua version 5.4.8", the official
--     docs' getting-started page), with the standard `math` library and without
--     `os`, `io` and `debug` (UberMouse/rsplugins docs/api-concepts.md, MIT).
--   * In the client (a dev probe, Nov 2026): it returned an integer that matched a
--     chat line's timestamp to the second, fell inside the game clock's minute,
--     and a minute later had moved on by exactly the 3,000 logic ticks between.
--     So it reads the same PC clock as the chat timestamp.
--   * Lua 5.5 (Dec 2025) changed it: the seed is luaL_makeseed(), a 32-bit hash of
--     the time and an address, so the value is no longer the time. Should the
--     client move to 5.5, this must not be trusted, and read()'s `_VERSION` check
--     is what stops it. src/time/sync.lua's check of the value (Clock.plausibleNow) is only
--     a backstop: a hash is anywhere from 0 to about 4.29e9, and it's refused when
--     it's before 2020, before the last save, over a year after it, or off a shown,
--     current game clock; with no save and the game clock hidden, a hash after 2020
--     could pass. (A 5.5 build that redefines luai_makeseed as plain time(NULL)
--     would be refused here though it works: the game clock and chat line then.)
--
-- Side effects and limits:
--   * Calling it reseeds Lua's math.random generator. The new seed is the same
--     kind Lua makes at startup (time and an address), so randomness is much the
--     same: only a plugin that seeded it with a fixed number for a repeatable
--     sequence would see its sequence change, and two reseeds in the same second
--     on the same Lua state give the same sequence again. It's read once per load.
--     The API's own random(min, max) is separate.
--     ponytail: that the generator is shared by every plugin isn't seen in the
--     client (rsplugins' notes find the stdlib table shared).
--   * It's the PC's clock: wrong if that clock is wrong. time(NULL) is UTC, so time
--     zones and daylight saving don't move it. Only the difference between a save
--     and the next load matters, so an error that stays the same does nothing,
--     unless it's over 2 minutes off the game clock: then the PC's clock is refused
--     at loads where the game clock can tell (shown: behind it; shown and current:
--     ahead of it), and those loads use the game clock instead, so timers move by
--     the difference. A clock changed while logged out moves timers by as much (set
--     back past the save, or over a year ahead of it, Clock.plausibleNow refuses it).
--   * Moderation: Jagex left `os` out of the sandbox (their docs don't say why),
--     and reading the time through math.randomseed() works around that. A reviewer
--     could refuse it, or Jagex could change the function; then this returns nil or
--     a refused value, and the game clock (and the dormant chat line,
--     src/time/chat_clock.lua) take over.

local Clock = require("src/time/clock") -- EPOCH_MIN / EPOCH_MAX (pure)

local M = {}

-- The Lua version whose math.randomseed() is known to return the time.
M.LUA_VERSION = "Lua 5.4"

-- The PC's clock now (Unix seconds, an integer), or nil and why not: os.time() if
-- the sandbox has it, else math.randomseed(), which reseeds math.random (above):
-- call it once.
---@return integer? seconds
---@return string? why
function M.read()
	if type(math) ~= "table" then
		return nil, "no math library"
	end
	if type(os) == "table" and type(os.time) == "function" then
		local ok, seconds = pcall(os.time)
		if ok and math.type(seconds) == "integer" and seconds >= Clock.EPOCH_MIN and seconds <= Clock.EPOCH_MAX then
			return seconds
		end
		-- else: not a Unix time in seconds; try math.randomseed()
	end
	if _VERSION ~= M.LUA_VERSION then
		return nil, "Lua version is " .. tostring(_VERSION)
	end
	if type(math.randomseed) ~= "function" then
		return nil, "no math.randomseed"
	end
	local ok, seconds = pcall(math.randomseed)
	if not ok then
		return nil, "math.randomseed() failed: " .. tostring(seconds)
	end
	if math.type(seconds) ~= "integer" then
		return nil, "math.randomseed() gave " .. tostring(seconds)
	end
	return seconds
end

return M
