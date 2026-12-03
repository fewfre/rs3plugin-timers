-- spec/smoke/overlay_layouts.lua — The overlay's layouts (list and cards, compact), its scrollbar, and height.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- overlay layouts: list and cards, each normal or compact, picked in the plugin window
db["persistent-timers"] = {
  { name = "one", length = 3600, remaining = 600 },
  { name = "two", length = 3600, remaining = 1200, paused = true },
  { name = "three", length = 3600, remaining = 1800 },
  { name = "four", length = 3600, remaining = 2400 },
  { name = "five", length = 3600, remaining = 3000 },
}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true, overlayLayout = "multi" } -- not a layout: the default
db["persistent-timers-clock"] = nil
dofile("main.lua")
layerSub({ component = comp() })
local layoutRadio; for _, a in ipairs(VIEW.added) do if a.GetSelectedValue and #a.choices > 1 then layoutRadio = a end end
local compactBox; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.compact ~= nil then compactBox = a end end
assert(layoutRadio and layoutRadio:GetSelectedValue() == "list", "layout choice in the plugin window: an unknown layout falls back to List")
assert(layoutRadio.o.inline and #layoutRadio.choices == 2 and layoutRadio.choices[1].text == "List"
  and layoutRadio.choices[2].text == "Cards", "two radio buttons side by side")
assert(compactBox and compactBox:IsSelected("compact") == false and db["persistent-timers-settings"].overlayCompact ~= true, "not compact by default")
-- the max columns slider: 1 to 10 (the default), live for the list
local columnSlider; for _, a in ipairs(VIEW.added) do if a.o and a.o.min == 1 and a.o.max == 10 then columnSlider = a end end
local columnLabel; for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("^Max columns:") then columnLabel = a end end
assert(columnSlider and columnSlider:GetValue() == 10 and columnSlider.o.step == 1, "max columns slider, at 10")
assert(columnLabel.content == "Max columns: 10" and columnSlider.disabled == false, "labelled; enabled for the list")
-- the descriptions under the controls in a muted colour; labels and values in the default
local hints = 0
for _, a in ipairs(VIEW.added) do
  if type(a.content) == "string" and (a.content:find("^Unlock the game's interface")
      or a.content:find("^Timers keep counting") or a.content:find("^Drag a popup") or a.content:find("^Applies only to timers with")) then
    assert(a.o and a.o.colour == 0x8E8E8EFF and a.o.font == id.Font.MUSEO_SANS_11PT_REGULAR, "muted, smaller: " .. a.content)
    hints = hints + 1
  end
end
assert(hints == 4 and not columnLabel.o, "four descriptions muted; the column label isn't")
-- what it does: on the game's info icon just after its label's text; not on the
-- label (the icon has it) or the slider (its tooltip would only show between its parts)
assert(columnSlider.o.tooltip == nil, "no tooltip on the slider itself")
local infoIcon; for _, k in ipairs(VIEW.content.kids) do if k.spriteID == id.Sprite.RS3_ICON_INFO_21PX_2 then infoIcon = infoIcon or k end end -- the first: column width's
assert(infoIcon and infoIcon.width == 17, "info icon, a little smaller than 21 px")
local function tipOn(target) for _, t in ipairs(TIPS) do if t.target == target and objs[t] then return t end end end
assert(tipOn(infoIcon) and tipOn(infoIcon).text:find("^List only"), "its tooltip")
assert(tipOn(infoIcon).parent == VIEW.content and not tipOn(columnLabel), "on the icon only, not the label")
local iconX = infoIcon.x
assert(iconX and iconX > (columnLabel.x or 0), "after the label's text")
assert(PANEL.opts.maxWidth == nil, "no max width of our own (PrettyUI stops at the screen edge)")
-- the header's layout icon: a menu of the two layouts, the current one greyed out, and Compact
local layoutIcon = btn("LIST_LAYOUT")
assert(layoutIcon and layoutIcon.tooltip.text:find("%- List") and layoutIcon.tooltip.text:find("Compact: smaller"),
  "layout icon with the layouts and Compact in its tooltip")
layoutIcon.action(); logic()
assert(objs[MENU] and #MENU.added == 3 and MENU.added[1].label == "List" and MENU.added[1].disabled
  and not MENU.added[2].disabled and MENU.added[3].sel.compact == false, "layout menu: two choices, current greyed, Compact off")
assert(MENU.opts.x == 40 + 4 + layoutIcon.root.x + 20 - 150 and MENU.opts.y == 120 + 4 + 2 + 20 + 2, "under the icon")
layoutIcon.action(); logic()
assert(not objs[MENU], "the icon closes it again")
btn("LIST_LAYOUT").action(); logic()
MENU:find("Cards").fn(); logic()
assert(db["persistent-timers-settings"].overlayLayout == "cards" and btn("GRID_LAYOUT") and not btn("LIST_LAYOUT"),
  "chosen from the header; the icon shows the grid")
assert(layoutRadio:GetSelectedValue() == "cards", "the plugin window's choice follows: " .. tostring(layoutRadio:GetSelectedValue()))
assert(columnSlider.disabled == true, "the columns slider greys out for other layouts")
btn("GRID_LAYOUT").action(); logic()
MENU:find("List").fn(); logic()
assert(db["persistent-timers-settings"].overlayLayout == "list" and columnSlider.disabled == false, "and back")
-- the cells, with y measured in the frame (the scroll area starts under the header)
-- two columns: at 300 wide there's room for one (two of 140 are under 160);
-- widened to 500, two 240-wide columns, filled along each line
local c = cells()
assert(#c == 5 and c[1].x == 4 and c[5].x == 4 and c[1].width == 284, "one full-width column")
columnSlider:SetValue(2); logic()
assert(columnLabel.content == "Max columns: 2", "label follows: " .. columnLabel.content)
assert(infoIcon.x < iconX, "the icon follows the shorter text")
c = cells()
assert(#c == 5 and c[1].x == 4 and c[5].x == 4 and c[5].y == 26 + 4 * 32, "one column while narrow")
assert(db["persistent-timers-settings"].overlayColumns ~= 2, "not saved mid-slide")
ticks(25)
assert(db["persistent-timers-settings"].overlayColumns == 2, "saved once the slider is still")
local beforeMulti = PANEL
-- dragged wider: the height follows the fewer lines at once, mid-drag, and no
-- rebuild is needed once it settles
PANEL.dockResize.dragState = {}
PANEL:SetSize(500, PANEL.opts.height); logic()
local fitted = 26 + (3 * 28 + 2 * 4) + 4 + 8
assert(PANEL == beforeMulti and PANEL.height == fitted and PANEL.minHeight == fitted and PANEL.maxHeight == fitted
  and PANEL.dockResize.minHeight == fitted, "height follows the width mid-drag: " .. tostring(PANEL.height))
assert(PANEL.dock.scroll.contentHeight == fitted - 26 - 8, "content height follows: " .. tostring(PANEL.dock.scroll.contentHeight))
PANEL.dockResize.dragState = nil; ticks(27)
assert(PANEL == beforeMulti, "no rebuild once it settles")
c = cells()
assert(c[1].width == 240 and c[1].x == 4 and c[2].x == 4 + 244 and c[2].y == 26, "first line: timers 1 and 2")
assert(c[3].x == 4 and c[3].y == 26 + 32 and c[4].x == 4 + 244 and c[5].x == 4 and c[5].y == 26 + 2 * 32,
  "then 3-4, then 5: " .. c[4].x)
assert(PANEL.height == fitted, "height fits three lines: " .. PANEL.height)
assert(rowsShown() == 5 and btn("PAUSE"), "column rows keep their buttons")
-- dragged narrower again: one column, five lines, and the height grows with it
PANEL.dockResize.dragState = {}
PANEL:SetSize(300, PANEL.height); logic()
assert(PANEL == beforeMulti and PANEL.height == 26 + (5 * 28 + 4 * 4) + 4 + 8, "taller mid-drag: " .. PANEL.height)
PANEL.root.y = 50 -- as if PrettyUI had pushed it up to keep it on screen
PANEL:SetSize(500, PANEL.height); logic()
assert(PANEL.root.y == 120, "shorter again: back down where it was put: " .. PANEL.root.y)
PANEL.dockResize.dragState = nil; ticks(27)
assert(PANEL == beforeMulti and PANEL.height == fitted, "and back")
columnSlider:SetValue(1); logic()
c = cells()
assert(c[5].x == 4 and c[1].width == 484 and columnLabel.content == "Max columns: 1", "one column again")
ticks(25)
assert(db["persistent-timers-settings"].overlayColumns == 1, "one column saved")
PANEL:SetSize(300, PANEL.opts.height); ticks(27) -- back to 300 for the rest

-- cards: each as wide as its name and buttons need, 110 at least (these short
-- names): two per line in 284 (300 less frame and padding)
layoutRadio:SetSelectedValue("cards"); logic()
assert(db["persistent-timers-settings"].overlayLayout == "cards", "layout saved")
c = cells()
assert(#c == 5, "five cards: " .. #c)
assert(c[1].x == 4 and c[1].y == 26 and c[2].x == 4 + 114 and c[2].y == 26 and c[3].x == 4 and c[3].y == 26 + 48,
  "two cards per line: " .. c[2].x .. "," .. c[3].y)
assert(c[1].width == 110 and c[1].height == 44, "card size")
assert(PANEL.opts.height == 26 + (3 * 44 + 2 * 4) + 4 + 8, "height fits three lines: " .. PANEL.opts.height)
assert(rowsShown() == 5 and btn("PAUSE") and btn("PLAY"), "cards keep their pause and menu buttons")
-- buttons stacked on the right: pause / restart by the name, the menu by the countdown
local cardPause, cardMenu = btn("PAUSE"), btn("MENU")
local top = PANEL.dock.scroll.root.y -- buttons are in the scrolling content too
assert(cardPause.root.y + top == c[1].y + 2 and cardMenu.root.y + top == c[1].y + 22 and cardPause.root.x == cardMenu.root.x
  and cardMenu.root.x == c[1].x + 110 - 20 - 4, "card buttons stacked on the right: " .. cardMenu.root.x .. "," .. cardMenu.root.y)
local cardTime, cardName
for _, t in ipairs(c[1].kids) do
  if tostring(t.content):find("%d:%d") then cardTime = t elseif t.content == "one" then cardName = t end
end
assert(cardTime and cardTime.width == 110 - 12 - 20 - 4 and cardName.width == 110 - 12 - 20 - 4,
  "name and countdown both stop at the buttons: " .. tostring(cardTime and cardTime.width))
-- compact cards: pills each as wide as its name (7 px a letter in the mock, plus
-- 4 each side; 40 at least), no buttons; all five on one line at 300
compactBox:click("compact"); logic()
assert(db["persistent-timers-settings"].overlayCompact == true and db["persistent-timers-settings"].overlayLayout == "cards", "compact saved")
c = cells()
assert(#c == 5 and rowsShown() == 0 and not btn("PAUSE"), "pills, no buttons")
assert(c[1].width == 40 and c[3].width == 5 * 7 + 8 and c[4].x == 4 + 40 + 4 + 40 + 4 + 43 + 4 and c[5].x == c[4].x + 44
  and c[5].y == 26, "pills fit their own names: " .. c[3].width .. " " .. c[4].x)
assert(PANEL.opts.height == 26 + 22 + 4 + 8, "height fits one line: " .. PANEL.opts.height)
do
local pillName; for _, t in ipairs(c[3].kids) do if t.content == "three" then pillName = t end end
assert(pillName and pillName.width == 43 - 8, "the longest name shown in full")
end
ticks(25)
local tipOne; for _, t in ipairs(TIPS) do if objs[t] and type(t.text) == "string" and t.text:find("^one: ") then tipOne = t end end
assert(tipOne and tipOne.text:find("left"), "pill tooltip: name and time left: " .. tostring(tipOne and tipOne.text))
local tipTwo; for _, t in ipairs(TIPS) do if objs[t] and type(t.text) == "string" and t.text:find("^two: ") then tipTwo = t end end
assert(tipTwo and tipTwo.text:find("paused"), "paused pill says so")
-- a pill's tooltip shows only once the pointer stays a moment: sweeping across doesn't flash it
tipOne:over(); ticks(3); tipOne:leave(); tipTwo:over(); ticks(3)
assert(not tipOne.shown and not tipTwo.shown, "no tooltip while sweeping across pills")
ticks(10)
assert(not tipOne.shown and tipTwo.shown, "the tooltip shows once the pointer has stayed")
tipTwo:leave()
assert(not tipTwo.shown, "and goes when it leaves")
tipOne:over(); tipOne:leave(); ticks(15)
assert(not tipOne.shown, "left before the delay: never shown")
-- a running one says when it ends (the time is known: the mock game clock), a paused one doesn't
assert(tipOne.text:find(", ends [%w ,]-%d%d:%d%d UTC$") and not tipTwo.text:find("ends"),
  "running pill: its end time: " .. tipOne.text)
-- clicking a pill opens its menu, with Pause (or Resume) first
c[1].hooks[ui.Hook.ONCLICK](); logic()
assert(MENU and objs[MENU] and MENU.added[1].label == "Pause", "pill menu has Pause first")
assert(MENU.opts.x == 40 + 4 + (4 + 40) - 110 and MENU.opts.y == 120 + 4 + 26 + 22 + 2, "menu under the pill")
assert(MENU:find(511) and MENU:find(512) and not MENU:find(501), "several per line: left / right arrows")
MENU:find("Pause").fn(); logic()
assert(LIVE["persistent-timers"][1].paused == true, "paused from the pill menu")
c = cells(); c[2].hooks[ui.Hook.ONCLICK](); logic()
assert(MENU.added[1].label == "Resume", "a paused pill offers Resume")
c[2].hooks[ui.Hook.ONCLICK](); logic()
assert(not objs[MENU], "clicking the same pill closes it")
-- narrowed to 220: four pills per line, the fifth wraps, and the height follows
-- mid-drag, with no rebuild
local before = PANEL
PANEL:SetSize(220, PANEL.opts.height); logic()
assert(PANEL == before and PANEL.height == 26 + (2 * 22 + 4) + 4 + 8, "two lines, taller: " .. tostring(PANEL.height))
ticks(26)
assert(PANEL == before, "no rebuild once settled")
c = cells()
assert(c[4].x == 4 + 135 and c[4].y == 26 and c[5].x == 4 and c[5].y == 26 + 26, "the fifth wraps: " .. c[4].x)
-- compact list: 22-high rows in one column, the countdown at the right, no buttons
layoutRadio:SetSelectedValue("list"); logic()
c = cells()
assert(#c == 5 and rowsShown() == 0 and not btn("PAUSE") and c[1].height == 22 and c[1].width == 220 - 16
  and c[2].y == 26 + 26 and c[5].x == 4, "compact rows, one column: " .. c[2].y)
assert(PANEL.opts.height == 26 + (5 * 22 + 4 * 4) + 4 + 8, "height fits five short rows: " .. PANEL.opts.height)
local rowTime, rowName
for _, t in ipairs(c[3].kids) do
  if tostring(t.content):find("%d:%d") then rowTime = t elseif t.content == "three" then rowName = t end
end
assert(rowTime and rowName and rowTime.y == 1 and rowTime.o.alignHorizontal == ui.AlignMode.BOTTOMRIGHT
  and rowTime.x + rowTime.width == c[3].width - 6 and rowName.width == rowTime.x - 6,
  "name, then the countdown right-aligned 6 px in, the name up to it")
c[3].hooks[ui.Hook.ONCLICK](); logic()
assert(MENU and objs[MENU] and MENU.added[1].label == "Pause", "clicking a compact row opens its menu, with Pause")
c[3].hooks[ui.Hook.ONCLICK](); logic()
-- Compact off from the header's menu: full rows with buttons again
btn("LIST_LAYOUT").action(); logic()
assert(MENU.added[3].sel.compact == true, "the menu's Compact is ticked")
MENU.added[3]:click("compact"); logic()
assert(db["persistent-timers-settings"].overlayCompact == false and compactBox:IsSelected("compact") == false and rowsShown() == 5,
  "unticked from the overlay: saved, the plugin window follows, buttons back")
PluginShutdown()
-- a long name: pills stop at 140 px, the name cut to fit
db["persistent-timers"] = { { name = "a very long timer name indeed", length = 3600, remaining = 600 },
  { name = "x", length = 3600, remaining = 600 } }
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true, overlayLayout = "cards", overlayCompact = true }
dofile("main.lua")
layerSub({ component = comp() })
c = cells()
do
local cut; for _, t in ipairs(c[1].kids) do if type(t.content) == "string" and t.content:find("%.%.%.$") then cut = t end end
assert(c[1].width == 140 and c[2].width == 40 and cut, "140 px at most, the long name cut; the short one its own: " .. c[1].width)
end
PluginShutdown()
-- ...and full cards: the name plus the buttons (36), up to 220; the short one at its 110 least
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true, overlayLayout = "cards" }
dofile("main.lua")
layerSub({ component = comp() })
c = cells()
assert(c[1].width == 220 and c[2].width == 110 and c[2].y > c[1].y, "cards: 220 at most, 110 at least: " .. c[1].width)
-- narrowed to 180 (164 inside): the 220 card shrinks to fit, its name cut shorter
PANEL:SetSize(180, PANEL.opts.height); logic()
c = cells()
assert(c[1].width == 164 and c[2].width == 110 and c[1].x == 4, "a card no wider than the overlay: " .. c[1].width)
PluginShutdown()
print("OK: overlay layouts")

-- list, wide: only as many columns as the timers need, stretched to fill
local function multiCells(n, width, columns, compact)
  local list = {}
  for i = 1, n do list[i] = { name = "m" .. i, length = 3600, remaining = 600 } end
  db["persistent-timers"] = list
  db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = width, overlayVisible = true, overlayLayout = "list",
    overlayColumns = columns or 4, overlayCompact = compact }
  dofile("main.lua")
  layerSub({ component = comp() })
  local out = cells()
  PluginShutdown()
  return out
end
local wide = multiCells(3, 1024) -- 4 columns
assert(wide[1].width == (1008 - 2 * 4) // 3 and wide[3].x == 4 + 2 * (wide[1].width + 4), "3 timers: 3 wide columns: " .. wide[1].width)
do
wide = multiCells(5, 1024) -- all 4 columns, filled along each line: 1-4, then 5
local W = (1008 - 3 * 4) // 4
assert(wide[1].width == W and wide[2].x == 4 + W + 4 and wide[2].y == 26 and wide[4].x == 4 + 3 * (W + 4)
  and wide[4].y == 26 and wide[5].x == 4 and wide[5].y == 26 + 32,
  "5 timers: 4 columns, the fifth starts the next line: " .. wide[1].width .. " " .. wide[5].x)
wide = multiCells(4, 1024, 3) -- 3 columns asked for: 1-3, then 4
W = (1008 - 2 * 4) // 3
assert(wide[1].width == W and wide[3].x == 4 + 2 * (W + 4) and wide[3].y == 26
  and wide[4].x == 4 and wide[4].y == 26 + 32, "4 timers in 3 columns: 1-3, then 4: " .. wide[4].x)
wide = multiCells(7, 1024, 3) -- 1-3, 4-6, 7
assert(wide[3].x == 4 + 2 * (W + 4) and wide[3].y == 26 and wide[4].x == 4 and wide[4].y == 26 + 32
  and wide[6].x == 4 + 2 * (W + 4) and wide[6].y == 26 + 32 and wide[7].x == 4 and wide[7].y == 26 + 2 * 32,
  "7 timers in 3 columns: 3, 3, 1")
-- once the columns are full, adding a timer never moves the ones already there
do local six, seven = multiCells(6, 1024, 3), multiCells(7, 1024, 3)
for i = 1, 6 do assert(six[i].x == seven[i].x and six[i].y == seven[i].y, "timer " .. i .. " stays put") end end
end
-- no max width of our own beyond the screen: 1400 is kept, 2000 cut to the 1600 layer
wide = multiCells(8, 1400)
assert(wide[1].width == (1384 - 3 * 4) // 4 and wide[8].y == 26 + 32, "1400 wide: four columns, no more: " .. wide[1].width)
multiCells(1, 2000)
assert(PANEL.opts.width == 1600, "wider than the screen: cut to it: " .. PANEL.opts.width)
assert(db["persistent-timers-settings"].overlayWidth == 2000, "but the saved width is kept: " .. tostring(db["persistent-timers-settings"].overlayWidth))
-- the columns chosen, sharing the width
wide = multiCells(3, 1024, 1)
assert(wide[1].width == 1008 and wide[3].x == 4, "one column: " .. wide[1].width)
wide = multiCells(3, 1024, 2)
assert(wide[1].width == (1008 - 4) // 2 and wide[2].x == 4 + wide[1].width + 4 and wide[3].x == 4 and wide[3].y == 26 + 32, "two columns: " .. wide[1].width)
-- ...but none under 200: fewer while the overlay is too narrow
wide = multiCells(3, 330, 4)
assert(wide[1].width == 314 and wide[3].x == 4, "two of 155 would be too narrow: one column: " .. wide[1].width)
wide = multiCells(3, 340, 4)
assert(wide[1].width == 160 and wide[2].x == 4 + 164 and wide[3].x == 4, "two of 160 fit: " .. wide[1].width)
-- compact rows go down to 110: three columns at 400
wide = multiCells(3, 400, 4, true)
assert(wide[1].width == (384 - 8) // 3 and wide[3].x == 4 + 2 * (wide[1].width + 4), "compact: three of 125: " .. wide[1].width)

-- Auto-fit width (plugin window): every timer on one line, or as evenly as possible
-- over the fewest lines that fit the 1600-wide screen
local function autoFit(n, layout, columns, name)
  local list = {}
  for i = 1, n do list[i] = { name = name or ("m" .. i), length = 3600, remaining = 600 } end
  db["persistent-timers"] = list
  db["persistent-timers-settings"] = { overlayX = 1000, overlayY = 120, overlayWidth = 300, overlayVisible = true,
    overlayLayout = (layout:gsub("Compact$", "")), overlayCompact = layout:find("Compact$") ~= nil, overlayColumns = columns or 1 }
  dofile("main.lua")
  layerSub({ component = comp() })
  VIEW:find("Auto-fit width").fn(); logic()
  local saved, out = db["persistent-timers-settings"], cells()
  assert(PANEL.opts.width == saved.overlayWidth, "rebuilt at the fitted width")
  PluginShutdown()
  return saved.overlayWidth, saved.overlayX, out
end
local fw, fx, fc = autoFit(5, "cards")
assert(fw == 5 * 114 - 4 + 16 and fc[5].y == fc[1].y, "cards: five on one line: " .. fw)
assert(fx == 1000, "fits where it is: not moved: " .. fx)
fw, fx, fc = autoFit(5, "cardsCompact")
assert(fw == 5 * 44 - 4 + 16 and fc[5].y == fc[1].y and fx == 1000, "compact: pills at their 40 px least, one line: " .. fw)
-- 40 pills don't fit the 1600 screen on one line: the narrowest width for two, 20 each
fw, _, fc = autoFit(40, "cardsCompact")
assert(fw == 20 * 44 - 4 + 16 and fc[20].y == fc[1].y and fc[21].y > fc[1].y and fc[21].x == 4, "compact: two even lines: " .. fw)
-- a list of four columns: short names (168 with the countdown and buttons), and
-- five timers: 1-4 along the first line, then 5
fw, _, fc = autoFit(5, "list", 4)
assert(fw == 4 * 172 - 4 + 16 and fc[1].width == 168 and fc[2].y == fc[1].y and fc[4].x == 4 + 3 * 172
  and fc[5].x == 4 and fc[5].y > fc[1].y, "list: four columns of 168: " .. fw)
fw, fx, fc = autoFit(15, "cards")
assert(fw == 8 * 114 - 4 + 16 and fc[8].y == fc[1].y and fc[9].y > fc[1].y, "15 cards: 8 and 7: " .. fw)
assert(fx == 1600 - fw, "moved left to stay on screen: " .. fx)
local longName = "A rather long timer name"
fw, _, fc = autoFit(2, "list", nil, longName)
local shown; for _, k in ipairs(fc[1].kids) do if k.content == longName then shown = k end end
assert(fw > 300 and fc[1].width == fw - 16 and shown, "one column: the longest name in full: " .. fw)
-- compact list, one column: the name (168 px in the mock), gaps, and the widest
-- countdown ("1h 00:00", 64) at the right: no room for buttons
fw, _, fc = autoFit(2, "listCompact", nil, longName)
do
local full; for _, k in ipairs(fc[1].kids) do if k.content == longName then full = k end end
assert(fw == 6 + 168 + 6 + 64 + 6 + 16 and full, "compact list: the name in full beside the countdown: " .. fw)
end
-- lines that scroll: the scrollbar counts when choosing the lines. On a 1270-wide
-- screen eleven 110-wide cards fit one line (1266), but not with the scrollbar (1284): two
-- lines, 6 and 5
local layerW, layerH = LAYER.width, LAYER.height
LAYER.width, LAYER.height = 1270, 60
fw, _, fc = autoFit(11, "cards")
LAYER.width, LAYER.height = layerW, layerH
assert(fw == 6 * 114 - 4 + 16 + 18 and fc[6].y == fc[1].y and fc[7].y > fc[1].y, "scrollbar included: 6 and 5: " .. fw)
-- greyed out while the overlay is hidden (it measures the overlay as built)
db["persistent-timers"] = { { name = "h", length = 3600, remaining = 600 } }
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = false, overlayLayout = "cards" }
dofile("main.lua")
layerSub({ component = comp() })
local fitBtn = VIEW:find("Auto-fit width")
local fitIcon; for i, a in ipairs(VIEW.added) do if a == fitBtn then fitIcon = VIEW.added[i + 1] end end
assert(fitBtn.disabled and fitBtn.o.tooltip == nil, "hidden: Auto-fit greyed out; its tooltip is on the info icon")
assert(fitIcon and fitIcon.sprite and fitIcon.o.inline and fitIcon.o.offsetY == (24 - 17) // 2
  and fitIcon.o.tooltip:find("overlay is hidden"),
  "the info icon just right of the button, and while greyed out it says why")
fitBtn.fn(); logic()
assert(db["persistent-timers-settings"].overlayWidth == 300, "hidden: nothing fitted")
local showBox; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.overlay ~= nil then showBox = a end end
showBox:click("overlay"); for _ = 1, 30 do logic() end -- shown, then the plugin window's refresh
assert(not fitBtn.disabled and fitIcon.o.tooltip:find("^Sizes the overlay's width"), "shown: Auto-fit enabled again, the icon says what it does")
PluginShutdown()

-- too many timers for the game window: the overlay is as tall as the window and
-- scrolls, and nothing goes under the scrollbar (18)
local many = {}
for i = 1, 9 do many[i] = { name = "t" .. i, length = 3600, remaining = 600 * i } end
db["persistent-timers"] = many
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 245, overlayVisible = true, overlayLayout = "list" }
LAYER.height = 250
dofile("main.lua")
layerSub({ component = comp() })
assert(PANEL.opts.scrollable and PANEL.opts.height == 250, "9 rows in the column list: it scrolls: " .. PANEL.opts.height)
c = cells()
assert(c[1].width == 245 - 8 - 8 - 18, "rows clear of the scrollbar: " .. c[1].width)
-- scrolled down, the layout menu still drops from the icon where it now is
PANEL.dock.scroll.scrollY = 30
btn("LIST_LAYOUT").action(); logic()
assert(MENU.opts.y == 120 + 4 + 2 + 20 + 2, "the header doesn't scroll, nor its menu: " .. MENU.opts.y)
MENU:find("Cards").fn(); logic()
-- cards at 245: two 110-wide cards would fit (229), but the scrollbar leaves room for one (211)
assert(PANEL.opts.scrollable, "cards: scroll too")
c = cells()
assert(c[2].x == 4 and c[2].y == 26 + 48, "one card per line beside the scrollbar: " .. c[2].x)
local settled = PANEL
PANEL:SetSize(245, PANEL.opts.height); ticks(27)
assert(PANEL == settled, "a resize to the same width doesn't rebuild")
c = cells()
assert(c[2].x == 4, "and still one per line")
PluginShutdown()
LAYER.height = 900
print("OK: overlay scrollbar")

-- the height fits every timer, up to the game window's height, and follows it
db["persistent-timers"] = many
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true, overlayLayout = "list" }
nextMinute() -- past the last save's minute, so the time is known at once (no notice line)
dofile("main.lua")
layerSub({ component = comp() })
local allH = 26 + (9 * 28 + 8 * 4) + 4 + 8
assert(not PANEL.opts.scrollable and PANEL.opts.height == allH, "9 rows all show: " .. PANEL.opts.height)
assert(PANEL.opts.minHeight == allH and PANEL.opts.maxHeight == allH, "not resizable in height")
LAYER.height = 250; ticks(26)
assert(PANEL.opts.scrollable and PANEL.opts.height == 250, "a shorter game window: as tall as it, scrolling")
LAYER.height = 900; ticks(26)
assert(not PANEL.opts.scrollable and PANEL.opts.height == allH, "and back")
-- a window height change that doesn't touch it (taller, nothing cut) rebuilds nothing
local uncut = PANEL
LAYER.height = 1000; ticks(26)
assert(PANEL == uncut, "taller window, all timers already shown: no rebuild")
LAYER.height = 900; ticks(26)
assert(PANEL == uncut, "nor back to 900, still taller than the overlay")
-- fitted, a width resize doesn't save y: it may be where PrettyUI pushed a tall
-- overlay to keep it on screen, not where it was put
PANEL.root.y = 50
PANEL:SetSize(320, PANEL.opts.height); ticks(27)
assert(db["persistent-timers-settings"].overlayWidth == 320 and db["persistent-timers-settings"].overlayY == 120,
  "width saved, y kept: " .. tostring(db["persistent-timers-settings"].overlayY))
PANEL:SetSize(300, PANEL.opts.height); ticks(27)
-- a wheel turn over a cell's button, or over the cell (the catcher), scrolls the list
WHEELED = 0
assert(btn("MENU").root.hooks[ui.Hook.ONSCROLLWHEEL](btn("MENU").root, 1) == false, "taken by the scroll area")
local catcherNow; for _, k in ipairs(PANEL.content.kids) do if k.hooks and k.hooks[ui.Hook.ONCLICK] and k.hooks[ui.Hook.ONSCROLLWHEEL] and not k.kids[1] then catcherNow = k end end
catcherNow.hooks[ui.Hook.ONSCROLLWHEEL](catcherNow, -1)
assert(WHEELED == 0 and btn("PAUSE").root.hooks[ui.Hook.ONSCROLLWHEEL], "forwarded both ways: " .. WHEELED)
-- the plugin window's "by hand" box: the top and bottom edges set the height
local function heightToggle()
  for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.height ~= nil then return a end end
end
local heightBox = heightToggle()
assert(heightBox and heightBox:IsSelected("height") == false, "fitted by default")
heightBox:click("height"); logic()
logic()
assert(db["persistent-timers-settings"].overlayManualHeight == true, "saved")
assert(db["persistent-timers-settings"].overlayHeight == allH, "the height it had is fixed at once: "
  .. tostring(db["persistent-timers-settings"].overlayHeight))
assert(PANEL.opts.height == allH and PANEL.opts.scrollable, "starts at the fitted height")
assert(PANEL.opts.minHeight == 26 + 28 + 4 + 8 and PANEL.opts.maxHeight == 900, "one line to the window: " .. PANEL.opts.minHeight)
assert(PANEL.dockResize.handles.n.clickthrough ~= true and PANEL.dockResize.handles.s.clickthrough ~= true,
  "top and bottom edges can be grabbed")
-- dragged shorter: PrettyUI adds the scrollbar; the cells make room straight away
PANEL.dock.scroll.scrollbarVisible = true
PANEL:SetSize(300, 150); logic()
assert(cells()[1].width == 300 - 8 - 8 - 18, "clear of the scrollbar mid-drag: " .. cells()[1].width)
local before = PANEL
ticks(26)
assert(db["persistent-timers-settings"].overlayHeight == 150, "height saved once still")
assert(PANEL ~= before and PANEL.opts.height == 150 and PANEL.opts.scrollable, "rebuilt with the scrollbar")
-- pushed up by PrettyUI (kept on screen), then widened by its right edge: that
-- borrowed y isn't saved
PANEL.root.y = 60; logic()
PANEL.dockResize.dragState = {}
PANEL:SetSize(320, 150); logic()
PANEL.dockResize.dragState = nil; ticks(27)
assert(db["persistent-timers-settings"].overlayWidth == 320 and db["persistent-timers-settings"].overlayY == 120,
  "side drag: y kept: " .. tostring(db["persistent-timers-settings"].overlayY))
-- dragged by its top edge (the bottom stays put): the new y is saved with the height
PANEL.dockResize.dragState = {}
PANEL.root.y = 40
PANEL:SetSize(320, 170); logic()
PANEL.dockResize.dragState = nil; ticks(27)
assert(db["persistent-timers-settings"].overlayY == 40 and db["persistent-timers-settings"].overlayHeight == 170,
  "top edge: y and height saved: " .. tostring(db["persistent-timers-settings"].overlayY))
PANEL:SetSize(300, 150); ticks(27)
-- kept across sessions, and the box shows it
PluginShutdown()
nextMinute() -- past the save's minute: no "checking" notice line in the height
dofile("main.lua")
layerSub({ component = comp() })
assert(PANEL.opts.height == 150, "height kept: " .. PANEL.opts.height)
VIEW:find("Reset position and size").fn(); logic()
logic()
assert(db["persistent-timers-settings"].overlayHeight == allH and PANEL.opts.height == allH, "reset: fitted again, and fixed there")
heightToggle():click("height"); logic()
assert(PANEL.opts.minHeight == PANEL.opts.maxHeight and PANEL.dockResize.handles.n.clickthrough, "off: fitted, width only")
PluginShutdown()
print("OK: overlay height")

-- the countdown re-sizes when its format changes, and the name gets the room back
db["persistent-timers"] = {
  { name = "A rather long timer name here", length = 7200, remaining = 3600.4 },
  { name = "week", length = 7 * 86400, remaining = 3 * 86400 + 3600 },
}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true, overlayLayout = "list" }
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
print("OK: the countdown's width follows its format")

-- the countdowns change together, once a second: two timers started half a second
-- apart (their seconds roll over half a second apart) change on the same ticks
db["persistent-timers"] = {}
db["persistent-timers-clock"] = {}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
do
  local function addTimer(name)
    VIEW:find("Add timer").fn(); logic()
    local f = fieldsOf(WINDOW); f[1].text = name; f[3].text = "10"; logic()
    WINDOW:find("Add timer").fn(); logic()
  end
  local function timeOf(name)
    for _, k in ipairs(PANEL.content.kids) do
      local named, time = false, nil
      for _, c in ipairs(k.kids or {}) do
        if c.content == name then named = true elseif type(c.content) == "string" and c.content:find("%d:%d") then time = c.content end
      end
      if named then return time end
    end
  end
  addTimer("Early"); ticks(25); addTimer("Late"); ticks(10)
  local last, changed = {}, { Early = {}, Late = {} }
  for tick = 1, 300 do
    logic()
    for name, list in pairs(changed) do
      local shown = timeOf(name)
      if last[name] and shown ~= last[name] then list[#list + 1] = tick end
      last[name] = shown
    end
  end
  -- (the first beat after adding one may leave the other's rounded second as it was)
  local all = table.concat(changed.Early, ",") .. " / " .. table.concat(changed.Late, ",")
  assert(#changed.Early >= 5 and #changed.Late >= 5, "both counting: " .. all)
  local beat = changed.Late[#changed.Late]
  for _, list in pairs(changed) do
    for _, tick in ipairs(list) do
      assert((beat - tick) % 50 == 0, "only on the shared beat, a second apart: " .. all)
    end
  end
  assert(changed.Early[#changed.Early] == beat, "the last change on the same tick: " .. all)
  -- the bars move between refreshes, a pixel at a time, and are written only when
  -- they move: a 30 s timer's often, a 10 minute one's hardly at all
  VIEW:find("Add timer").fn(); logic()
  local f = fieldsOf(WINDOW); f[1].text = "Short"; f[4].text = "30"; logic()
  WINDOW:find("Add timer").fn(); ticks(5)
  local function fillOf(name)
    for _, k in ipairs(PANEL.content.kids) do
      for _, c in ipairs(k.kids or {}) do if c.content == name then return k.kids[2] end end
    end
  end
  local writes = {}
  for _, name in ipairs({ "Short", "Early" }) do
    local fill, list = fillOf(name), {}
    writes[name] = list
    local set = fill.SetSize
    fill.SetSize = function(self, w, h) list[#list + 1] = w; set(self, w, h) end
  end
  ticks(50)
  local short = writes.Short
  assert(#short >= 5 and #writes.Early <= 1, "written as they move: " .. #short .. ", " .. #writes.Early)
  for i = 2, #short do
    assert(short[i] == short[i - 1] + 1, "a pixel at a time: " .. table.concat(short, ","))
  end
end
PluginShutdown()
print("OK: the countdowns change together")
