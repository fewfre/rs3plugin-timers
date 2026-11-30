-- spec/smoke/dev.lua — Dev plugins: what they log, and "Reset all settings".
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- a dev plugin logs what failed: an alarm that doesn't play
local devLogged = {}
log = function(text) devLogged[#devLogged + 1] = text end
local realPlay = audio.Play
audio.Play = function() error("no such sound") end
Plugin.RemoteID = -4
local Sound3 = dofile("src/sound/controller.lua")
assert(Sound3.playID(123) == nil and #devLogged == 1 and devLogged[1]:find("sound 123 didn't play"), "dev: failed alarm logged")
Plugin.RemoteID = nil
assert(Sound3.playID(123) == nil and #devLogged == 1, "published: nothing logged")
audio.Play = realPlay
-- ...and when it loads and shuts down (to see whether logging out shuts it down)
Plugin.RemoteID = -4
db["persistent-timers"] = { { name = "l", length = 600, remaining = 300 } }
dofile("main.lua")
loggedLine = function(pattern) for _, l in ipairs(devLogged) do if l:find(pattern) then return l end end end
assert(loggedLine("loaded: 1 timers"), "dev: load logged")
PluginShutdown()
assert(devLogged[#devLogged - 1]:find("shutdown: start, 1 timers %(1 running%)") and devLogged[#devLogged]:find("shutdown: done"),
  "dev: shutdown logged, start and end")
Plugin.RemoteID = nil
log = nil
print("OK: dev logging")

-- dev plugins: "Reset all settings" puts every setting back to its default and
-- forgets the saved ones; the timers stay. Published plugins have no such button.
db["persistent-timers"] = { { name = "keep me", length = 600, remaining = 300 } }
db["persistent-timers-settings"] = { overlayX = 500, overlayY = 300, overlayWidth = 450, overlayVisible = false, overlayHeader = false, overlayLayout = "cards",
  overlayCompact = true, overlayColumns = 3, overlayOpacity = 20, overlayManualHeight = true, overlayHeight = 200, popupX = 10, popupY = 20,
  popupSeconds = 0, alarmVolume = "custom", customVolume = 30 }
LOGIN_MUSIC.setting = 40
dofile("main.lua")
layerSub({ component = comp() })
assert(not VIEW:find("Reset all settings") and not VIEW:find("Crash client"), "published: no reset or crash button")
PluginShutdown()
Plugin.RemoteID = -6
dofile("main.lua")
local r = { parent = comp() } -- one local: the main chunk is near Lua's 200
layerSub({ component = r.parent })
r.oldView = VIEW
assert(VIEW:find("Reset all settings"), "dev: the reset button")
r.crashKey, r.before = nil, #played
id.StyleSheet = { BUTTON_DEFAULT = 55 }
ui.StyleSheets = { Find = function() return { GetValue = function(_, key) r.crashKey = key end } end }
rawset(ui, "StyleValue", { input = { content = 2547175058 }, other = { key = 12 } })
VIEW:find("Crash client").fn(); logic()
assert(played[r.before + 1] == "#48144" and #played == r.before + 3, "dev: Crash client plays the sounds that crashed it")
assert(r.crashKey == 2547175058, "dev: then reads a stylesheet key of 2^31 or more: " .. tostring(r.crashKey))
ui.StyleSheets, ui.StyleValue, id.StyleSheet = nil, nil, nil
for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.overlay ~= nil then a:click("overlay") end end
logic(); logic() -- shown (it was saved hidden), then resized just before: its width save is pending
PANEL:SetSize(400, PANEL.opts.height); logic()
VIEW:find("Reset all settings").fn(); logic(); logic()
ticks(30) -- past when that save would have run
r.d = require("src/settings").DEFAULTS
assert(db["persistent-timers-settings"] == nil, "saved settings forgotten")
assert(db["persistent-timers-saved"] and #LIVE["persistent-timers-saved"].timers == 1, "timers kept")
assert(PANEL and objs[PANEL] and PANEL.opts.x == r.d.overlayX and PANEL.opts.width == r.d.overlayWidth, "the overlay at the default spot and width")
assert(VIEW ~= r.oldView and not objs[r.oldView] and r.parent.kids[#r.parent.kids] == VIEW.root, "the plugin window built again in place")
for _, a in ipairs(VIEW.added) do
  if a.GetSelectedValue and #a.choices > 1 then r.layout = a:GetSelectedValue()
  elseif a.IsSelected and a.sel.compact ~= nil then r.compact = a:IsSelected("compact")
  elseif a.GetSelectedValue and a.choices[1].value == "game" then r.alarms = a:GetSelectedValue()
  elseif a.o and a.o.min == 1 and a.o.max == 10 then r.columns = a:GetValue() end
end
assert(r.layout == "list" and r.compact == false and r.alarms == "game" and r.columns == 10, "the controls show the defaults")
PLAY_PARAMS = nil
require("src/sound/controller").play("CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3")
assert(PLAY_PARAMS == nil and LOGIN_MUSIC.setting == 40, "alarms at game volume again (it was custom), the login music volume back")
PluginShutdown()
Plugin.RemoteID = nil
print("OK: dev reset all settings")
