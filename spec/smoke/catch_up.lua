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
