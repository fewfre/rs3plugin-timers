-- spec/smoke/review_fixes.lua — Assorted fixes (the clock warning, unloaded layers, the popup across reloads), and the dev reset.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- the clock warning follows the lines; the overlay lets go of an unloaded layer;
-- the popup's duration and position after a reload
local four = {}
for i = 1, 4 do four[i] = { name = "w" .. i, length = 3600, remaining = 600 } end
db["persistent-timers"] = four
db["persistent-timers-overlay"] = { x = 40, y = 120, width = 300, visible = true, layout = "cards",
  popupSeconds = 5.0, popupX = 5000, popupY = 5000 }
LAYER.interfaceID = 88
nextMinute() -- past the save's minute: the time is known, then the clock stops changing
dofile("main.lua")
layerSub({ component = comp() })
ticks(76 * 50) -- the game clock not changing: the warning shows
local function warnLine()
  for _, k in ipairs(PANEL.content.kids) do
    if type(k.content) == "string" and k.content:find("Game clock hidden") then return k end
  end
end
assert(warnLine() and warnLine().y == 2 * 44 + 4 + 4, "warning under two lines of cards: " .. tostring(warnLine() and warnLine().y))
-- its tooltip is on an (i) right after the text, not on the text
local function warnIcon()
  for _, k in ipairs(PANEL.content.kids) do if k.spriteID == 503 then return k end end
end
local warnTip; for _, t in ipairs(TIPS) do if objs[t] and t.target == warnIcon() then warnTip = t end end
assert(warnIcon() and warnIcon().enabled and warnTip and warnTip.text.text:find("only updates its clock"), "the (i) carries the tooltip")
assert(warnIcon().x == 4 + #warnLine().content * 7 + 4 and warnIcon().y == warnLine().y + 1,
  "...placed after the text: " .. tostring(warnIcon().x) .. ", " .. tostring(warnIcon().y))
for _, t in ipairs(TIPS) do assert(not (objs[t] and t.target == warnLine()), "no tooltip on the text itself") end
assert(warnLine().enabled, "the text still takes clicks (closing a menu)")
PANEL.dockResize.dragState = {}
PANEL:SetSize(600, PANEL.height); logic()
assert(warnLine().y == 44 + 4, "...and under the one line left after widening: " .. warnLine().y)
PANEL.dockResize.dragState = nil; ticks(27)
-- a duration saved as a float (as PersistentDB hands it back) shows as a whole number
local secsField; for _, a in ipairs(VIEW.added) do if a.GetText then secsField = a end end
assert(secsField.text == "5", "popup seconds after a reload: " .. secsField.text)
-- a popup position saved in a larger game window: shown on screen, the saved one kept
VIEW:find("Show test popup").fn(); logic()
assert(POPUP.opts.x + POPUP.opts.width <= LAYER.width and POPUP.opts.y + POPUP.opts.height <= LAYER.height,
  "popup on screen: " .. POPUP.opts.x .. ", " .. POPUP.opts.y)
assert(db["persistent-timers-overlay"].popupX == 5000, "saved position kept")
-- resetting the position keeps what the popup says
POPUP:Close(); logic()
VIEW:find("Show test popup").fn(); logic()
local popupLines = {}
for _, a in ipairs(POPUP.added) do popupLines[#popupLines + 1] = a.content end
VIEW:find("Reset popup position").fn(); logic()
local after = {}
for _, a in ipairs(POPUP.added) do after[#after + 1] = a.content end
assert(#after == #popupLines and after[1] == popupLines[1] and db["persistent-timers-overlay"].popupX == nil,
  "reset moves the popup, keeping its lines")
POPUP:Close(); logic()
-- a layer missing for a while with its interface loaded: the panel stays
local keptPanel = PANEL
LAYER_GONE = true; ticks(30); LAYER_GONE = false; logic()
assert(PANEL == keptPanel and objs[PANEL], "panel kept while its interface stays loaded")
-- the plugin layer unloaded (the lobby): the overlay forgets its panel without
-- touching its own plain parts there, and builds again once the layer is back
local oldPanel, oldDrag = PANEL, dragLayer()
assert(oldDrag, "unlocked: a drag layer")
DEAD[88] = true
logic()
assert(not objs[oldPanel] and not oldDrag.dead, "panel let go; the drag layer on the unloaded layer left alone")
DEAD[88] = nil
ticks(25)
assert(PANEL ~= oldPanel and objs[PANEL] and dragLayer(), "built again once the layer is back")
PluginShutdown()
LAYER.interfaceID = nil
-- a dev plugin logs what failed: an alarm that doesn't play
local devLogged = {}
log = function(text) devLogged[#devLogged + 1] = text end
local realPlay = audio.Play
audio.Play = function() error("no such sound") end
Plugin.RemoteID = -4
local Sound3 = dofile("src/sound.lua")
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
print("OK: review fixes")

-- dev plugins: "Reset all settings" puts every setting back to its default and
-- forgets the saved ones; the timers stay. Published plugins have no such button.
db["persistent-timers"] = { { name = "keep me", length = 600, remaining = 300 } }
db["persistent-timers-overlay"] = { x = 500, y = 300, width = 450, visible = false, showHeader = false, layout = "cards",
  compact = true, columns = 3, opacity = 20, manualHeight = true, height = 200, popupX = 10, popupY = 20,
  popupSeconds = 0, masterAlarms = true }
dofile("main.lua")
layerSub({ component = comp() })
assert(not VIEW:find("Reset all settings"), "published: no reset button")
PluginShutdown()
Plugin.RemoteID = -6
dofile("main.lua")
local r = { parent = comp() } -- one local: the main chunk is near Lua's 200
layerSub({ component = r.parent })
r.oldView = VIEW
assert(VIEW:find("Reset all settings"), "dev: the reset button")
for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.overlay ~= nil then a:click("overlay") end end
logic(); logic() -- shown (it was saved hidden), then resized just before: its width save is pending
PANEL:SetSize(400, PANEL.opts.height); logic()
VIEW:find("Reset all settings").fn(); logic(); logic()
ticks(30) -- past when that save would have run
r.d = require("src/store").OVERLAY_DEFAULTS
assert(db["persistent-timers-overlay"] == nil, "saved settings forgotten")
assert(db["persistent-timers-saved"] and #LIVE["persistent-timers-saved"].timers == 1, "timers kept")
assert(PANEL and objs[PANEL] and PANEL.opts.x == r.d.x and PANEL.opts.width == r.d.width, "the overlay at the default spot and width")
assert(VIEW ~= r.oldView and not objs[r.oldView] and r.parent.kids[#r.parent.kids] == VIEW.root, "the plugin window built again in place")
for _, a in ipairs(VIEW.added) do
  if a.GetSelectedValue then r.layout = a:GetSelectedValue()
  elseif a.IsSelected and a.sel.compact ~= nil then r.compact = a:IsSelected("compact")
  elseif a.IsSelected and a.sel.master ~= nil then r.alarms = a:IsSelected("master")
  elseif a.o and a.o.min == 1 and a.o.max == 10 then r.columns = a:GetValue() end
end
assert(r.layout == "list" and r.compact == false and r.alarms == false and r.columns == 10, "the controls show the defaults")
PluginShutdown()
Plugin.RemoteID = nil
print("OK: dev reset all settings")
