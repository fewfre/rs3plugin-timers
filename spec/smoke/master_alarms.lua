-- spec/smoke/master_alarms.lua — Alarms at the game's master volume.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- "Use master volume": the master bus (past the game's sound sliders), saved
db["persistent-timers"] = {}
db["persistent-timers-settings"] = nil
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
local snd = require("src/sound/controller")
snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_PARAMS == nil, "off: plays as before, no params")
mt:click("master"); logic()
assert(db["persistent-timers-settings"].useMasterAudioBus == true, "saved")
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
assert(PLAY_PARAMS == nil and db["persistent-timers-settings"].useMasterAudioBus == false, "off again")
PluginShutdown()
for _, i in ipairs(INSTANCES) do i.playing = false end
print("OK: master volume alarms")
