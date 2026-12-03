-- spec/smoke/overlay_lock_opacity.lua — The interface lock and dragging, and the overlay's opacity and border.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- the interface lock: unlocked, the header (or the title bar) drags the overlay
-- with no Alt; locked, nothing does
db["persistent-timers"] = { { name = "d1", length = 3600, remaining = 600 } }
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = nil
dofile("main.lua")
layerSub({ component = comp() })
local d = dragLayer()
assert(d and d.clickthrough == false, "unlocked: a drag layer over the header")
assert(d.x == 40 + 4 and d.y == 120 + 4 and d.height == 26, "on the band: " .. d.x .. "," .. d.y)
assert(d.width == btn("PLUS").root.x - 2 and btn("PLUS").root.x < btn("LIST_LAYOUT").root.x, "up to the header buttons (add, then layout): " .. d.width)
-- a drag: the overlay follows the raw mouse, held on screen, and the spot is saved
MOUSE.x, MOUSE.y = 100, 130
d.hooks[ui.Hook.ONCLICK](d, 50, 6)
MOUSE.x, MOUSE.y = 160, 100
d.hooks[ui.Hook.ONHOLD](d, 0, 0)
assert(PANEL.root.x == 100 and PANEL.root.y == 90, "moved with the mouse: " .. PANEL.root.x .. "," .. PANEL.root.y)
assert(d.x == 0 and d.width == LAYER.width, "the drag layer covers the screen while held")
assert(CLAMPS and CLAMPS > 0, "PrettyUI told where the panel is now")
MOUSE.x, MOUSE.y = -5000, 100
d.hooks[ui.Hook.ONHOLD](d, 0, 0)
assert(PANEL.root.x == 0, "held on screen: " .. PANEL.root.x)
d.hooks[ui.Hook.ONRELEASE](d); logic()
assert(db["persistent-timers-settings"].overlayX == 0 and db["persistent-timers-settings"].overlayY == 90, "spot saved")
assert(d.x == 0 + 4 and d.height == 26, "back over the band")
-- an Alt-drag by PrettyUI raises the panel over the drag layer: raised again after
PANEL.dragState = {}; logic()
PANEL.dragState = nil; logic()
assert(d.front == FRONT, "drag layer raised after PrettyUI's drag")
-- PrettyUI moved the panel (Alt-drag, or held on screen): the drag layer follows
PANEL.root.x = 300; logic()
assert(d.x == 300 + 4, "drag layer follows the panel: " .. d.x)
-- rebuilt mid-drag (here, Compact ticked in the plugin window): the drag ends where
-- it got to, saved, and the new panel and drag layer are there, over the band
do local compactBox; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.compact ~= nil then compactBox = a end end
  MOUSE.x, MOUSE.y = 100, 130
  d.hooks[ui.Hook.ONCLICK](d, 50, 6)
  MOUSE.x, MOUSE.y = 120, 140
  d.hooks[ui.Hook.ONHOLD](d, 0, 0)
  assert(PANEL.root.x == 320 and PANEL.root.y == 100 and d.width == LAYER.width, "dragging: " .. PANEL.root.x)
  local oldPanel = PANEL
  compactBox:click("compact"); ticks(3)
  local s = db["persistent-timers-settings"]
  assert(PANEL ~= oldPanel and s.overlayCompact == true, "rebuilt")
  assert(s.overlayX == 320 and s.overlayY == 100 and PANEL.root.x == 320 and PANEL.root.y == 100,
    "where the drag got to is saved, and the new panel is there: " .. tostring(s.overlayX) .. "," .. tostring(s.overlayY))
  local nd = dragLayer()
  assert(d.dead and nd and nd ~= d and nd.x == 320 + 4 and nd.y == 100 + 4 and nd.height == 26, "a new drag layer, over the band")
  compactBox:click("compact"); ticks(3)
  d = dragLayer() end
-- locked: no drag layer (and a click on a stale one does nothing)
---@diagnostic disable-next-line: missing-fields
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = { value = 1 }
ticks(25)
assert(not dragLayer() and d.dead, "locked: no drag layer")
assert(not PANEL.opts.resizable and PANEL.opts.respectInterfaceLock == false, "locked: no resizing, but Alt-drag")
local before = PANEL.root.x
d.hooks[ui.Hook.ONCLICK](d, 5, 5); MOUSE.x = MOUSE.x + 50; d.hooks[ui.Hook.ONHOLD](d, 0, 0)
assert(PANEL.root.x == before, "and nothing moves")
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = nil
ticks(25)
assert(dragLayer(), "unlocked again")
assert(PANEL.opts.resizable, "unlocked: resizable again")
-- the header's menu drops from the icon; a row's menu from its button, under the header
btn("MENU").action(); logic()
assert(MENU.opts.y == PANEL.root.y + 4 + 26 + 4 + 20 + 2, "row menu under the header: " .. MENU.opts.y)
PluginShutdown()
assert(not dragLayer(), "shutdown removes the drag layer")
assert(not next(CONTEXTS) or not CONTEXTS[PANEL.dock.container], "and the header's tooltip context")
-- header hidden: the drag layer covers the thin bar, inside the frame
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true, overlayHeader = false }
dofile("main.lua")
layerSub({ component = comp() })
d = dragLayer()
assert(d and d.x == 44 and d.y == 124 and d.width == 300 - 12 - 4 - 2 and d.height == 13, "drag layer on the bar, short of its X: " .. d.width)
MOUSE.x, MOUSE.y = 100, 130
d.hooks[ui.Hook.ONCLICK](d, 60, 5)
MOUSE.x, MOUSE.y = 120, -500
d.hooks[ui.Hook.ONHOLD](d, 0, 0)
assert(PANEL.root.x == 60 and PANEL.root.y == 0, "moved, held on screen: " .. PANEL.root.y)
local movedX; for _, k in ipairs(LAYER.kids) do if k.spriteID == 18444 and not k.dead then movedX = k end end
assert(movedX.x == 60 + 300 - 12 and movedX.y == 0, "the X follows the drag: " .. movedX.x)
d.hooks[ui.Hook.ONRELEASE](d); logic()
assert(d.y == 4 and d.height == 13 and db["persistent-timers-settings"].overlayY == 0, "back on the bar, spot saved")
-- a release that never arrives (let go outside the game window): once the holds
-- stop, the drag ends and the layer shrinks back over the bar
MOUSE.x, MOUSE.y = 100, 10
d.hooks[ui.Hook.ONCLICK](d, 60, 5)
MOUSE.x = 300; d.hooks[ui.Hook.ONHOLD](d, 0, 0)
assert(d.width == LAYER.width, "dragging: covers the screen")
ticks(20)
assert(d.width == LAYER.width, "still held a moment later")
ticks(10)
assert(d.width == 300 - 12 - 4 - 2 and d.height == 13 and d.x == PANEL.root.x + 4, "no holds: the drag ended, layer back on the bar")
assert(db["persistent-timers-settings"].overlayX == PANEL.root.x, "and where it got to is saved")
-- PrettyUI hiding the panel (1.4.0, on the world map): the drag layer and the bar's
-- X, which aren't PrettyUI's, hide with it, and come back with it
PANEL.root.hidden = true; logic()
assert(d.hidden and barClose().hidden, "hidden with the panel")
PANEL.root.hidden = false; logic()
assert(not d.hidden and not barClose().hidden, "shown again with it")
PluginShutdown()
print("OK: interface lock and dragging")

-- background opacity: a slider in the plugin window, applied live (no rebuild),
-- saved once it stops, and kept across a reload
db["persistent-timers"] = { { name = "o1", length = 3600, remaining = 600 } }
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
dofile("main.lua")
layerSub({ component = comp() })
assert(PANEL.opts.backgroundAlpha == 0.6, "60% by default: " .. tostring(PANEL.opts.backgroundAlpha))
local slider; for i, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("Background opacity") then slider = VIEW.added[i + 1] end end
local label; for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("Background opacity") then label = a end end
assert(slider and slider.value == 60 and slider.o.min == 0 and slider.o.max == 100, "slider at 60")
assert(label and label.content == "Background opacity: 60%", "label: " .. tostring(label and label.content))
local built = PANEL
slider:SetValue(25); logic()
assert(PANEL == built and PANEL.dock.background.alpha == 0.25, "applied live: " .. PANEL.dock.background.alpha)
assert(label.content == "Background opacity: 25%", "label follows")
assert(db["persistent-timers-settings"].overlayOpacity ~= 25, "not saved mid-drag")
slider:SetValue(0); ticks(26)
assert(db["persistent-timers-settings"].overlayOpacity == 0 and PANEL.dock.background.alpha == 0, "saved once still; 0 allowed")
PluginShutdown()
db["persistent-timers-settings"].overlayOpacity = 63
dofile("main.lua")
layerSub({ component = comp() })
local snapped; for i, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("Background opacity") then snapped = VIEW.added[i + 1].value end end
assert(PANEL.opts.backgroundAlpha == 0.65 and snapped == 65, "a saved 63 reads as the slider's 65")
PluginShutdown()
db["persistent-timers-settings"].overlayOpacity = 140
dofile("main.lua")
layerSub({ component = comp() })
assert(PANEL.opts.backgroundAlpha == 1, "out of range held to 100%: " .. PANEL.opts.backgroundAlpha)
PluginShutdown()
-- the border: shown by default; hidden (the interface locked), it shows again, with
-- the background at least 50%, while Alt is held or the interface is unlocked
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true, overlayOpacity = 20 }
---@diagnostic disable-next-line: missing-fields
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = { value = 1 }
dofile("main.lua")
layerSub({ component = comp() })
assert(not PANEL.dock.top.hidden and PANEL.dock.background.alpha == 0.2, "the border shows by default")
for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.border ~= nil then a:click("border") end end
logic()
assert(db["persistent-timers-settings"].overlayBorder == false and PANEL.dock.top.hidden and PANEL.dock.bottomRight.hidden
  and PANEL.dock.background.alpha == 0.2, "unticked: the frame hidden, the background as set")
ALT = true; logic()
assert(PANEL.dock.top.hidden and PANEL.dock.background.alpha == 0.2, "Alt alone (a game shortcut): still hidden")
PANEL.dockDragLayer.hooks[ui.Hook.ONMOUSEOVER](); logic()
assert(not PANEL.dock.top.hidden and PANEL.dock.top.alpha == 0.35 and PANEL.dock.background.alpha == 0.5,
  "Alt over the overlay: the frame faint, the background at 50%")
ALT = false; logic()
assert(PANEL.dock.left.hidden and PANEL.dock.background.alpha == 0.2, "let go: hidden again")
-- Alt again: the layer's hover isn't reported again, so the mouse's position (at
-- the scale that hover gave) decides
PANEL.root.xyGlobal = { x = PANEL.root.x, y = PANEL.root.y }
MOUSE.x, MOUSE.y = PANEL.root.x + 10, PANEL.root.y + 10
ALT = true; logic()
assert(not PANEL.dock.left.hidden, "Alt again with the mouse still over it: shown")
ALT = false; logic()
MOUSE.x = PANEL.root.x + PANEL.root.width + 50
ALT = true; logic()
assert(PANEL.dock.left.hidden, "Alt again with the mouse elsewhere: hidden")
ALT = false
PANEL.dragState = {}; logic()
assert(not PANEL.dock.top.hidden, "an Alt-drag going on: shown")
PANEL.dragState = nil; logic()
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = nil; ticks(26) -- unlocked: rebuilt
assert(not PANEL.dock.top.hidden and PANEL.dock.top.alpha == 0.35 and PANEL.dock.background.alpha == 0.5,
  "unlocked: the frame shows, faint")
for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.border ~= nil then a:click("border") end end
logic()
assert(not PANEL.dock.top.hidden and PANEL.dock.top.alpha == 1 and PANEL.dock.background.alpha == 0.2,
  "border on again: the full frame, the background as set")
PluginShutdown()
print("OK: overlay opacity")
