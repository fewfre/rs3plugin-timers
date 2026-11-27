-- spec/smoke/master_alarms.lua — Alarms at the game's master volume.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- the countdown re-sizes when its format changes, and the name gets the room back
db["persistent-timers"] = {
  { name = "A rather long timer name here", length = 7200, remaining = 3600.4 },
  { name = "week", length = 7 * 86400, remaining = 3 * 86400 + 3600 },
}
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, layout = "list" }
db["persistent-timers-clock"] = nil
dofile("main.lua")
layerSub({ component = comp() })
local function cellOf(name)
  for _, k in ipairs(PANEL.content.kids) do
    local nameT, timeT
    for _, t in ipairs(k.kids or {}) do
      if type(t.content) == "string" and t.content:find("^" .. name:sub(1, 3)) then nameT = t end
      if type(t.content) == "string" and (t.content:find("%d:%d") or t.content:find("%dd %dh")) then timeT = t end
    end
    if nameT and timeT then return nameT, timeT end
  end
end
local longName, longTime = cellOf("A rather")
assert(longTime.content == "1h 00:00" and longTime.width == 8 * 7 + 8, "hours: " .. longTime.content .. " " .. longTime.width)
local nameBefore = longName.width
local _, weekTime = cellOf("week")
assert(weekTime.content == "3d 1h" and weekTime.width == 5 * 7 + 8, "over 48 hours: days and hours: " .. weekTime.content)
ticks(50)
longName, longTime = cellOf("A rather")
assert(longTime.content == "59:59" and longTime.width == 5 * 7 + 8, "under an hour: narrower: " .. longTime.content .. " " .. longTime.width)
assert(longName.width > nameBefore and longName.width == (284 // 2) - (43 // 2) - 10, "the name gets the room: " .. longName.width)
PluginShutdown()

-- "Use master volume": the master bus (past the game's sound sliders), saved
db["persistent-timers"] = {}
db["persistent-timers-overlay"] = nil
dofile("main.lua")
layerSub({ component = comp() })
local function masterToggle()
  for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.master ~= nil then return a end end
end
local function masterNote()
  for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("even when they are at 100%%") then return a end end
end
local mt = masterToggle()
assert(mt and mt:IsSelected("master") == false and masterNote(), "off by default, and says it's louder")
local snd = require("src/sound")
snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_PARAMS == nil, "off: plays as before, no params")
mt:click("master"); logic()
assert(db["persistent-timers-overlay"].masterAlarms == true, "saved")
snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_BUS == audio.AudioBus.MASTER and PLAY_VOLUME == nil, "on: the master bus, no volume")
-- a timer finishing plays its alarm there too (not just the editor's preview)
PluginShutdown()
db["persistent-timers"] = { { name = "loud", length = 600, remaining = 1, sound = "LEVEL_UP_SPARKLE" } }
db["persistent-timers-clock"] = nil -- no catch-up at load: it finishes while running
dofile("main.lua")
PLAY_PARAMS, PLAY_BUS = nil, nil
local before = #played
ticks(2 * 50)
assert(#played == before + 1 and played[#played] == "#12" and PLAY_BUS == audio.AudioBus.MASTER,
  "finish alarm on the master bus: " .. tostring(PLAY_BUS) .. " " .. (#played - before) .. " " .. tostring(played[#played]))
PluginShutdown()
dofile("main.lua")
layerSub({ component = comp() })
assert(masterToggle():IsSelected("master") == true, "kept after a reload")
snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_BUS == audio.AudioBus.MASTER, "and still applied")
masterToggle():click("master"); logic()
snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_PARAMS == nil and db["persistent-timers-overlay"].masterAlarms == false, "off again")
PluginShutdown()
for _, i in ipairs(INSTANCES) do i.playing = false end
print("OK: master volume alarms")
