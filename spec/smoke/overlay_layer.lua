-- spec/smoke/overlay_layer.lua — The clock warning under the timers, and the overlay across an unloaded plugin layer.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- the clock warning follows the lines
local four = {}
for i = 1, 4 do four[i] = { name = "w" .. i, length = 3600, remaining = 600 } end
db["persistent-timers"] = four
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true, overlayLayout = "cards" }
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
print("OK: the clock warning, and an unloaded layer")
