-- Offline self-check for src/clock.lua (the wall-clock time, as far as it's known).
-- Plain Lua 5.4:
--   lua spec/clock_spec.lua   (from the plugin root)

local C = dofile("src/clock.lua")

local pass, fail = 0, 0
local function eq(a, b, msg)
	if a == b then
		pass = pass + 1
	else
		fail = fail + 1
		print(string.format("FAIL: %s  (got %s, want %s)", msg, tostring(a), tostring(b)))
	end
end

local DT = 1 / 50
local function run(c, seconds) -- tick for `seconds`, no readings
	for _ = 1, math.floor(seconds / DT + 0.5) do
		C.advance(c, DT)
	end
end
local function near(a, b, msg)
	eq(math.abs(a - b) < 1e-6, true, msg .. " (" .. tostring(a) .. " vs " .. tostring(b) .. ")")
end

-- first run ever: nothing saved; the first reading makes the time known
local c = C.new(nil)
local behind, known = C.observe(c, 1000)
eq(behind, 0, "first run: nothing behind")
eq(known, true, "first run: known at once")
eq(C.saveValue(c), 1000 * 60, "save is now")

-- readings that aren't there yet are ignored
c = C.new(100)
behind, known = C.observe(c, nil)
eq(behind == 0 and known == false, true, "nil reading ignored")
behind, known = C.observe(c, 0)
eq(behind == 0 and known == false, true, "zero reading ignored")
eq(C.known(c), false, "not known until a real reading")

-- away: saved at 10:00:20, back in minute 15: now is the minute's start
c = C.new(10 * 60 + 20)
behind, known = C.observe(c, 15)
eq(known and behind == 0, true, "known at the first reading, nothing behind")
eq(c.wall, 15 * 60, "now: the start of the minute (late, never early)")
-- 25 s into this session the minute changes: we came back at 15:35
run(c, 25)
near((C.observe(c, 16)), 35, "the first minute change adds the missed seconds")
run(c, 10)
eq((C.observe(c, 16)), 0, "same minute: nothing more")
near(C.saveValue(c), 16 * 60 + 10, "save is now")

-- reloaded within the minute of the save (saved 10:00:30, reloaded at 10:00:31):
-- that minute's reading might be kept from a clock hidden then, so it waits
c = C.new(10 * 60 + 30)
run(c, 1)
behind, known = C.observe(c, 10)
eq(known == false and c.confirming == true and c.hidden == false, true, "a reading in the save's minute: wait for a change")
eq(C.known(c), false, "unknown until the minute changes")
run(c, 29)
behind, known = C.observe(c, 11) -- the clock is shown: it moves on
eq(known == true and c.confirming == false, true, "known at the minute change")
near(c.wall, 11 * 60, "now: the new minute's start (the save plus the ticks is behind it)")
-- the save exactly on a minute's start: that minute's reading waits too
c = C.new(600)
eq(select(2, C.observe(c, 10)) == false and c.confirming, true, "saved at 10:00:00, reading 10: waits")
-- a chat line's exact time ends the wait at once
c = C.new(600)
C.observe(c, 10)
behind, known = C.observeSeconds(c, 600 + 5)
eq(known == true and c.confirming == false and c.wall == 605, true, "exact time: known, no longer waiting")

-- ticks before the time was known: now is at least the save plus them
c = C.new(600)
run(c, 70)
C.observe(c, 11) -- 10:01:00, but the ticks say at least 10:01:10
near(c.wall, 670, "the save plus the ticks since, if later than the reading")

-- the game clock hidden: its reading is a minute that ended before the save
c = C.new(10 * 60 + 20)
behind, known = C.observe(c, 9)
eq(known == false and c.hidden == true, true, "older than the save: hidden, time unknown")
eq((C.observe(c, 9)), 0, "still the same: still unknown")
eq(C.known(c), false, "unknown")
behind, known = C.observe(c, 25) -- shown again: it moves on
eq(known == true and c.hidden == false and c.wall == 25 * 60, true, "known once it moves past the save")

-- short sessions don't push the saved time ahead of real time (reloads every 10 s,
-- then 10 minutes away: nothing early, late by under a minute)
do
	local saved, real, start = nil, 1000 * 60 + 5, 1000 * 60 + 5
	for _ = 1, 3 do
		local s = C.new(saved)
		C.observe(s, real // 60) -- may be the save's minute: waits
		run(s, 10)
		real = real + 10
		C.observe(s, real // 60)
		saved = C.saveValue(s) -- known or not: never ahead of real time
		eq(saved <= real, true, "saved time never ahead of real time")
	end
	real = real + 600
	local s = C.new(saved)
	C.observe(s, real // 60)
	eq(s.wall <= real, true, "never early")
	eq(real - s.wall < 60, true, "late by less than a minute: " .. (real - s.wall))
	eq(s.wall >= start, true, "not before the first load")
end

-- an exact reading (a chat line's timestamp): exact, at once
c = C.new(10 * 60 + 20) -- saved at 10:00:20
run(c, 0.02)
behind, known = C.observeSeconds(c, 15 * 60 + 35)
eq(known and c.wall == 15 * 60 + 35, true, "exact time at the first reading")
eq((C.observe(c, 15)), 0, "a minute reading behind it adds nothing")
run(c, 25)
near((C.observe(c, 16)), 0, "the minute change at 16:00 adds nothing: the ticks covered it")
-- a minute reading first (lower bound), then the exact time tops it up
c = C.new(10 * 60 + 20)
C.observe(c, 15)
run(c, 1)
near((C.observeSeconds(c, 15 * 60 + 36)), 35, "the exact reading adds the rest")
eq((C.observeSeconds(c, 15 * 60 + 10)), 0, "an older reading never moves now back")
eq((C.observeSeconds(c, nil)), 0, "missing reading ignored")

-- a stall: ticks stop for 2 minutes while the clock moves on
c = C.new(nil)
C.observe(c, 50)
run(c, 30)
C.observe(c, 51) -- pins at 51:00 (we came in at 50:30)
run(c, 5)
near((C.observe(c, 53)), 115, "missed ticks caught up at the next reading")

-- latest(): the end of the reading's minute until the time is exact
eq(C.latest(C.new(nil)), nil, "latest: nil while unknown")
c = C.new(nil)
C.observe(c, 50)
eq(C.latest(c), 51 * 60, "latest: the end of the first reading's minute")
run(c, 20)
near(C.latest(c), 51 * 60, "latest: the same bound as the ticks pass")
C.observe(c, 50)
near(C.latest(c), 51 * 60, "latest: the same minute read again changes nothing")
run(c, 50)
near(C.latest(c), c.wall, "latest: wall once the minute must have run out")
c = C.new(nil)
C.observe(c, 50)
run(c, 10)
C.observe(c, 51)
eq(C.latest(c), c.wall, "latest: exact once the minute changes")
c = C.new(nil)
C.observe(c, 50)
C.observeSeconds(c, 50 * 60 + 20)
eq(C.latest(c), 50 * 60 + 21, "latest: a chat line's whole second, up to its end")
run(c, 0.5)
near(C.latest(c), 50 * 60 + 21, "latest: the same bound as the ticks pass")
C.observeSeconds(c, 50 * 60 + 20.5) -- a reading whose +1 is past the bound
near(C.latest(c), 50 * 60 + 21, "latest: a later chat reading doesn't raise the bound")
c = C.new(nil)
C.observe(c, 50)
run(c, 59.6)
C.observeSeconds(c, 50 * 60 + 59.6)
near(C.latest(c), 51 * 60, "latest: never past the minute's end")
c = C.new(nil)
C.observeSeconds(c, 50 * 60 + 20)
eq(C.latest(c), 50 * 60 + 21, "latest: a chat line first")
c = C.new(10 * 60 + 40)
C.observe(c, 10) -- the save's own minute: waits
C.observe(c, 11)
eq(C.latest(c), 12 * 60, "latest: a first reading after a wait is still only its minute")

-- not known this session: save carries the old value forward plus the ticks
c = C.new(500)
run(c, 4)
near(C.saveValue(c), 504, "unknown: saved + ticked")
eq(C.saveValue(C.new(nil)), nil, "unknown, never saved: nil")

print(string.format("clock_spec: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
