-- Offline self-check for src/clock.lua (catch-up after time away). Plain Lua 5.4:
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

-- first run ever: nothing saved, nothing to catch up
local c = C.new(nil)
eq(C.observe(c, 1000), 0, "first run: no catch-up")
eq(C.saveValue(c), 1000 * 60, "save is the counted-to time")

-- readings that aren't there yet are ignored
c = C.new(100)
eq(C.observe(c, nil), 0, "nil reading ignored")
eq(C.observe(c, 0), 0, "zero reading ignored")
eq(c.wall, nil, "no wall until a real reading")

-- away: saved at exactly 10:00:20 (pinned), back at some point in minute 15
c = C.new(10 * 60 + 20)
eq(C.observe(c, 15), 15 * 60 - (10 * 60 + 20), "time away up to the start of this minute")
-- 25 s into this session the minute changes: we came back at 15:35
run(c, 25)
near(C.observe(c, 16), 35, "first minute change adds the missed seconds")
run(c, 10)
eq(C.observe(c, 16), 0, "same minute: nothing more")
near(C.saveValue(c), 16 * 60 + 10, "save is the counted-to time")

-- ticks before the first reading already counted down the timers
c = C.new(600)
run(c, 3)
near(C.observe(c, 20), 20 * 60 - 600 - 3, "time already ticked isn't counted twice")

-- reloaded within the minute of the save: nothing is counted twice
-- (saved exactly at 10:00:30, reloaded at 10:00:31; the minute changes 29 s later)
c = C.new(10 * 60 + 30)
run(c, 1)
eq(C.observe(c, 10), 0, "same minute: nothing away")
run(c, 29)
near(C.observe(c, 11), 0, "the minute change adds only what the ticks missed")
-- 30 s counted (1 + 29) for 30 s of real time; the save itself counted the rest

-- short sessions don't push the saved time ahead of real time (reloads every
-- 10 s, then 10 minutes away: everything is caught up, nothing early)
do
	local saved, real, counted = nil, 1000 * 60 + 5, 0
	for _ = 1, 3 do
		local s = C.new(saved)
		counted = counted + C.observe(s, real // 60)
		run(s, 10); counted = counted + 10
		real = real + 10
		counted = counted + C.observe(s, real // 60)
		saved = C.saveValue(s)
		eq(saved <= real, true, "saved time never ahead of real time")
	end
	real = real + 600
	local s = C.new(saved)
	counted = counted + C.observe(s, real // 60)
	eq(counted <= real - (1000 * 60 + 5) + 1e-6, true, "never early")
	eq(real - (1000 * 60 + 5) - counted < 60, true, "late by less than a minute: " .. (real - (1000 * 60 + 5) - counted))
end

-- an exact reading (a chat line's timestamp): exact time away, at once
c = C.new(10 * 60 + 20)            -- saved at 10:00:20
run(c, 0.02)
eq(C.observeSeconds(c, 15 * 60 + 35), 15 * 60 + 35 - (10 * 60 + 20) - 0.02, "exact time away at the first reading")
eq(C.observe(c, 15), 0, "a minute reading behind it adds nothing")
run(c, 25)
near(C.observe(c, 16), 0, "the minute change at 16:00 adds nothing: the ticks covered it")
-- a minute reading first (lower bound), then the exact time tops it up
c = C.new(10 * 60 + 20)
eq(C.observe(c, 15), 15 * 60 - (10 * 60 + 20), "minute reading: up to the minute's start")
run(c, 1)
near(C.observeSeconds(c, 15 * 60 + 36), 35, "the exact reading adds the rest")
eq(C.observeSeconds(c, 15 * 60 + 10), 0, "an older reading never moves wall back")
eq(C.observeSeconds(c, nil), 0, "missing reading ignored")

-- never negative (a saved time past now)
c = C.new(20 * 60 + 60)
eq(C.observe(c, 20), 0, "saved later than now: no catch-up")

-- a stall: ticks stop for 2 minutes while the clock moves on
c = C.new(nil)
C.observe(c, 50)
run(c, 30)
C.observe(c, 51) -- pins at 51:00 (we came in at 50:30)
run(c, 5)
near(C.observe(c, 53), 115, "missed ticks caught up at the next reading")

-- nothing read this session: save carries the old value forward plus ticked time
c = C.new(500)
run(c, 4)
near(C.saveValue(c), 504, "no reading: saved + ticked")
eq(C.saveValue(C.new(nil)), nil, "no reading, nothing saved: nil")

print(string.format("clock_spec: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
