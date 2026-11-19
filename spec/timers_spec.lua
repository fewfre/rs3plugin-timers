-- Offline self-check for the pure timer model. Runs on plain Lua 5.4, no client,
-- no testkit:  lua5.4 spec/timers_spec.lua   (from the plugin root).
--
-- It exercises exactly the non-trivial logic (the finish transition, pause/
-- resume, restart, and the display-formatting ported from Alt1). The UI and
-- PersistentDB are not tested here — those need the client/testkit.

local T = dofile("src/timers.lua")

local pass, fail = 0, 0
local function eq(a, b, msg)
	local ok = a == b
	if ok then
		pass = pass + 1
	else
		fail = fail + 1
		print(string.format("FAIL: %s  (got %q, want %q)", msg, tostring(a), tostring(b)))
	end
end
local function ok_(cond, msg)
	if cond then
		pass = pass + 1
	else
		fail = fail + 1
		print("FAIL: " .. msg)
	end
end

-- new / defaults
local t = T.new("Break", 300)
eq(t.name, "Break", "new: name")
eq(t.remaining, 300, "new: remaining = length")
eq(t.paused, false, "new: not paused")
eq(T.new(nil, 60).name, "Timer", "new: blank name defaults to Timer")

-- progress: 0 = nothing elapsed, 1 = done
eq(T.progress(T.new("x", 100)), 0, "progress: fresh timer is 0.0 elapsed")
local p = T.new("x", 100)
p.remaining = 50
eq(T.progress(p), 0.5, "progress: half elapsed")
eq(T.progress({ length = 0, remaining = 0 }), 1, "progress: zero-length is 1.0")

-- finish fires exactly once on the crossing tick
local f = T.new("x", 1.0)
eq(T.tick(f, 0.6), false, "tick: not finished yet")
ok_(f.remaining == 0.4, "tick: decremented to 0.4")
eq(T.tick(f, 0.6), true, "tick: crosses zero -> finished")
eq(T.tick(f, 0.6), false, "tick: stays finished (no re-fire)")

-- pause freezes, resume continues
local pf = T.new("x", 10)
T.pause(pf)
eq(T.tick(pf, 5), false, "pause: frozen, no finish")
ok_(pf.remaining == 10, "pause: remaining held at 10")
T.resume(pf)
eq(T.tick(pf, 5), false, "resume: ticks again")
ok_(pf.remaining == 5, "resume: remaining now 5")

-- restart
T.restart(pf)
ok_(pf.remaining == 10 and pf.paused == false, "restart: full and unpaused")

-- running: counting down = not paused and not finished
local r = T.new("x", 10)
eq(T.isRunning(r), true, "isRunning: fresh timer")
T.pause(r)
eq(T.isRunning(r), false, "isRunning: paused")
eq(T.anyRunning({ r, f }), false, "anyRunning: paused + finished")
T.resume(r)
eq(T.anyRunning({ f, r }), true, "anyRunning: one running")
eq(T.anyRunning({}), false, "anyRunning: empty list")

-- pausing a finished timer is a no-op (it can't get stuck paused at 0)
local done = T.new("x", 1)
T.tick(done, 2)
T.pause(done)
eq(done.paused, false, "pause: finished timer stays unpaused")

-- formatting, ported from Alt1 (seconds here)
local h, m, s = T.toHMS(3661)
eq(h .. " " .. m .. " " .. s, "1 1 1", "toHMS 3661 -> 1h1m1s")
eq(T.initialLabel(3661), "1h 1m 1s", "initialLabel 3661")
eq(T.initialLabel(90), "1m 30s", "initialLabel 90")
eq(T.initialLabel(45), "45s", "initialLabel 45")
eq(T.initialLabel(0), "0s", "initialLabel 0")
eq(T.initialLabel(3600), "1h", "initialLabel 3600")
eq(T.countdownLabel(3661), "1h 01:01", "countdown 3661")
eq(T.countdownLabel(90), "01:30", "countdown 90")
eq(T.countdownLabel(45), "45s", "countdown 45")
eq(T.countdownLabel(65), "01:05", "countdown 65")

print(string.format("timers_spec: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
