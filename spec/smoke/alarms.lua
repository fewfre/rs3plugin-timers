-- spec/smoke/alarms.lua — Alarms: a time of day (UTC), daily or weekly, from the
-- plugin window's reset presets.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

local WED = 1796169600 -- Wed 2 Dec 2026, 00:00 UTC
local DAY = 86400
local r = {}
-- the caret's "Add alarm:" row: the label, then Daily and Weekly on it
-- the time from the PC's clock at load, the game clock agreeing
r.at = function(now) SYS_TIME = now; setMinute(now // 60) end
r.load = function(now)
  r.at(now)
  dofile("main.lua")
  layerSub({ component = comp() })
  ticks(25)
end
r.arrow = function() for _, a in ipairs(VIEW.added) do if a.label == id.Sprite.AIF_DROP_DOWN_ARROW then return a end end end
-- (the row stays open after a pick: open it only if it's closed)
r.add = function(label)
  if not VIEW:find(label) then r.arrow().fn(); logic() end
  VIEW:find(label).fn(); logic()
end
r.dayCombo = function() for _, a in ipairs(WINDOW.added) do
  if a.GetSelectedID and a.o.entries[1].label == "Every day" then return a end end end
r.box = function(value) for _, a in ipairs(WINDOW.added) do
  if a.IsSelected and a.choices[1].value == value then return a end end end
r.near = function(a, b) return math.abs(a - b) < 2 end
r.alarmBuff = function() for _, b in ipairs(BUFFS) do
  if type(b.o.tooltip) == "string" and b.o.tooltip:find("^Went off: ") then return b end end end

-- "Add alarm: Daily", five seconds before midnight: the add window, an alarm's
db["persistent-timers"] = {}
db["persistent-timers-clock"] = {}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
r.load(WED - 5)
r.arrow().fn(); logic()
assert(VIEW:find("Daily").o.inline and VIEW:find("Weekly").o.inline, "Daily and Weekly on the label's row")
r.alarmAt, r.logoutAt = nil, nil
for i, a in ipairs(VIEW.added) do if a == VIEW:find("Daily") then r.alarmAt = i end if a == VIEW:find("Add logout timer") then r.logoutAt = i end end
assert(r.alarmAt < r.logoutAt, "the alarm row above the logout timer's")
r.arrow().fn(); logic()
r.add("Daily")
assert(WINDOW and WINDOW.opts.title == "ADD ALARM" and WINDOW:find("Add alarm"), "the add window, for an alarm")
r.f = fieldsOf(WINDOW)
assert(#r.f == 3 and r.f[1]:GetText() == "" and r.f[1].o.placeholder == "Daily reset" and r.f[2]:GetText() == "00"
  and r.f[3]:GetText() == "00", "its name blank, Daily reset its placeholder, and HH : MM at 00 : 00 (no seconds)")
assert(r.dayCombo():GetSelectedID() == 0, "every day")
assert(r.box("repeats") and r.box("repeats"):IsSelected("repeats") and r.box("repeats").disabled,
  "Repeat shown ticked and greyed out: it always repeats")
assert(r.box("untilDismissed") and not r.box("untilDismissed").disabled and not r.box("untilDismissed"):IsSelected("untilDismissed")
  and r.box("pulse").disabled and r.box("buff").disabled,
  "Show until dismissed offered, off; Pulse and the buff bar greyed out until it's ticked")
r.n = 0; for _, a in ipairs(WINDOW.added) do if a.pick and a.GetValue then r.n = r.n + 1 end end
assert(r.n == 2, "both colours (finished: its ALARM's): " .. r.n)
-- the Day list above the time row
r.dayAt, r.hhAt = nil, nil
for i, a in ipairs(WINDOW.added) do if a == r.dayCombo() then r.dayAt = i end if a == r.f[2] then r.hhAt = i end end
assert(r.dayAt and r.hhAt and r.dayAt < r.hhAt, "Day, then Time")
assert(r.dayCombo().o.inline and WINDOW.added[r.dayAt - 1].content == "Day", "Day labelled on its left")
r.mmAt = nil
for i, a in ipairs(WINDOW.added) do if a == r.f[3] then r.mmAt = i end end
assert(WINDOW.added[r.hhAt - 1].content == "Time" and WINDOW.added[r.mmAt + 1].content == "UTC"
  and WINDOW.added[r.mmAt + 1].o.inline, "Time on the left, UTC after the fields")
assert(WINDOW.added[r.dayAt - 1].o.width == WINDOW.added[r.hhAt - 1].o.width, "Day and Time labels one width")
r.descAt = nil
for i, a in ipairs(WINDOW.added) do if type(a.content) == "string" and a.content:find("^Goes off at this time") then r.descAt = i end end
assert(r.descAt and r.descAt > r.hhAt and WINDOW.added[r.descAt].o.colour == 0x8E8E8EFF,
  "the description below the time, in the descriptions' grey")
r.box("notify"):click("notify")
r.box("untilDismissed"):click("untilDismissed"); logic()
assert(not r.box("pulse").disabled and not r.box("buff").disabled, "ticked: Pulse and the buff bar back")
r.box("pulse"):click("pulse")
r.box("buff"):click("buff")
WINDOW:find("Add alarm").fn(); logic()
r.t = L()[1]
assert(r.t and r.t.atMinute == 0 and r.t.atDay == nil and r.t.length == DAY and r.t.repeats, "added: daily, 00:00")
assert(r.t.remaining > 3 and r.t.remaining <= 5, "placed at midnight: " .. r.t.remaining)
assert(btn("PAUSE") and not btn("PAUSE").disabled, "it can pause")
-- a wide row (284 inside): no Restart, its place left empty, so the buttons line
-- up with other rows' (pause, restart, menu: 22 apart)
assert(not btn("REFRESH") and btn("PAUSE").root.x + 44 == btn("MENU").root.x, "wide: Restart's place left empty")
btn("MENU").action(); logic()
assert(MENU and not MENU:find("Restart") and MENU:find("Edit") and MENU:find("Delete"), "no Restart in its menu")
MENU:find("Edit").fn(); logic()
assert(WINDOW.opts.title == "EDIT ALARM" and WINDOW:find("Save"), "the edit window")
WINDOW:find("Cancel").fn(); logic()

-- midnight: it goes off, then on to the next one
ticks(6 * 50)
assert(popupShows("Daily reset"), "the popup at midnight")
assert(r.near(r.t.remaining, DAY - 1), "then a day to the next: " .. r.t.remaining)
-- ALARM until dismissed: on the row, and in the buff bar
assert(overlayText("ALARM") and r.alarmBuff() and r.alarmBuff().o.tooltip == "Went off: Daily reset"
  and r.alarmBuff().o.label == "DONE", "ALARM on the row, and DONE in the buff bar")
-- paused, it's off: it doesn't count; resumed, it's placed at its next time from
-- then, not from where it was paused
btn("PAUSE").action(); logic(); ticks(25)
assert(r.t.paused and btn("PLAY") and not btn("PLAY").disabled, "paused")
assert(not r.t.wentOff and not overlayText("ALARM") and not r.alarmBuff(), "pausing dismissed it")
r.was = r.t.remaining
ticks(60 * 50)
assert(r.t.remaining == r.was, "paused: it doesn't count")
btn("PLAY").action(); logic()
assert(not r.t.paused and r.near(r.t.remaining, r.was - 60), "resumed: placed from now: " .. r.t.remaining)

-- "Add alarm: Weekly": Wednesday picked; changed to Monday 07:05
r.add("Weekly")
assert(r.dayCombo():GetSelectedID() == 3, "Wednesday")
r.f = fieldsOf(WINDOW)
r.f[2].text, r.f[3].text = "07", "05"
r.dayCombo():pick(1); logic()
WINDOW:find("Add alarm").fn(); logic()
r.w = L()[2]
assert(r.w.atMinute == 425 and r.w.atDay == 1 and r.w.length == 7 * DAY, "added: Monday 07:05")
assert(r.near(r.w.remaining, 5 * DAY + 425 * 60 - 61), "placed: Monday from Wednesday: " .. r.w.remaining)
assert(r.w.name == "" and overlayText("Mon 07:05 UTC"), "blank name, shown as its time")
-- a time that isn't one is refused
r.add("Daily")
fieldsOf(WINDOW)[2].text = "24"
WINDOW:find("Add alarm").fn(); logic()
assert(#L() == 2 and WINDOW and objs[WINDOW], "24:00 refused, the window stays")
WINDOW:find("Cancel").fn(); logic()
PluginShutdown()

-- an hour later: both carry on where they were, nothing goes off
r.load(WED + 3600)
assert(not overlayText("WAITING") and r.near(L()[1].remaining, DAY - 3600), "daily: placed at load")
assert(L()[2].atDay == 1 and L()[2].atMinute == 425 and r.near(L()[2].remaining, 5 * DAY + 425 * 60 - 3600),
  "weekly: still Monday 07:05, placed at load")
assert(not POPUP or not objs[POPUP], "nothing went off")
PluginShutdown()

-- back after its midnight: it goes off once, at load, and is placed at the next
r.load(WED + DAY + 60)
assert(popupShows("Daily reset") and overlayText("ALARM") and r.alarmBuff(), "the missed reset goes off at load")
assert(r.near(L()[1].remaining, DAY - 60 - 0.5), "placed at the next: " .. L()[1].remaining)
-- clicking its buff bar entry dismisses it
assert(r.alarmBuff():click() == true, "the click passes on to later listeners")
logic(); ticks(25)
assert(not L()[1].wentOff and not overlayText("ALARM") and not r.alarmBuff(), "clicking the buff dismissed it")
PluginShutdown()
SYS_TIME = nil
print("OK: alarms")
