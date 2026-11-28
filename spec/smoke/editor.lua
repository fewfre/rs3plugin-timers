-- spec/smoke/editor.lua — The editor's seconds field, and edits past a timer's end.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- seconds in the add window: saved, and filled in again when edited
db["persistent-timers"] = {}
db["persistent-timers-clock"] = {}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
VIEW:find("Add timer").fn(); logic()
local f = fieldsOf(WINDOW)
f[1].text = "Quick"; f[3].text = "1"; f[4].text = "30"
WINDOW:find("Add timer").fn(); logic()
assert(db["persistent-timers"][1].length == 90, "1 min 30 s: 90 s: " .. tostring(db["persistent-timers"][1].length))
f = {}; WINDOW = nil
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
f = fieldsOf(WINDOW)
assert(f[2].text == "" and f[3].text == "01" and f[4].text == "30", "edit: filled in as 01 : 30: "
  .. f[2].text .. "|" .. f[3].text .. "|" .. f[4].text)
f[3].text = ""; f[4].text = "45"
WINDOW:find("Save").fn(); logic()
assert(db["persistent-timers"][1].length == 45, "seconds alone: 45 s")
PluginShutdown()
print("OK: seconds in the editor")

-- editing a running timer below the time it has run finishes it (alarm once);
-- editing a finished one leaves it finished, with no second alarm
db["persistent-timers"] = {}
db["persistent-timers-clock"] = {}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
VIEW:find("Add timer").fn(); logic()
local f = fieldsOf(WINDOW)
f[1].text = "Shorten"; f[3].text = "1"; f[4].text = "30"
local sc; for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then sc = a end end
for _, e in ipairs(sc.o.entries) do if e.label == "Achievement" then sc:pick(e.id) end end; logic()
for _, a in ipairs(WINDOW.added) do if a.IsSelected and a.choices[1].value == "notify" then a:click("notify") end end
WINDOW:find("Add timer").fn(); logic()
assert(db["persistent-timers"][1].notify == true, "the popup ticked")
ticks(60 * 50) -- 60 s of its 90
local before = #played
f = {}; WINDOW = nil
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
f = fieldsOf(WINDOW)
f[3].text = ""; f[4].text = "30"
WINDOW:find("Save").fn(); logic()
assert(#played == before + 1, "shortened below elapsed: the alarm plays once: " .. (#played - before))
assert(popupShows("Shorten") and objs[POPUP], "shortened below elapsed: the popup shows its name")
assert(db["persistent-timers"][1].remaining == 0, "shortened below elapsed: finished, not restarted: "
  .. tostring(db["persistent-timers"][1].remaining))
ticks(50)
assert(#played == before + 1, "no second alarm afterwards")
f = {}; WINDOW = nil
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
f = fieldsOf(WINDOW)
f[1].text = "Renamed"; f[3].text = "2"; f[4].text = ""
WINDOW:find("Save").fn(); logic()
ticks(50)
local s = db["persistent-timers"][1]
assert(#played == before + 1 and s.remaining == 0 and s.length == 120 and s.name == "Renamed",
  "editing a finished timer: stays finished, no alarm: " .. tostring(s.remaining) .. " " .. (#played - before))
PluginShutdown()
print("OK: editing past the end finishes")
