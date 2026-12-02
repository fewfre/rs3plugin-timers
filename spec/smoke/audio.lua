-- spec/smoke/audio.lua — The plugin window's Audio choice: how alarms play.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- Game volume (the default): no parameters, the login music volume untouched
db["persistent-timers"] = {}
db["persistent-timers-settings"] = nil
LOGIN_MUSIC.setting, LOGIN_MUSIC.sets = 40, 0
dofile("main.lua")
layerSub({ component = comp() })
local A = {} -- one local: the main chunk is near Lua's 200
A.snd = require("src/sound/controller")
A.radio = function(key)
  for _, a in ipairs(VIEW.added) do if a.GetSelectedValue and a.choices[1].value == key then return a end end
end
A.icon = function(key) -- the info icon right after a choice's row
  for i, a in ipairs(VIEW.added) do if a == A.radio(key) then return VIEW.added[i + 1] end end
end
A.slider = function() -- the custom volume slider, after its label
  for i, a in ipairs(VIEW.added) do
    if type(a.content) == "string" and a.content:find("^Custom volume: ") then return VIEW.added[i + 1], a end
  end
end
A.picked = function()
  local out = {}
  for _, key in ipairs({ "game", "full", "custom" }) do out[#out + 1] = tostring(A.radio(key):GetSelectedValue()) end
  return table.concat(out, ",")
end
assert(A.picked() == "game,nil,nil", "Game volume picked by default: " .. A.picked())
assert(A.icon("game").o.tooltip:find("Sound Effects volume") and A.icon("full").o.tooltip:find("master volume")
  and A.icon("custom").o.tooltip:find("login screen music volume"), "each choice has its info icon")
assert(A.slider() and A.slider().disabled and A.slider():GetValue() == 100, "the custom volume slider: greyed out, 100%")
A.snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_PARAMS == nil and LOGIN_MUSIC.sets == 0, "game volume: plays as the game's effects, login music untouched")

-- Full volume: the master bus, previewed when picked
A.before = #played
A.radio("full"):SetSelectedValue("full"); logic()
assert(db["persistent-timers-settings"].alarmVolume == "full" and A.picked() == "nil,full,nil", "full: saved, the others cleared: " .. A.picked())
assert(#played == A.before + 1 and PLAY_BUS == audio.AudioBus.MASTER and PLAY_VOLUME == nil, "previewed on the master bus, no volume")
assert(A.slider().disabled and LOGIN_MUSIC.sets == 0, "the slider still greyed out")
-- a timer finishing plays its alarm there too
PluginShutdown()
db["persistent-timers"] = { { name = "loud", length = 600, remaining = 1, sound = "LEVEL_UP_SPARKLE" } }
db["persistent-timers-clock"] = nil -- no catch-up at load: it finishes while running
dofile("main.lua")
layerSub({ component = comp() })
PLAY_BUS = nil
ticks(2 * 50)
assert(played[#played] == "#12" and PLAY_BUS == audio.AudioBus.MASTER, "finish alarm on the master bus: " .. tostring(PLAY_BUS))
-- and one that ran out while away, as it finishes at load (the login catch-up)
PluginShutdown()
db["persistent-timers"] = { { name = "away", length = 600, remaining = 100, sound = "LEVEL_UP_SPARKLE" } }
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 10)
PLAY_BUS, A.before = nil, #played
dofile("main.lua")
layerSub({ component = comp() })
assert(#played == A.before + 1 and PLAY_BUS == audio.AudioBus.MASTER, "catch-up alarm at load on the master bus: " .. tostring(PLAY_BUS))
db["persistent-timers"] = {}

-- Custom volume: the login music bus, at the login music volume, which it holds
A.radio("custom"):SetSelectedValue("custom"); logic()
assert(db["persistent-timers-settings"].alarmVolume == "custom" and A.picked() == "nil,nil,custom", "custom: saved: " .. A.picked())
assert(PLAY_BUS == 3 and LOGIN_MUSIC.setting == 255, "previewed on the login music bus, its volume at 100%: " .. LOGIN_MUSIC.setting)
assert(not A.slider().disabled and db["persistent-timers-original-login-music"].volume == 40
  and db["persistent-timers-original-login-music"].level == 255, "the slider enabled; the player's 40 saved, with the level set")
A.before = #played
A.writes = writes
A.slider():SetValue(60); logic()
A.slider():SetValue(40); logic()
assert(LOGIN_MUSIC.setting == 102 and select(2, A.slider()).content == "Custom volume: 40%"
  and db["persistent-timers-original-login-music"].level == 255 and writes == A.writes, "applied as it moves, nothing written yet: " .. LOGIN_MUSIC.setting)
assert(db["persistent-timers-settings"].customVolume == 100 and #played == A.before, "not saved or previewed mid-drag")
ticks(30)
assert(db["persistent-timers-settings"].customVolume == 40 and #played == A.before + 1 and PLAY_BUS == 3
  and db["persistent-timers-original-login-music"].level == 102 and writes == A.writes + 2, "saved (settings, level) and previewed once still")

-- a finishing timer plays there too; shutdown puts the player's own volume back
PluginShutdown()
assert(LOGIN_MUSIC.setting == 40 and LOGIN_MUSIC.setType == "integer", "shutdown: the player's login music volume back, an integer: " .. LOGIN_MUSIC.setting)
db["persistent-timers"] = { { name = "custom", length = 600, remaining = 1, sound = "LEVEL_UP_SPARKLE" } }
db["persistent-timers-clock"] = nil -- no catch-up at load: it finishes while running
dofile("main.lua")
layerSub({ component = comp() })
assert(LOGIN_MUSIC.setting == 102 and A.picked() == "nil,nil,custom" and A.slider():GetValue() == 40, "kept after a reload, and held again")
PLAY_BUS = nil
ticks(2 * 50)
assert(played[#played] == "#12" and PLAY_BUS == 3, "finish alarm on the login music bus: " .. tostring(PLAY_BUS))

-- a crash, forged after a clean shutdown: the option left at the alarms' level, the
-- player's own saved. The next load knows it, rather than taking that level for theirs
PluginShutdown()
LOGIN_MUSIC.setting, db["persistent-timers-original-login-music"] = 102, { volume = 40, level = 102 }
dofile("main.lua")
layerSub({ component = comp() })
assert(LOGIN_MUSIC.setting == 102 and db["persistent-timers-original-login-music"].volume == 40, "after a crash: held, the player's 40 kept")
-- and with another choice since (saved, then the crash): the load itself puts it back
PluginShutdown()
LOGIN_MUSIC.setting, db["persistent-timers-original-login-music"] = 102, { volume = 40, level = 102 }
db["persistent-timers-settings"].alarmVolume = "full"
dofile("main.lua")
assert(LOGIN_MUSIC.setting == 40 and db["persistent-timers-original-login-music"] == nil, "after a crash, not custom: put back at load")
PluginShutdown()
-- the option not at the saved level (the client kept the player's value, and they set
-- 70 on the login screen since): theirs stands, held now and put back at shutdown
LOGIN_MUSIC.setting, db["persistent-timers-original-login-music"] = 70, { volume = 40, level = 102 }
db["persistent-timers-settings"].alarmVolume = "custom"
dofile("main.lua")
assert(LOGIN_MUSIC.setting == 102 and db["persistent-timers-original-login-music"].volume == 70, "after a crash, changed since: the player's 70 held")
PluginShutdown()
assert(LOGIN_MUSIC.setting == 70, "and 70 put back: " .. LOGIN_MUSIC.setting)
-- the crash case again, should the client apply a Set later (setting not updated at
-- once): the player's 40 still held, the custom level still set, a failed Set logged
local realSet, sets = LOGIN_MUSIC.Set, {}
---@diagnostic disable-next-line: duplicate-set-field
LOGIN_MUSIC.Set = function(_, v) sets[#sets + 1] = v; return false end
LOGIN_MUSIC.setting, db["persistent-timers-original-login-music"] = 102, { volume = 40, level = 102 }
dofile("main.lua")
assert(sets[1] == 40 and sets[2] == 102 and db["persistent-timers-original-login-music"].volume == 40,
  "after a crash, a Set applied later: 40 held, 102 set: " .. table.concat(sets, ","))
PluginShutdown()
assert(sets[3] == 40, "and 40 put back at shutdown")
LOGIN_MUSIC.Set = realSet
LOGIN_MUSIC.setting, db["persistent-timers-original-login-music"] = 40, nil
db["persistent-timers-settings"].alarmVolume = "custom"
dofile("main.lua")
layerSub({ component = comp() })

-- back to Game volume: the login music volume back at once
A.radio("game"):SetSelectedValue("game"); logic()
assert(LOGIN_MUSIC.setting == 40 and db["persistent-timers-original-login-music"] == nil and A.picked() == "game,nil,nil" and A.slider().disabled, "game again: login music back and forgotten, slider greyed")
A.snd.play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_PARAMS == nil and db["persistent-timers-settings"].alarmVolume == "game", "plays as the game's effects again")
PluginShutdown()
assert(LOGIN_MUSIC.setting == 40, "untouched at shutdown")
for _, i in ipairs(INSTANCES) do i.playing = false end
print("OK: audio choice")
