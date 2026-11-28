-- spec/smoke/catch_up.lua — Catching up on time logged out, from the game clock.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- log back in after 10 minutes away: running timers catch up, paused ones don't
db["persistent-timers"] = {
  { name = "long", length = 3600, remaining = 1000 },
  { name = "short", length = 600, remaining = 100, sound = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3", notify = true },
  { name = "held", length = 600, remaining = 300, paused = true },
  { name = "other", length = 600, remaining = 50, sound = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3", notify = true },
}
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 10)
local before = #played
dofile("main.lua")
-- caught up at load, before the overlay's first draw: at least 600 s away
assert(math.abs(L()[1].remaining - 400) < 1e-3, "long caught up at load: " .. L()[1].remaining)
local shown; for _, k in ipairs(PANEL.content.kids) do for _, t in ipairs(k.kids or {}) do if t.content == "06:40" then shown = true end end end
assert(shown, "overlay's first build already shows the caught-up time")
ticks(25)
assert(math.abs(L()[1].remaining - 399.5) < 1e-3, "then counts down normally: " .. L()[1].remaining)
-- "short" and "other" both finished while away, both with the same alarm: it plays once, one popup with both
assert(L()[2].remaining == 0 and L()[4].remaining == 0, "both finished while away")
assert(played[#played] == "#11" and #played == before + 1, "the shared alarm plays once: " .. (#played - before))
assert(popupShows("short") and popupShows("other") and POPUP.opts.title == "TIMERS FINISHED", "one popup listing both")
assert(L()[3].remaining == 300, "paused timer untouched")
-- the minute changes 0.5 s later: exactly 660 s have now passed since the save
setMinute(M0 + 11); ticks(25)
assert(math.abs(L()[1].remaining - (1000 - 660)) < 1e-3, "missed seconds added: " .. L()[1].remaining)
PluginShutdown()
assert(math.abs(tonumber(db["persistent-timers-clock"].wall) - (M0 + 11) * 60) < 1e-6, "save time kept exactly (a 32-bit float would round it to 128 s)")
local rawLong = rawget(db, "persistent-timers-saved").timers[1]
assert(type(rawLong.endsAt) == "string" and math.abs(tonumber(rawLong.endsAt) - (M0 * 60 + 1000)) < 1e-6 and rawLong.remaining == nil,
  "a running timer is saved by its end time, exactly: " .. tostring(rawLong.endsAt))
print("OK: catch-up after time away")

-- the catch-up at the first minute change is only for the timers loaded from the
-- save (their time left assumed the minute's start): one resumed after load counts
-- real ticks and isn't docked (it was, by up to a minute: it finished early)
db["persistent-timers"] = {
  { name = "long", length = 3600, remaining = 1000 },
  { name = "held", length = 600, remaining = 300, paused = true },
}
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 10)
dofile("main.lua")
btn("PLAY").action(); logic() -- resume "held", 2 ticks in
assert(not L()[2].paused, "held resumed")
ticks(48)
setMinute(M0 + 11); ticks(25) -- the minute changes: 60 s more than the ticks says the clock
assert(math.abs(L()[1].remaining - (1000 - 660 - 0.48)) < 1e-3, "the loaded timer still catches up (seen 24 ticks ago): " .. L()[1].remaining)
assert(L()[2].remaining > 298, "the resumed one isn't docked the minute: " .. L()[2].remaining)
ticks(2975); setMinute(M0 + 12); ticks(25) -- tick 3075: the next minute, on time
assert(math.abs(L()[2].remaining - (300 - 3074 * 0.02)) < 1e-3, "nor at the next minute change: " .. L()[2].remaining)
-- ticks missed later (the clock a minute ahead of them) count for every timer again
local long, held = L()[1].remaining, L()[2].remaining
setMinute(M0 + 13); ticks(25)
assert(math.abs(L()[1].remaining - (long - 60)) < 0.6 and math.abs(L()[2].remaining - (held - 60)) < 0.6,
  "a later catch-up counts for both: " .. L()[1].remaining .. ", " .. L()[2].remaining)
PluginShutdown()

-- the minute changes with nothing missed (the clock was hidden a while, so the save
-- plus the ticks was already past the reading's minute start): nothing is owed any
-- more, so a later catch-up still counts for every timer
db["persistent-timers"] = {
  { name = "long", length = 3600, remaining = 1000 },
  { name = "held", length = 600, remaining = 300, paused = true },
}
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 50) }
setMinute(M0 - 1) -- hidden
dofile("main.lua")
btn("PLAY").action(); logic() -- "held" runs on real ticks
ticks(1498) -- 30 s
setMinute(M0 + 1); ticks(25) -- shown: the save + 30.5 s is 20 s past its start
assert(not overlayText("WAITING"), "settled")
ticks(2000); setMinute(M0 + 2); ticks(25) -- changes after the ticks passed its start
local long0, held0 = L()[1].remaining, L()[2].remaining
setMinute(M0 + 3); ticks(25) -- a minute skipped later
local longDocked, heldDocked = long0 - L()[1].remaining, held0 - L()[2].remaining
assert(heldDocked > 50 and math.abs(heldDocked - longDocked) < 1e-3,
  "the later catch-up counts for both: " .. longDocked .. ", " .. heldDocked)
PluginShutdown()

-- a failed read (nil) and the same minute back isn't a minute change: the loaded
-- timer still owes the catch-up, and the one resumed after load isn't docked it
db["persistent-timers"] = {
  { name = "long", length = 3600, remaining = 1000 },
  { name = "held", length = 600, remaining = 300, paused = true },
}
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 10)
dofile("main.lua")
btn("PLAY").action(); logic()
ticks(48)
setMinute(nil); ticks(25)
setMinute(M0 + 10); ticks(25)
setMinute(M0 + 11); ticks(25)
assert(L()[1].remaining < 1000 - 600 - 50, "the loaded timer still caught up: " .. L()[1].remaining)
assert(L()[2].remaining > 297, "the resumed one isn't docked: " .. L()[2].remaining)
PluginShutdown()

-- a loaded repeating timer that finishes before the minute changes still owes it:
-- its next round carries the excess on (else every round is late by it)
db["persistent-timers"] = { { name = "rep", length = 300, remaining = 610, repeats = true } }
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 10)
dofile("main.lua")
ticks(15 * 50) -- it finishes 10 s in, into its next round
assert(math.abs(L()[1].remaining - 295) < 1e-3, "next round: " .. L()[1].remaining)
setMinute(M0 + 11); ticks(25) -- the minute changes: logged in 45 s into it
assert(math.abs(L()[1].remaining - (295 - 45)) < 1e-3, "its next round is docked the 45 s: " .. L()[1].remaining)
PluginShutdown()

-- saved before the minute changes: a timer that counted real ticks is saved by the
-- latest end it can have (the minute's end + what's left), so it errs late; one
-- that owes the catch-up by its own end
db["persistent-timers"] = {
  { name = "old", length = 3600, remaining = 1000 },
  { name = "new", length = 600, remaining = 600, paused = true },
}
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 10)
dofile("main.lua")
btn("PLAY").action(); logic() -- "new" runs from here
ticks(48)
PluginShutdown()
local raw = rawget(db, "persistent-timers-saved").timers
assert(math.abs(tonumber(raw[1].endsAt) - (M0 * 60 + 1000)) < 1e-3, "owed: its own end: " .. raw[1].endsAt)
assert(math.abs(tonumber(raw[2].endsAt) - ((M0 + 11) * 60 + 600 - 49 * 0.02)) < 1e-3, "real ticks: the latest end: " .. raw[2].endsAt)
print("OK: the catch-up is only for timers loaded from the save")

-- clock not readable at load: the timer waits, then catches up on the first tick
db["persistent-timers"] = { { name = "x", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(nil)
dofile("main.lua")
assert(db["persistent-timers"][1].remaining == 1000, "nothing to go on at load")
assert(overlayText("WAITING") and overlayText("Checking the time..."), "the timer waits; the overlay says why")
setMinute(M0 + 5); logic()
assert(math.abs(db["persistent-timers"][1].remaining - (1000 - 300)) < 1e-6, "caught up on the first tick: " .. db["persistent-timers"][1].remaining)
PluginShutdown()
print("OK: catch-up when the clock arrives after load")
