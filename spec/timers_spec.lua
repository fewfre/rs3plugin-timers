-- Offline self-check for the pure timer model, and the pure settings and colour
-- modules (src/settings.lua, src/ui/colour.lua). Runs on plain Lua 5.4, no client,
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
eq(T.new(nil, 60).name, "", "new: blank name stays blank")
eq(T.displayName(T.new(nil, 5400)), "1h 30m", "displayName: blank name shows duration (Alt1)")
eq(T.displayName(T.new("Herbs", 60)), "Herbs", "displayName: own name")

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
eq(T.isRunning(f), false, "isRunning: finished")
T.resume(r)
eq(T.isRunning(r), true, "isRunning: resumed")

-- finished: run out and staying so; not while waiting, not a fresh one
eq(T.isFinished(f), true, "isFinished: run out")
eq(T.isFinished(r), false, "isFinished: counting")
local w = T.new("x", 10)
w.remaining = 0; w.endsAt = 1800000000
eq(T.isFinished(w), false, "isFinished: not while waiting")
eq(T.canPause(r), true, "canPause: counting")
eq(T.canPause(f), false, "canPause: finished")
w.remaining = 5
eq(T.canPause(w), false, "canPause: not while waiting")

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
-- over 48 hours: days and hours, rounded down; 48:00:00 itself keeps the hours
eq(T.countdownLabel(48 * 3600), "48h 00:00", "countdown exactly 48h")
eq(T.countdownLabel(48 * 3600 - 1), "47h 59:59", "countdown just under 48h")
eq(T.countdownLabel(48 * 3600 + 1), "2d 0h", "countdown just over 48h")
eq(T.countdownLabel(73 * 3600 + 5 * 60 + 30), "3d 1h", "countdown 73h 05:30")
eq(T.countdownLabel(999 * 3600 + 59 * 60), "41d 15h", "countdown 999h 59m")

-- input parsing (editor)
eq(T.parseDuration("1", "30"), 5400, "parseDuration: 1h 30m")
eq(T.parseDuration("", "5"), 300, "parseDuration: blank hours = 0")
eq(T.parseDuration(" 2 ", ""), 7200, "parseDuration: trims, blank minutes = 0")
eq(T.parseDuration("0", "90"), 5400, "parseDuration: minutes over 59 allowed")
local d, msg = T.parseDuration("0", "0")
ok_(d == nil and (msg or ""):find("greater than 0"), "parseDuration: zero rejected with Alt1's message")
d, msg = T.parseDuration("1.5", "x")
ok_(d == nil and (msg or ""):find("whole numbers"), "parseDuration: non-integers rejected")
eq(T.parseDuration("0", "1", "30"), 90, "parseDuration: seconds count")
eq(T.parseDuration("", "", "45"), 45, "parseDuration: seconds alone")
eq(T.parseDuration("1", "05", "07"), 3907, "parseDuration: leading zeros")
ok_(T.parseDuration("0", "0", "x") == nil, "parseDuration: non-integer seconds rejected")
eq(T.parseDuration("999", "59", "59"), 999 * 3600 + 59 * 60 + 59, "parseDuration: 999:59:59 is the most")
eq(T.parseDuration("999", "99", "99"), T.MAX_LENGTH, "parseDuration: over it, capped")
local ch, cm, cs = T.toHMS(T.parseDuration("999", "99", "99"))
ok_(ch == 999 and cm == 59 and cs == 59, "parseDuration: the cap opens again as 999:59:59")

-- names
eq(T.cleanName("  Herb<br> run<col=ff0000> "), "Herb run", "cleanName: strips tags and trims")
eq(T.cleanName("a < b"), "a  b", "cleanName: strips stray brackets")
eq(T.cleanName("   "), nil, "cleanName: blank -> nil")
eq(T.cleanName(nil), nil, "cleanName: nil -> nil")

-- edits (Alt1 keeps elapsed time; restarts if the new length is used up)
local e = T.new("x", 600)
T.tick(e, 120) -- 2 min elapsed
T.applyEdit(e, { name = "y", length = 900, notify = true, sound = "CHURCH_BELL" })
ok_(e.length == 900 and e.remaining == 780, "applyEdit: longer length keeps elapsed time")
ok_(e.name == "y" and e.notify and e.sound == "CHURCH_BELL", "applyEdit: fields")
T.applyEdit(e, { name = " <col=ff0000>y</col> ", length = 900, notify = true })
eq(e.name, "y", "applyEdit: the name cleaned, as Timers.new cleans it")
eq(T.applyEdit(e, { name = "y", length = 60, notify = false }), true, "applyEdit: new length already elapsed reports a finish")
ok_(e.remaining == 0 and e.length == 60 and e.sound == "CHURCH_BELL", "applyEdit: new length already elapsed finishes; nil sound kept")
local pf = T.new("x", 600)
T.tick(pf, 120)
T.pause(pf)
eq(T.applyEdit(pf, { name = "x", length = 60 }), true, "applyEdit: paused, shortened below elapsed finishes")
eq(pf.paused, false, "applyEdit: finishing a paused timer unpauses it")
local sh = T.new("x", 600)
T.tick(sh, 120)
ok_(T.applyEdit(sh, { name = "x", length = 300 }) == false and sh.remaining == 180, "applyEdit: shortened but not used up keeps running")
local fin = T.new("x", 60)
T.tick(fin, 61)
eq(T.applyEdit(fin, { name = "x", length = 60, notify = false }), false, "applyEdit: finished timer doesn't finish again")
eq(fin.remaining, 0, "applyEdit: finished timer stays finished on save")
eq(T.applyEdit(fin, { name = "x", length = 120, notify = false }), false, "applyEdit: lengthened finished timer doesn't finish again")
ok_(fin.remaining == 0 and fin.length == 120, "applyEdit: finished timer stays finished with a new length")
local pz = T.new("x", 600)
T.pause(pz)
T.applyEdit(pz, { name = "x", length = 600, notify = false })
eq(pz.paused, true, "applyEdit: pause state kept")

-- pulse: per timer, off by default, kept through edits and loads
eq(T.new("p", 60).pulse, false, "pulse: off for a new timer")
local pt = T.new("p", 60)
T.applyEdit(pt, { name = "p", length = 60, pulse = true })
eq(pt.pulse, true, "pulse: set by an edit")
eq(T.normalise({ { length = 60, pulse = true } })[1].pulse, true, "pulse: kept when loaded")
eq(T.normalise({ { length = 60 } })[1].pulse, false, "pulse: missing -> off")

-- reordering
local a, b, c = T.new("a", 60), T.new("b", 60), T.new("c", 60)
local list = { a, b, c }
eq(T.move(list, b, -1), true, "move: up")
ok_(list[1] == b and list[2] == a and list[3] == c, "move: swapped with the one above")
eq(T.move(list, b, -1), false, "move: already first")
eq(T.move(list, c, 1), false, "move: already last")
eq(T.move(list, a, 1), true, "move: down")
ok_(list[2] == c and list[3] == a, "move: swapped with the one below")
eq(T.move(list, T.new("z", 60), 1), false, "move: not in the list")
eq(T.indexOf(list, c), 2, "indexOf")
eq(T.indexOf(list, T.new("z", 60)), nil, "indexOf: not in the list")

-- normalise stored data
local n = T.normalise({ { name = "a", length = 60, remaining = 999 }, "junk", { length = "120" } })
eq(#n, 2, "normalise: drops non-table entries")
eq(n[1].remaining, 60, "normalise: remaining clamped to length")
ok_(n[2].length == 120 and n[2].remaining == 120 and n[2].name == "" and n[2].sound == "", "normalise: defaults")
eq(#T.normalise(nil), 0, "normalise: nil -> empty")
do
	local bad = T.normalise({ { length = "1e999", remaining = 0 / 0 }, { length = 60, remaining = "-1e999" },
		{ length = 60, endsAt = "nan" } })
	ok_(bad[1].length == 0 and bad[1].remaining == 0, "normalise: an infinite length or NaN remaining -> 0")
	ok_(bad[2].remaining == 60, "normalise: -infinity remaining -> the length, as any bad value")
	ok_(bad[3].endsAt == nil and bad[3].remaining == 60, "normalise: a NaN end time is dropped")
	ok_(T.finite("1e999") == nil and T.finite(0 / 0) == nil and T.finite("12.5") == 12.5,
		"finite: what store.lua checks the save time with")
end

-- end times: a running timer is saved by when it ends (a string: exact)
local NOW = 1764000000.25
local run1 = T.new("run", 600); run1.remaining = 100
local held = T.new("held", 600); held.remaining = 300; held.paused = true
local done = T.new("done", 60); done.remaining = 0
local stored = T.toStored({ run1, held, done }, NOW)
ok_(type(stored[1].endsAt) == "string" and tonumber(stored[1].endsAt) == NOW + 100 and stored[1].remaining == nil,
	"toStored: a running timer by its end time")
ok_(stored[2].endsAt == nil and stored[2].remaining == 300 and stored[2].paused, "toStored: a paused one by what's left")
ok_(stored[3].endsAt == nil and stored[3].remaining == 0, "toStored: a finished one by what's left")
local unknown = T.toStored({ run1 }, nil)
ok_(unknown[1].endsAt == nil and unknown[1].remaining == 100, "toStored: time unknown: by what's left")

-- loaded: running timers wait for the time with their end time
local loaded = T.normalise(stored)
ok_(T.isWaiting(loaded[1]) and loaded[1].endsAt == NOW + 100 and not T.isWaiting(loaded[2]), "normalise: running ones wait")
eq(T.tick(loaded[1], 1), false, "a waiting timer doesn't tick")
T.pause(loaded[1])
eq(loaded[1].paused, false, "a waiting timer can't be paused (what's left isn't known)")
local noEnd = T.normalise({ { name = "x", length = 600, remaining = 200 } })[1]
ok_(not T.isWaiting(noEnd) and noEnd.remaining == 200, "saved while the time was unknown: carries on from what's left")

-- settled: what's left is its end less now; those past their end finish
local later = T.normalise({
	{ name = "a", length = 600, endsAt = tostring(NOW + 100) },
	{ name = "b", length = 600, endsAt = tostring(NOW + 50) },
	{ name = "c", length = 600, remaining = 300, paused = true },
	{ name = "d", length = 60, endsAt = tostring(NOW + 500) },
})
local finished = T.settle(later, NOW + 60)
do
	local zero = T.normalise({ { name = "z", length = 0, endsAt = tostring(NOW + 100) } })
	ok_(#T.settle(zero, NOW) == 1 and zero[1].remaining == 0, "settle: a zero-length one finishes at once")
end
eq(#finished, 1, "settle: one ran out while away")
eq(finished[1], later[2], "settle: the one whose end has passed")
ok_(later[1].remaining == 40 and not T.isWaiting(later[1]), "settle: end less now, and no longer waiting")
eq(later[3].remaining, 300, "settle: a paused one untouched")
eq(later[4].remaining, 60, "settle: never more than its length")
eq(#T.settle(later, NOW + 999), 0, "settle again: nothing waits any more")

-- editing a waiting timer's length keeps the time elapsed: its end moves
local w = T.normalise({ { name = "w", length = 600, endsAt = tostring(NOW + 100) } })[1]
T.applyEdit(w, { name = "w", length = 900 })
ok_(T.isWaiting(w) and w.endsAt == NOW + 400 and w.length == 900, "edit while waiting: end moves by the change")
T.restart(w)
ok_(not T.isWaiting(w) and w.remaining == 900, "restart: no longer waiting")

-- bar colours and the buff bar: per timer, optional, cleaned
ok_(T.cleanColour("2f5f7f") == "2F5F7F" and T.cleanColour("#2F5F7F") == nil and T.cleanColour(0x2F5F7F) == nil
  and T.cleanColour("2F5F7") == nil and T.cleanColour(nil) == nil, "cleanColour: six hex digits, upper case")
local Colour = require("src/ui/colour")
ok_(Colour.fillOf(nil, nil) == Colour.DEFAULT_FILL and Colour.doneOf({}, {}) == Colour.DEFAULT_DONE
  and Colour.fillOf(nil, { defaultFillColour = "112233" }) == "112233"
  and Colour.doneOf({ doneColour = "AABBCC" }, { defaultDoneColour = "112233" }) == "AABBCC",
  "fillOf / doneOf: the timer's own, else the settings', else the built-in")
ok_(Colour.rgba("2F5F7F") == 0x2F5F7FFF and Colour.rgba("2F5F7F", 0xCC) == 0x2F5F7FCC
  and Colour.hex(0x2F5F7FCC) == "2F5F7F", "rgba / hex")
-- logout timers: restart on activity, start over at load
do
  local a, b, c, d = T.new("a", 600), T.new("b", 600), T.new("c", 600), T.new("d", 600)
  a.kind, b.kind, c.kind = "logout", "logout", "logout"
  ok_(T.restartOn(a) == "activity" and T.restartOn(d) == nil, "restartOn: a logout timer's trigger, none for others")
  a.remaining, b.remaining, c.remaining, d.remaining = 100, 0, 50, 100
  c.paused = true
  local done = T.restartAllOn({ a, b, c, d }, "activity")
  ok_(#done == 1 and done[1] == b, "restartAllOn: returns the ones that had finished")
  ok_(a.remaining == 600 and b.remaining == 600 and c.remaining == 50 and d.remaining == 100,
    "restartAllOn: activity timers start over, paused and other timers don't")
  ok_(#T.restartAllOn({ a, d }, "activity") == 0 and a.remaining == 600, "restartAllOn: none finished, empty")
  a.remaining = 100
  ok_(#T.restartAllOn({ a }, "xp") == 0 and a.remaining == 100, "restartAllOn: another trigger leaves them")
  a.remaining = 600
  ok_(T.anyRestartOn({ d }, "activity") == false and T.anyRestartOn({ d, a }, "activity") == true
    and T.anyRestartOn({ a }, "xp") == false, "anyRestartOn")
  a.remaining = 10
  local stored = T.toStored({ a, d }, 1000)
  ok_(stored[1].kind == "logout" and stored[2].kind == nil, "toStored: kind kept, none for others")
  local loaded = T.normalise(stored)
  ok_(loaded[1].kind == "logout" and loaded[1].remaining == 600 and not T.isWaiting(loaded[1]),
    "normalise: a logout timer starts over, not waiting")
  ok_(loaded[2].kind == nil and T.isWaiting(loaded[2]), "normalise: others wait as before")
  ok_(T.normalise({ { name = "x", length = 60, kind = "bogus" } })[1].kind == nil,
    "normalise: an unknown kind is dropped")
  ok_(T.normalise({ { name = "x", length = 60, kind = "xp" } })[1].kind == "xp",
    "normalise: an XP timer is kept")
  ok_(T.normalise({ { name = "x", length = 60, atMinute = 5, atDay = 2 } })[1].atMinute == nil,
    "normalise: an alarm's fields dropped from a timer that isn't one")
  -- an XP timer's skill: kept only for an XP timer and a known skill
  local sk = T.normalise({ { length = 60, kind = "xp", xpSkill = "FLETCHING" },
    { length = 60, kind = "xp", xpSkill = "COMBAT" }, { length = 60, kind = "logout", xpSkill = "FLETCHING" } })
  ok_(sk[1].xpSkill == "FLETCHING" and sk[2].xpSkill == nil and sk[3].xpSkill == nil,
    "normalise: xpSkill kept for an XP timer's known skill, else any")
  ok_(T.toStored({ sk[1] })[1].xpSkill == "FLETCHING", "toStored: xpSkill kept")
  T.applyEdit(sk[1], { name = "x", length = 60, xpSkill = "MINING" })
  ok_(sk[1].xpSkill == "MINING", "applyEdit: the skill changes")
  T.applyEdit(sk[1], { name = "x", length = 60 })
  ok_(sk[1].xpSkill == nil, "applyEdit: no skill is any skill")
  T.applyEdit(sk[3], { name = "x", length = 60, xpSkill = "MINING" })
  ok_(sk[3].xpSkill == nil, "applyEdit: only an XP timer takes a skill")
  -- saving a timer with a trigger starts it over, whatever its state; paused stays paused
  sk[1].remaining, sk[1].paused = 20, true
  eq(T.applyEdit(sk[1], { name = "x", length = 90 }), false, "applyEdit: an XP timer doesn't finish")
  ok_(sk[1].length == 90 and sk[1].remaining == 90 and sk[1].paused, "applyEdit: a paused XP timer starts over, paused")
  sk[1].paused = false
  T.applyEdit(sk[1], { name = "x", length = 90 })
  ok_(sk[1].remaining == 90 and not sk[1].paused, "applyEdit: a running XP timer keeps running")
  sk[3].remaining = 0
  T.applyEdit(sk[3], { name = "x", length = 30 })
  ok_(sk[3].length == 30 and sk[3].remaining == 30, "applyEdit: a finished logout timer starts over too")
  ok_(#T.SKILLS == 29, "29 skills")
  local seenIds = {}
  for _, s in ipairs(T.SKILLS) do seenIds[s.id] = true end
  local allIds = true
  for i = 0, 28 do allIds = allIds and seenIds[i] == true end
  ok_(allIds, "SKILLS: every SkillType number 0 to 28 once")
  -- restartAllOn with a filter, as src/triggers/xp.lua's matches gives it
  local xp = require("src/triggers/xp")
  local fl, anyXp = T.new("f", 100), T.new("a", 100)
  fl.kind, fl.xpSkill, anyXp.kind = "xp", "FLETCHING", "xp"
  fl.remaining, anyXp.remaining = 10, 10
  local attack = { [0] = true }
  T.restartAllOn({ fl, anyXp }, "xp", function(t) return xp.matches(t, attack) end)
  ok_(fl.remaining == 10 and anyXp.remaining == 100, "restartAllOn: Attack XP restarts the any-skill timer only")
  T.restartAllOn({ fl }, "xp", function(t) return xp.matches(t, { [9] = true }) end)
  ok_(fl.remaining == 100, "restartAllOn: Fletching XP restarts the Fletching timer")
  c.remaining = 50
  local pausedBack = T.normalise(T.toStored({ c }, 1000))[1]
  ok_(pausedBack.paused and pausedBack.remaining == 50, "normalise: a paused activity timer keeps what it had left")
end
local c = T.new("c", 60)
ok_(c.fillColour == nil and c.doneColour == nil and c.buffBar == nil, "new: default colours, no buff bar")
T.applyEdit(c, { name = "c", length = 60, fillColour = "abcdef", doneColour = "bad", buffBar = "debuff" })
ok_(c.fillColour == "ABCDEF" and c.doneColour == nil and c.buffBar == "debuff", "applyEdit: colours and buff bar")
T.applyEdit(c, { name = "c", length = 60, buffBar = "sideways" })
ok_(c.fillColour == nil and c.buffBar == nil, "applyEdit: nil and unknown values clear them")
local n2 = T.normalise(T.toStored({ (function() local t = T.new("s", 60); t.fillColour, t.doneColour, t.buffBar = "112233", "FFFF00", "buff"; return t end)() }))
ok_(n2[1].fillColour == "112233" and n2[1].doneColour == "FFFF00" and n2[1].buffBar == "buff", "stored and loaded")
local n3 = T.normalise({ { length = 60, fillColour = 3, doneColour = "zzzzzz", buffBar = true } })
ok_(n3[1].fillColour == nil and n3[1].doneColour == nil and n3[1].buffBar == nil, "normalise: bad values dropped")

-- the pulse: every timer in step; a dark colour brightens, a bright one is dimmed
-- at the same moments (src/ui/colour.lua)
ok_(Colour.amount(0) == 0 and math.abs(Colour.amount(50) - 1) < 1e-9 and Colour.amount(100) < 1e-9, "pulse: dim at 0 s, bright at 1 s")
local dim, bright = Colour.ends(0x2F5F7FCC)
ok_(dim == 0x2F5F7FCC and bright > dim and bright & 0xFF == 0xCC, "pulse: a dark colour is its dim end")
dim, bright = Colour.ends(0xFFFF00CC)
ok_(bright == 0xFFFF00CC and dim == 0xA6A600CC, "pulse: a bright colour is its bright end, dimmed 35%")

-- repeating timers: straight into the next round, keeping the rhythm
do
  local r = T.new("r", 60)
  ok_(r.repeats == false and r.repeatSound == false, "new: no repeat, no repeated alarm")
  r.repeats = true
  T.tick(r, 59.5)
  eq(T.tick(r, 1), true, "repeat: the tick it runs out is a finish")
  eq(r.remaining, 59.5, "repeat: already half a second into the next round")
  eq(T.tick(r, 150), true, "repeat: a catch-up past several rounds finishes once")
  eq(r.remaining, 59.5 - 30, "repeat: in the round it would be in by now")
  local w = T.normalise({ { name = "w", length = 60, repeats = true, endsAt = tostring(NOW - 25) } })[1]
  local done = T.settle({ w }, NOW)
  ok_(#done == 1 and w.remaining == 35 and not T.isWaiting(w), "repeat: ended while away: finishes, 25 s into the next round")
  local e = T.new("e", 600)
  e.repeats = true
  T.tick(e, 120)
  T.pause(e)
  eq(T.applyEdit(e, { name = "e", length = 50, repeats = true }), true, "repeat: shortened below elapsed finishes")
  ok_(e.remaining == 30 and not e.paused, "repeat: 70 s past the new 50: 20 s into its round, unpaused")
  local f = T.new("f", 60)
  T.tick(f, 61)
  eq(T.applyEdit(f, { name = "f", length = 90, repeats = true }), false, "repeat turned on for a finished timer: no finish")
  ok_(f.remaining == 90 and f.length == 90, "repeat turned on for a finished timer: it starts its first round")
  local g = T.new("g", 60)
  T.tick(g, 61)
  T.applyEdit(g, { name = "g", length = 60 })
  eq(g.remaining, 0, "repeat left off: a finished timer stays finished")
  local lo = T.new("lo", 60)
  lo.kind = "logout"
  T.applyEdit(lo, { name = "lo", length = 60, repeats = true, repeatSound = true })
  ok_(lo.repeats == false and lo.repeatSound == true, "a logout timer never repeats; its alarm can")
  local n = T.normalise(T.toStored({ (function() local x = T.new("s", 60); x.repeats, x.repeatSound = true, true; return x end)() }))
  ok_(n[1].repeats and n[1].repeatSound, "repeat and repeated alarm: stored and loaded")
  local n2 = T.normalise({ { length = 60, repeats = true, kind = "xp" }, { length = 60, repeats = "yes" } })
  ok_(not n2[1].repeats and not n2[2].repeats and not n2[2].repeatSound, "normalise: no repeat for an XP timer; bad values off")
  -- went off: a repeating one shows so (ALARM, pulse, buff bar) until dismissed
  local plain = T.new("p", 10)
  plain.repeats = true
  T.tick(plain, 11)
  ok_(not plain.wentOff and not T.isAlerting(plain), "without Show until dismissed: never alerting")
  local w = T.new("w", 10)
  T.applyEdit(w, { name = "w", length = 10, repeats = true, untilDismissed = true })
  ok_(w.untilDismissed and not T.isAlerting(w), "running: not alerting")
  local nr = T.new("n", 10)
  T.applyEdit(nr, { name = "n", length = 10, untilDismissed = true })
  ok_(not nr.untilDismissed, "applyEdit: not without Repeat")
  T.tick(w, 11)
  ok_(w.wentOff and T.isAlerting(w) and not T.isFinished(w) and w.remaining == 9, "went off: alerting, its next round counting")
  ok_(T.normalise(T.toStored({ w }))[1].wentOff, "went off: saved and loaded")
  ok_(not T.normalise({ { length = 60, wentOff = true, untilDismissed = true } })[1].wentOff,
    "normalise: only a repeating one")
  ok_(not T.normalise({ { length = 60, repeats = true, wentOff = true } })[1].wentOff,
    "normalise: only with Show until dismissed")
  ok_(not T.normalise({ { length = 60, repeats = true, untilDismissed = true, paused = true, wentOff = true } })[1].wentOff,
    "normalise: not a paused one (pausing dismissed it)")
  do local loaded = T.normalise({ { length = 60, repeats = true, untilDismissed = true, wentOff = true,
      endsAt = "2000000000" } })[1]
    ok_(loaded.wentOff and T.isWaiting(loaded) and not T.isAlerting(loaded),
      "loaded running: still went off, but not alerting while it waits for the time") end
  T.restart(w)
  ok_(not w.wentOff and not T.isAlerting(w), "restarted: no longer")
  local once = T.new("once", 10)
  T.tick(once, 11)
  ok_(not once.wentOff and T.isAlerting(once), "a finished one alerts by being finished")
end

-- end times, for the compact tooltip: UTC, the day added when it isn't today
do
  local now = 1795617160 -- Wed 25 Nov 2026, 14:32:40 UTC
  eq(T.endTimeLabel(now, now), "ends 14:32 UTC", "end time: today, minute rounded down")
  eq(T.endTimeLabel(now + 86400 * 2 + 3600, now), "ends Fri 27 Nov, 15:32 UTC", "end time: another day")
  eq(T.endTimeLabel(now + 86400 * 40, now), "ends Mon 4 Jan, 14:32 UTC", "end time: into the next year")
  eq(T.endTimeLabel(1795651199, now), "ends 23:59 UTC", "end time: the day's last minute is today")
  eq(T.endTimeLabel(1795651200, now), "ends Thu 26 Nov, 00:00 UTC", "end time: midnight is tomorrow")
end

-- the settings (src/settings.lua): nothing stored gives every default (the
-- booleans read as `~= false` / `== true` must agree with DEFAULTS), bad values fall
-- back, numbers are held in range, and a round trip keeps them
do
  local S = require("src/settings")
  local fresh = S.fromStored(nil)
  for key, value in pairs(S.DEFAULTS) do
    eq(fresh[key], value, "settings: nothing stored gives the default " .. key)
  end
  for key, value in pairs(S.DEFAULTS) do
    eq(S.fromStored({})[key], value, "settings: an empty table gives the default " .. key)
  end
  local bad = S.fromStored({ overlayX = "left", overlayLayout = "grid", overlayColumns = "many",
    overlayOpacity = "half", popupSeconds = -1, defaultFillColour = "blue", overlayVisible = "yes" })
  ok_(bad.overlayX == S.DEFAULTS.overlayX and bad.overlayLayout == S.DEFAULTS.overlayLayout
    and bad.overlayColumns == S.DEFAULTS.overlayColumns and bad.overlayOpacity == S.DEFAULTS.overlayOpacity
    and bad.popupSeconds == S.DEFAULTS.popupSeconds and bad.defaultFillColour == nil
    and bad.overlayVisible == true, "settings: invalid values take the defaults")
  local audio = S.fromStored({ alarmVolume = "loud", customVolume = 103 })
  ok_(audio.alarmVolume == "game" and audio.customVolume == 100 and S.customVolume(42) == 40
    and math.type(S.customVolume(42.0)) == "integer" and S.customVolume("x") == nil,
    "settings: an unknown alarm volume is game; custom volume held in range, in 5% steps")
  ok_(S.fromStored({ repeatSoundSeconds = 0 }).repeatSoundSeconds == S.REPEAT_SOUND_MIN
    and S.repeatSoundSeconds(500) == S.REPEAT_SOUND_MAX and S.repeatSoundSeconds(7.4) == 7
    and math.type(S.repeatSoundSeconds(7.0)) == "integer" and S.repeatSoundSeconds("x") == nil
    and S.fromStored({ repeatSoundSeconds = "x" }).repeatSoundSeconds == 5,
    "settings: the repeat interval held in range, whole seconds")
  local held = S.fromStored({ overlayColumns = 40, overlayOpacity = 63, popupSeconds = 7.0 })
  ok_(held.overlayColumns == S.COLUMNS_MAX and held.overlayOpacity == 65 and math.type(held.popupSeconds) == "integer"
    and held.popupSeconds == 7, "settings: columns and opacity held in range, seconds whole")
  local set = S.fromStored({ overlayX = 12, overlayY = 34, overlayWidth = 400, overlayHeight = 150,
    overlayVisible = false, overlayHeader = false, overlayBorder = false, overlayLayout = "cards",
    overlayCompact = true, overlayColumns = 3, overlayOpacity = 20, overlayManualHeight = true,
    popupX = 5, popupY = 6, popupSeconds = 0, alarmVolume = "custom", customVolume = 30, repeatSoundSeconds = 12,
    defaultFillColour = "aabbcc", defaultDoneColour = "112233" })
  local back = S.fromStored(S.toStored(set))
  for key, value in pairs(set) do
    eq(back[key], value, "settings: round trip keeps " .. key)
  end
  eq(set.defaultFillColour, "AABBCC", "settings: colours upper case")
end

-- alarms: a time of day (UTC), daily or weekly; 1796169600 is Wed 2 Dec 2026, 00:00 UTC
do
  local WED = 1796169600
  local daily = T.newAlarm("", 7 * 60 + 5) -- 07:05 every day
  local weekly = T.newAlarm("Weekly reset", 0, 3) -- Wednesday 00:00
  ok_(T.isAlarm(daily) and not T.isAlarm(T.new("x", 10)), "isAlarm")
  eq(daily.length, T.DAY, "daily: a day long")
  eq(weekly.length, T.WEEK, "weekly: a week long")
  ok_(daily.repeats and T.isWaiting(daily), "new: repeats, waits to be placed")
  eq(T.displayName(daily), "Daily 07:05 UTC", "blank name: its time")
  eq(T.alarmLabel(weekly), "Weekly reset", "label: at the weekly reset, its name")
  eq(T.alarmLabel(T.newAlarm("", 0)), "Daily reset", "label: at the daily reset, its name")
  eq(T.alarmLabel(T.newAlarm("", 0, 1)), "Mon 00:00 UTC", "label: another day, its time")
  eq(T.untilAlarm(daily, WED), 7 * 3600 + 5 * 60, "daily: later today")
  eq(T.untilAlarm(daily, WED + 8 * 3600), T.DAY - 55 * 60, "daily: past, so tomorrow")
  eq(T.untilAlarm(weekly, WED), T.WEEK, "weekly: exactly now, so next week")
  eq(T.untilAlarm(weekly, WED - 60), 60, "weekly: Tuesday 23:59, a minute")
  eq(T.untilAlarm(weekly, WED + 1), T.WEEK - 1, "weekly: just past")
  eq(T.untilAlarm(T.newAlarm("", 0, 0), WED), 4 * T.DAY, "Sunday from Wednesday: 4 days")
  -- placed: counts down, finishes, and goes straight on to its next time
  T.align(weekly, WED - 10)
  ok_(not T.isWaiting(weekly) and weekly.remaining == 10, "align: placed")
  eq(T.tick(weekly, 10), true, "finishes at its time")
  eq(weekly.remaining, T.WEEK, "then a week to the next")
  -- paused, it's off; align (an edit) keeps it paused, with what's left from then
  ok_(T.canPause(weekly), "an alarm can pause")
  T.pause(weekly)
  ok_(weekly.paused and not T.tick(weekly, 60) and weekly.remaining == T.WEEK, "paused: it doesn't count")
  T.align(weekly, WED + 60)
  ok_(weekly.paused and not T.isWaiting(weekly) and weekly.remaining == T.WEEK - 60, "align: still paused")
  T.align(weekly, nil)
  ok_(weekly.paused and not T.isWaiting(weekly), "align, time unknown: paused, not waiting")
  -- resumed (main.lua places it again); with the time unknown, it waits
  T.resume(weekly)
  T.align(weekly, nil)
  ok_(T.isWaiting(weekly), "align, time unknown: waits")
  -- saved: by its end; loaded: waits, then settle places it, finishing if its end passed
  T.align(daily, WED)
  local stored = T.toStored({ daily, weekly }, WED)
  eq(stored[1].endsAt, string.format("%.3f", WED + 7 * 3600 + 5 * 60), "saved by its end")
  ok_(stored[2].endsAt == nil and stored[2].atDay == 3, "a waiting one: no end, its day kept")
  local loaded = T.normalise(stored)
  ok_(loaded[1].atMinute == 425 and not loaded[1].paused and loaded[1].repeats and T.isWaiting(loaded[1]),
    "loaded: an alarm, waiting")
  ok_(loaded[2].aligning and loaded[2].length == T.WEEK, "loaded without an end: to be placed")
  -- edited while it waits (the time unknown): when it was due is kept, so it still
  -- goes off at settle if that passed, and it's saved again with it
  local e = T.normalise(stored)[1]
  T.applyEdit(e, { name = "x", atMinute = 60 })
  T.align(e, nil)
  ok_(T.isWaiting(e) and e.endsAt == WED + 7 * 3600 + 5 * 60, "edited while waiting: its due time kept")
  ok_(T.toStored({ e })[1].endsAt ~= nil, "saved while waiting: its due time kept")
  ok_(#T.settle({ e }, WED + 8 * 3600) == 1 and e.remaining == T.DAY - 7 * 3600,
    "settle: goes off, then placed at its new time, 01:00")
  -- a paused one: saved and loaded paused, with what it had left
  local p = T.newAlarm("", 425)
  T.align(p, WED)
  T.pause(p)
  local lp = T.normalise(T.toStored({ p }, WED))[1]
  ok_(lp.paused and not T.isWaiting(lp) and lp.endsAt == nil and lp.remaining == 425 * 60,
    "loaded paused: not waiting, what it had left")
  local p0 = T.normalise({ { kind = "alarm", paused = true, remaining = 0, length = T.DAY } })[1]
  ok_(p0.paused and p0.remaining == T.DAY and not T.isFinished(p0), "loaded paused with nothing left: never finished")
  -- PersistentDB gives numbers back as floats: a whole one still counts
  local fl = T.normalise({ { kind = "alarm", atMinute = 425.0, atDay = 1.0, length = 1 } })[1]
  ok_(fl.atMinute == 425 and math.type(fl.atMinute) == "integer" and fl.atDay == 1 and fl.length == T.WEEK,
    "normalise: whole floats kept as the time and day")
  ok_(T.normalise({ { kind = "alarm", atMinute = 7.5 } })[1].atMinute == 0, "normalise: a time that isn't whole: 00:00")
  local finished = T.settle(loaded, WED + 8 * 3600) -- an hour past 07:05
  ok_(#finished == 1 and finished[1] == loaded[1], "settle: the one whose time passed finishes")
  eq(loaded[1].remaining, T.DAY - 55 * 60, "and is placed at the next")
  ok_(not T.isWaiting(loaded[2]) and loaded[2].remaining == T.WEEK - 8 * 3600, "the other placed, no finish")
  -- an edit: the new time and day (the caller places it)
  eq(T.applyEdit(loaded[1], { name = "x", length = 5, atMinute = 60, atDay = 1 }), false, "edit: no finish")
  ok_(loaded[1].atMinute == 60 and loaded[1].atDay == 1 and loaded[1].length == T.WEEK, "edit: daily to Monday")
  T.applyEdit(loaded[1], { name = "x", atMinute = 60 })
  ok_(loaded[1].atDay == nil and loaded[1].length == T.DAY, "edit: back to every day")
  -- the editor's time
  eq(T.parseTimeOfDay("7", "05"), 425, "parse: 07:05")
  eq(T.parseTimeOfDay("", ""), 0, "parse: blank is 00:00")
  eq(T.parseTimeOfDay("24", "0"), nil, "parse: 24:00 refused")
  eq(T.parseTimeOfDay("1", "60"), nil, "parse: 60 minutes refused")
end

print(string.format("timers_spec: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
