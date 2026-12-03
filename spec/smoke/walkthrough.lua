-- spec/smoke/walkthrough.lua — The first load, end to end: the overlay, add and edit windows, alarms, the menu, the plugin window, the clock warning.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- start with one stored timer (blank name, 90 min, half done) and a saved overlay spot
db["persistent-timers"] = { { name = "", length = 5400, remaining = 2700, sound = "LEVEL_UP_SPARKLE" } }
db["persistent-timers-settings"] = { overlayX = 500, overlayY = 200, overlayVisible = true }
dofile("main.lua")
assert(PANEL and PANEL.opts.x == 500 and PANEL.opts.y == 200, "overlay restored at saved position")
assert(rowsShown() == 1, "one row")
-- bottom inset matches the sides: header 28 + one row 28 + PAD 6, plus the 4 px frame top and bottom
assert(PANEL.opts.height == 26 + 28 + 4 + 8, "panel height: " .. PANEL.opts.height)
-- only horizontal resizing shows: top/bottom handles hidden (a click-through handle
-- still showed its cursor in the client), the corner arms on the sides get the
-- horizontal cursor, the side edges keep theirs
local rz = PANEL.dockResize
local function checkHandles(when)
  for k, h in pairs(rz.handles) do
    if k == "e" or k == "w" then assert(not h.clickthrough and h.cursorConfig.mouseOverCursor == "horizontal", k .. " untouched " .. when)
    elseif k:sub(-2) == "_v" then assert(not h.clickthrough and h.cursorConfig.mouseOverCursor == 555, k .. " horizontal cursor " .. when)
    else assert(h.clickthrough and h.hidden, k .. " hidden, no clicks " .. when) end
  end
end
checkHandles("after build")
-- only when PrettyUI enables or disables a handle: no cursor writes every tick
local writesBefore = CURSOR_WRITES
rz:_Refresh(false); rz:_Refresh(false)
assert(CURSOR_WRITES == writesBefore, "no writes while nothing changed")
checkHandles("after PrettyUI's refreshes")
-- after PrettyUI disables and re-enables the handles (it resets them), re-applied
rz.off = true; rz:_Refresh(false); rz.off = false; rz:_Refresh(false)
checkHandles("after re-enable")
-- overlay tooltips sit above what they label, so a row's name and time stay visible
local more = btn("MENU")
assert(type(more.tooltip) == "table" and more.tooltip.spec.placement == "above" and more.tooltip.text == "More actions", "row tooltip above")
-- a button's tooltip, too, waits a moment (as a compact cell's)
more.tooltip:over(); ticks(3)
assert(not more.tooltip.shown, "not at once")
ticks(10)
assert(more.tooltip.shown, "once the pointer has stayed")
more.tooltip:leave()
assert(not more.tooltip.shown, "gone as it leaves")
-- a row has pause and the menu button, and (284 wide: room for it) its own restart;
-- edit / delete live in the menu
assert(btn("PAUSE") and btn("REFRESH") and btn("REFRESH").tooltip.text == "Restart"
  and btn("PAUSE").root.x + 22 == btn("REFRESH").root.x and btn("REFRESH").root.x + 22 == btn("MENU").root.x,
  "wide row: pause, restart, menu, side by side")
for _, sprite in ipairs({ "PENCIL", "CROSS" }) do assert(not btn(sprite), sprite .. " not on the row") end
-- each row has a thin outline (a non-filled rectangle)
local outlines = 0
for _, k in ipairs(PANEL.content.kids) do for _, r in ipairs(k.kids) do if r.fill == false and r.outlineThickness == 1 then outlines = outlines + 1 end end end
assert(outlines == 1, "one outlined row: " .. outlines)
-- a click anywhere else on the overlay closes the action menu
local catcher = PANEL.content.kids[1]
assert(catcher.hooks and catcher.hooks[ui.Hook.ONCLICK] and catcher.clickthrough == false, "click catcher sits behind everything")
-- the header sits in the frame container, above the scroll area (moved down under it)
local titleText; for _, k in ipairs(PANEL.dock.container.kids) do if k.content == "TIMERS" then titleText = k end end
assert(PANEL.dock.scroll.root.y == 26 and PANEL.dock.scroll.size[2] == -26 and PANEL.dock.scroll.size[4] == 1.0,
  "scroll area under the header")
assert(CONTEXTS[PANEL.dock.container], "the header's tooltips are placed through a context")
assert(titleText.hooks and titleText.hooks[ui.Hook.ONCLICK], "clicking the title closes the menu too")
btn("MENU").action(); logic()
assert(objs[MENU], "menu open")
catcher.hooks[ui.Hook.ONCLICK](catcher, 10, 10); logic()
assert(not objs[MENU], "clicking the overlay closes the menu")
local hint; for _, t in ipairs(TIPS) do if type(t.text) == "string" and t.text:find("Unlock the game's interface") and t.text:find("resize") then hint = t end end
assert(hint and hint.spec.placement == "above", "move hint above the title")

-- add a timer via +: 0h 1m, name with markup, notify, Reception Bell
-- clicks run as PrettyUI, so their effects land on our next tick
btn("PLUS").action(); logic()
-- wide enough for "Add timer" (175) + gap (8) + "Cancel" (150) + sides (44)
-- plus the scrollbar (18): the form is taller than the window
-- no scrollbar now: the window fits its content
assert(WINDOW.opts.width == 377 and WINDOW.opts.x == -189, "add window fits both buttons: " .. WINDOW.opts.width)
assert(WINDOW.fitted and WINDOW.fitted[2] == 380 + 32 + 8, "window height fitted to the form: " .. tostring(WINDOW.fitted and WINDOW.fitted[2]))
assert(WINDOW.root.y == -(380 + 40) // 2, "and centred again")
local f = fieldsOf(WINDOW)
-- "Time", then HH : MM : SS on one row, each field as wide as three digits
-- (the mock font: 7 px a character, so 21) + 8 px margins + 4 for the caret
assert(f[2].o.width == 41 and f[3].o.width == 41 and f[4].o.width == 41, "three-digit fields: " .. f[2].o.width)
assert(f[2].o.inline and f[3].o.inline and f[4].o.inline, "on the Time label's row")
assert(f[2].o.maxLength == 3 and f[3].o.maxLength == 2 and f[4].o.maxLength == 2, "hours take 3 digits, the rest 2")
assert(f[2].root.text.alignHorizontal == ui.AlignMode.CENTRE and f[4].root.text.alignHorizontal == ui.AlignMode.CENTRE
  and f[1].root.text.alignHorizontal == nil, "time fields centred, the name field not")
assert(f[2].text == "" and f[3].text == "" and f[4].text == ""
  and f[2].o.placeholder == "HH" and f[3].o.placeholder == "MM" and f[4].o.placeholder == "SS",
  "new timer: HH MM SS as placeholders, nothing to delete")
do local colons = 0; for _, a in ipairs(WINDOW.added) do if a.content == ":" then colons = colons + 1 end end
assert(colons == 2, "two colons between them") end
-- the label and colons as tall as the fields (30), so centred on them; the label as wide as its text
for _, a in ipairs(WINDOW.added) do
  if a.content == "Time" then assert(a.o.height == 30 and a.o.width == 4 * 7 + 6, "Time label: field height, text width + 6") end
  if a.content == ":" then assert(a.o.height == 30, "colon: field height") end
end
local popupTip; for _, a in ipairs(WINDOW.added) do if a.sprite and a.o.tooltip and a.o.tooltip:find("^Shows a popup") then popupTip = a.o.tooltip end end
assert(popupTip and popupTip:find("Drag the popup by its title bar"), "the popup checkbox's info icon says the popup can be moved")
f[1].text = "Herb<br> run"; f[2].text = "0"; f[3].text = "1"
for _, a in ipairs(WINDOW.added) do if a.GetSelectedValue then assert(a.root.hidden, "no Buff / Debuff while off") end end
-- tick the popup, pulse, and buff bar (not Repeat or the repeated alarm: covered later)
for _, a in ipairs(WINDOW.added) do
  if a.IsSelected and ({ notify = true, pulse = true, buff = true })[a.choices[1].value] then a:click(a.choices[1].value) end
end
-- the buff bar's Buff / Debuff choice: on its checkbox's row, shown only while it's ticked (just now)
for _, a in ipairs(WINDOW.added) do if a.GetSelectedValue then
  assert(a.o.inline and not a.root.hidden and a.value == "buff", "buff bar choice shown with its checkbox") end end
-- each checkbox has no tooltip of its own: an info icon after it carries it
local boxes, icons = {}, {}
for i, a in ipairs(WINDOW.added) do
  if a.IsSelected then
    boxes[#boxes + 1] = a
    local icon = WINDOW.added[i + 1]
    if icon and icon.sprite and icon.o.inline and icon.o.tooltip then icons[#icons + 1] = icon end
  end
end
assert(#boxes == 6 and #icons == 6, "six checkboxes, each followed by an info icon: " .. #boxes .. " " .. #icons)
for _, b in ipairs(boxes) do assert(b.choices[1].tooltip == nil and b.o.tooltip == nil, "no tooltip on the checkbox") end
assert(icons[1].o.tooltip:find("^Starts again") and icons[2].o.tooltip:find("^Once it goes off")
  and icons[3].o.tooltip:find("^Shows a popup")
  and icons[4].o.tooltip:find("brightens and dims") and icons[5].o.tooltip:find("buff bar or debuff bar")
  and icons[6].o.tooltip:find("every 5 seconds"), "the icons say what each does")
assert(boxes[1].choices[1].text == "Repeat" and boxes[2].choices[1].text == "Show until dismissed"
  and boxes[2].o.inline and boxes[2].disabled and boxes[6].choices[1].text == "Repeat sound until dismissed",
  "Repeat first, Show until dismissed beside it (greyed out until Repeat), the repeated alarm last")
assert(icons[1].root.spriteID == id.Sprite.RS3_ICON_INFO_21PX_2 and icons[1].o.size == 17, "the game's info icon, 17 px")
local combo; for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then combo = a end end
-- Alt1's order (Nuclear Meltdown, unused there, last), kept by `order`: the game's combo sorts by label
assert(combo.o.maxVisibleEntries == 14, "sound dropdown shows more rows")
-- opening re-runs the filter: batched into one rebuild, none for a plain open (PrettyUI's
-- own did a full rebuild per entry, which froze the client with this many sounds)
local list = combo.dropdown
combo:_Filter("")
assert(list.rebuilds == 0, "plain open: no rebuild: " .. list.rebuilds)
combo:_Filter("cabbage")
local shown = 0; for _, e in pairs(list.entriesByID) do if e.visible then shown = shown + 1 end end
assert(list.rebuilds == 1 and shown == 4, "filter: one rebuild, the four cabbages: " .. list.rebuilds .. ", " .. shown)
combo:_Filter("")
assert(list.rebuilds == 2, "clearing the filter: one more rebuild")
-- picking from the list previews it and leaves the list open, to try the next
local catcher; for _, k in ipairs(WINDOW.root.kids) do if k.hooks and k.hooks[ui.Hook.ONCLICK] and k.hidden and not k.dead then catcher = k end end
assert(catcher, "a hidden click catcher for the sound list, inside the editor window")
for _, k in ipairs(LAYER.kids) do assert(k.hooks == nil or k.hooks[ui.Hook.ONCLICK] == nil or k ~= catcher, "not on the shared layer") end
combo:_Open()
assert(combo.open and not catcher.hidden and list.root.front > catcher.front, "open: catcher shown, under the list")
combo:clickEntry(2); logic()
assert(combo.open and combo.id == 2 and playingNames() == "#11", "list stays open after a pick: " .. playingNames())
-- a click anywhere else (on the catcher) closes it; the catcher hides again
catcher.hooks[ui.Hook.ONCLICK]()
assert(not combo.open and catcher.hidden, "a click elsewhere closes the list")
-- the window hiding the list on a re-sync (its field scrolled out of view) hides the catcher too
combo:_Open(); combo.clipped = true
local listOverlay = WINDOW.overlays[list.root]
assert(listOverlay.isVisible() == false and catcher.hidden, "list hidden by a re-sync: catcher hidden")
combo.clipped = false
assert(listOverlay.isVisible() == true and not catcher.hidden, "and back with it")
catcher.hooks[ui.Hook.ONCLICK]()
for _, i in ipairs(INSTANCES) do i.playing = false end
local labels = {}; for i, e in ipairs(combo.o.entries) do labels[i] = e.label; assert(e.order == i, "ordered entry " .. i) end
-- None first, then the catalog's own order
local Sound = require("src/sound/controller")
-- (not the dev-only test entry, last: this isn't a dev plugin)
assert(labels[1] == "None" and #labels == #Sound.SOUNDS - 1 and Sound.SOUNDS[#Sound.SOUNDS].devTest,
  "None, then the catalog: " .. table.concat(labels, ","))
for i, e in ipairs(Sound.SOUNDS) do assert(e.devTest or labels[i] == e.label, "dropdown order matches the catalog at " .. i) end
-- a game sound is looked up by name and played by its number, with no parameters
local function pickLabel(label) for _, e in ipairs(combo.o.entries) do if e.label == label then combo:pick(e.id) end end; logic() end
pickLabel("Info popup")
assert(playingNames() == "#99" and PLAY_VOLUME == nil, "game sound by name (mock id.Sound.ARCH_INFO_POPUP = 99): " .. playingNames())
pickLabel("Level up sparkle")
assert(playingNames() == "#12", "preview plays: " .. playingNames())
pickLabel("Twinkle")
assert(playingNames() == "#11", "picking another stops the previous preview: " .. playingNames())
assert(played[#played] == "#11", "sound preview on pick")
WINDOW:find("Add timer").fn()
assert(#db["persistent-timers"] == 1, "nothing saved inside the click itself")
logic()
assert(#db["persistent-timers"] == 2 and db["persistent-timers"][2].name == "Herb run", "added, name cleaned")
assert(catcher.dead, "the sound list's click catcher goes with the editor window")
assert(rowsShown() == 2, "row added on the same tick")

assert(playingNames() == "", "closing the editor stops the preview: " .. playingNames())
for _, i in ipairs(INSTANCES) do i.playing = false end -- alarms play out

-- validation: zero duration keeps the window open with Alt1's message
btn("PLUS").action(); logic()
f = fieldsOf(WINDOW); f[2].text = "0"; f[3].text = "0"
WINDOW:find("Add timer").fn(); logic()
local err; for _, a in ipairs(WINDOW.added) do if type(a.content)=="string" and a.content:find("greater than 0") then err = a end end
assert(err and #db["persistent-timers"] == 2, "zero duration rejected")
WINDOW:find("Cancel").fn(); logic()
assert(objs[WINDOW] == nil, "cancel closes")

-- run 60 s: Herb run finishes -> its alarm + popup
local before = #played
ticks(60 * 50 + 30)
assert(played[#played] == "#11" and #played == before + 1, "alarm on finish")
assert(popupShows("Herb run") and objs[POPUP], "finish popup shows the name")
-- added with "Show in buff bar when finished" (Buff): the game's timer icon, DONE, its name
assert(#BUFFS == 1 and BUFFS[1].kind == "buff" and BUFFS[1].o.label == "DONE" and BUFFS[1].o.spriteID == 10432 and BUFFS[1].o.font == 11
  and BUFFS[1].o.tooltip == "Timer finished: Herb run" and BUFFS[1].o.borderRgba == 0x7A5A14FF, "in the buff bar once finished, with the default amber border")
assert(BUFFS[1]._bar.entriesByID[BUFFS[1]._id].tooltipTarget.clickthrough == true,
  "nothing to dismiss: clicks go through the entry to the game")
assert(POPUP.opts.x == (1600 - 300) // 2 and POPUP.opts.y == 20, "default spot: top centre")
assert(POPUP.opts.respectInterfaceLock == true and POPUP.opts.title == "TIMER FINISHED", "a Window: drags by its title, no Alt, unless locked")
-- one name: exactly as tall as its line (title 32 + 12 + line 24 + 12 + border 8), not PrettyUI's 140 minimum
assert(POPUP.opts.height == 88 and POPUP.opts.minHeight == 88, "popup fits one line: " .. tostring(POPUP.opts.height))
-- the pointer over it (as when dragging) keeps it up; it closes 5 s after it leaves
POPUP.root.hooks[ui.Hook.ONMOUSEOVER](); ticks(20 * 50)
assert(objs[POPUP], "kept while the pointer is over it")
POPUP.opts.onPositionChange(POPUP, 50, 60); logic()
assert(db["persistent-timers-settings"].popupX == 50 and db["persistent-timers-settings"].popupY == 60, "dragged spot saved")
POPUP.root.hooks[ui.Hook.ONMOUSELEAVE](); ticks(5 * 50 - 2)
assert(objs[POPUP], "still up just before 5 s")
ticks(3)
assert(not objs[POPUP], "closed after 5 s")
-- reordering is only in the action menu: holding Alt shows no arrows
ALT = true; logic()
assert(not btn("ARROW_UP") and not btn("ARROW_DOWN"), "no reorder arrows on the overlay")
ALT = false

-- the action menu has Up and Down on one line (one timer per line), with the ends disabled
btn("MENU", 2).action(); logic()
local upItem, downItem = MENU:find(501), MENU:find(502) -- arrow icons
assert(upItem.o.tooltip == nil and downItem.o.tooltip == nil, "the arrows need no tooltips")
assert(upItem and downItem and downItem.o.inline and not upItem.o.inline, "Up and Down share a line")
assert(not upItem.disabled and downItem.disabled, "the last timer can't move down")
assert(MENU.opts.height == 2 * 4 + 2 * 6 + 4 * 24 + 3 * 4, "four lines tall: " .. MENU.opts.height)
upItem.fn(); logic()
assert(db["persistent-timers"][1].name == "Herb run", "moved up")
assert(objs[MENU] and MENU:find(501).disabled and not MENU:find(502).disabled, "menu reopens under the moved timer")
assert(MENU.opts.y == 200 + 4 + 30 + 20 + 2, "now under row 1: " .. MENU.opts.y)
MENU:find(502).fn(); logic()
assert(db["persistent-timers"][2].name == "Herb run", "moved back down")
catcherClose = PANEL.content.kids[1]; catcherClose.hooks[ui.Hook.ONCLICK](); logic()
assert(not objs[MENU], "closed")

-- Herb run was added with "Pulse when finished": its bar swings between two ambers
local doneFill
for _, k in ipairs(PANEL.content.kids) do if k.kids and k.kids[5] and k.kids[5].content == "DONE" then doneFill = k.kids[2] end end
local seen = {}
for _ = 1, 100 do logic(); seen[doneFill.rgba] = true end
local n = 0; for c in pairs(seen) do n = n + 1; assert(c >= 0x7A5A14CC and c <= 0xD9A030CC, string.format("colour in range: %08X", c)) end
assert(n > 10, "it changes smoothly over 2 s: " .. n .. " shades")
assert(db["persistent-timers"][2].pulse == true and db["persistent-timers"][1].pulse == false, "pulse is per timer")

-- these rows are wide (284): Restart is a button of its own; once done, Pause is greyed out
local restartBtn = btn("REFRESH", 2)
assert(restartBtn and restartBtn.tooltip.text == "Restart" and btn("PAUSE", 2).disabled and not btn("PAUSE", 1).disabled,
  "finished row: its own restart, pause greyed out")
btn("PAUSE", 2).action(); logic()
assert(db["persistent-timers"][2].remaining == 0, "the greyed-out pause does nothing")
restartBtn.action(); logic()
assert(db["persistent-timers"][2].remaining > 59.9 and not btn("PAUSE", 2).disabled, "restarted (then one tick ran); pause back")
ticks(25)
assert(#BUFFS == 0, "restarted: out of the buff bar")
ticks(60 * 50 + 30) -- let it finish again for the steps below
assert(btn("PAUSE", 2).disabled, "done again")
assert(#BUFFS == 1, "and back in the buff bar")

-- pause the first timer: sprite flips to PLAY
btn("PAUSE").action(); logic()
assert(db["persistent-timers"][1].paused == true)
assert(btn("PLAY") and btn("PLAY").tooltip.text == "Resume", "play sprite shown when paused")

-- the action menu opens under row 2's menu button, right edges aligned
btn("MENU", 2).action(); logic()
assert(MENU and objs[MENU], "menu open")
assert(MENU.opts.x == 500 + 4 + 264 + 20 - 110 and MENU.opts.y == 200 + 4 + 62 + 20 + 2, "menu placed under its button: " .. MENU.opts.x .. "," .. MENU.opts.y)
btn("MENU", 2).action(); logic()
assert(not objs[MENU], "menu button again closes it")
btn("MENU", 2).action(); logic()
local firstMenu = MENU
btn("MENU", 1).action(); logic()
assert(not objs[firstMenu] and objs[MENU], "another row's menu replaces it")
btn("PLAY").action(); logic() -- row 1 is paused here
assert(not objs[MENU], "other overlay buttons close the menu")
btn("PAUSE").action(); logic() -- pause it again for the steps below

-- edit the finished timer from its menu, then delete it while the editor is open
btn("MENU", 2).action(); logic()
MENU:find("Edit").fn(); logic()
assert(not objs[MENU] and WINDOW and objs[WINDOW], "edit from the menu opens the editor and closes the menu")
local editWin = WINDOW
btn("MENU", 2).action(); logic()
MENU:find("Delete").fn(); logic()
assert(CONFIRM.o.body == 'Delete "Herb run"?')
CONFIRM.o.onConfirm(); logic()
assert(#db["persistent-timers"] == 1, "deleted")
assert(objs[editWin] == nil, "editor closed when its timer is deleted")
logic()
assert(rowsShown() == 1)

-- edit keeps elapsed time when lengthening (45 of 90 min elapsed -> 2h leaves 75 min)
local elapsedBefore = db["persistent-timers"][1].length - db["persistent-timers"][1].remaining
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
f = fieldsOf(WINDOW)
assert(f[2].text == "1" and f[3].text == "30", "editor pre-filled 1h 30m")
assert(WINDOW.opts.width == 377, "edit window is the same size as the add window: " .. WINDOW.opts.width)
assert(WINDOW:find("Save").o.width == 175, "Save is as wide as Add timer")
f[2].text = "2"; f[3].text = "0"
WINDOW:find("Save").fn(); logic()
local t1 = db["persistent-timers"][1]
assert(t1.length == 7200 and math.abs(t1.remaining - (7200 - elapsedBefore)) < 1e-6, "elapsed kept: " .. t1.remaining)
assert(t1.paused == true, "pause kept across edit")

-- drag saves position
PANEL.opts.onPositionChange(PANEL, 610, 220, false); logic()
assert(db["persistent-timers-settings"].overlayX == 610)

-- Alt-drag ignores the game's interface lock; resizing follows it (below)
assert(PANEL.opts.respectInterfaceLock == false)

-- hide via HIDE, then show again from the plugin window
btn("HIDE").action(); logic()
assert(rowsShown() == 0 and db["persistent-timers-settings"].overlayVisible == false, "hidden")
layerSub({ component = comp() })
local toggle; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.overlay ~= nil then toggle = a end end
assert(toggle:IsSelected("overlay") == false)
toggle:click("overlay"); logic()
assert(rowsShown() == 1, "shown again from the plugin window")
-- resize the overlay from its edge: rows lay out again, the time stays centred
assert(PANEL.opts.resizable and PANEL.opts.minHeight == PANEL.opts.maxHeight and PANEL.opts.minWidth == 180, "resizable, width only, 180 at least")
PANEL:SetSize(400, PANEL.opts.height); logic()
local menuBtn = btn("MENU")
local inner = 400 - 8 - 8
assert(menuBtn.root.x == 4 + inner - 2 * 20 - 2 - 4 + 22, "buttons follow the right edge: " .. tostring(menuBtn.root.x))
-- the countdown cell is as wide as its text (mock font: 7 px a character) + 8, at
-- least "00:00" wide, and stays centred
local timeCell; for _, k in ipairs(PANEL.content.kids) do for _, t in ipairs(k.kids) do
  if type(t.content) == "string" and (t.content:find("%d:%d") or t.content == "PAUSED" or t.content == "DONE") then timeCell = t end end end
assert(timeCell, "a countdown cell")
local expectW = math.max(#timeCell.content, 5) * 7 + 8
assert(timeCell.width == expectW and timeCell.x == inner // 2 - expectW // 2,
  "countdown sized to its text and centred: " .. timeCell.width .. " for " .. timeCell.content)
assert(db["persistent-timers-settings"].overlayWidth ~= 400, "not saved mid-drag")
ticks(25)
assert(db["persistent-timers-settings"].overlayWidth == 400, "width saved once the edge is still")
-- a click on the overlay's frame closes the menu too
btn("MENU").action(); logic()
PANEL.root.hooks[ui.Hook.ONCLICK](); logic()
assert(not objs[MENU], "frame click closes the menu")
VIEW:find("Reset position and size").fn(); logic()
assert(PANEL.opts.x == 60 and PANEL.opts.y == 60 and PANEL.opts.width == 300, "position and width reset")
-- the plugin window can hide the overlay's header: rows move up, add/hide go
local header; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.header ~= nil then header = a end end
-- the header and height checkboxes: an info icon after each carries what it does
local function iconAfter(box) for i, a in ipairs(VIEW.added) do if a == box then local n = VIEW.added[i + 1]; return n and n.sprite and n.o.inline and n end end end
assert(header.choices[1].tooltip == nil and iconAfter(header) and iconAfter(header).o.tooltip:find("^The TIMERS title"), "header: tooltip on its info icon")
local heightBoxTip; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.height ~= nil then heightBoxTip = a end end
assert(heightBoxTip.choices[1].tooltip == nil and iconAfter(heightBoxTip).o.tooltip:find("^On: Drag"), "height: tooltip on its info icon")
local showOnly; for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.overlay ~= nil then showOnly = a end end
-- the layouts explained on an info icon after the "Layout:" label, not on the choices;
-- Compact on its own info icon
local layoutLabel, layoutChoice, compactBoxTip; for _, a in ipairs(VIEW.added) do
  if a.content == "Layout:" then layoutLabel = a elseif a.GetSelectedValue and #a.choices > 1 then layoutChoice = a
  elseif a.IsSelected and a.sel.compact ~= nil then compactBoxTip = a end end
assert(iconAfter(layoutLabel) and iconAfter(layoutLabel).o.tooltip:find("^%- List") and iconAfter(layoutLabel).o.offsetY == (24 - 17) // 2
  and layoutChoice.o.tooltip == nil and layoutLabel.o.columnGap == 4, "layout: tooltip on the label's info icon (close after it), not the choices")
assert(compactBoxTip.choices[1].tooltip == nil and iconAfter(compactBoxTip).o.tooltip:find("^Smaller timers"), "compact: tooltip on its info icon")
assert(not iconAfter(showOnly), "no icon after Show timers overlay")
assert(header:IsSelected("header") == true, "header shown by default")
header:click("header"); logic()
assert(db["persistent-timers-settings"].overlayHeader == false, "saved")
assert(not btn("PLUS") and not btn("HIDE"), "no add/hide buttons without the header")
-- the interface is unlocked (the mock's default): a thin bar along the top,
-- inside the frame (as the game's own interfaces show), with the frame's edges
-- under it, to drag it by; the rows start under it
local function titleBar()
  local fill, edge, extra
  for _, k in ipairs(PANEL.dock.container.kids) do
    if k.fill == true and k.rgba == 0x402816FF then fill = k end
    if k.spriteID == 18196 then edge = k end
    if k.spriteID == 18197 then extra = k end
  end
  assert(not extra, "one border under the bar, not two")
  return fill and edge and { fill = fill, edge = edge }
end
local bar = titleBar()
assert(bar and bar.fill.y == 0 and bar.fill.height == 9 and bar.fill.width == PANEL.width - 8, "thin bar while unlocked")
assert(bar.edge.y == 9 and bar.edge.height == 4 and bar.edge.isTiling, "the frame's top edge under it")
assert(PANEL.dock.scroll.root.y == 13 and btn("MENU").root.y == 4 + 4, "rows under it: " .. btn("MENU").root.y)
-- the game's little X over the frame's top-right corner, flush with it, as on the
-- game's own bars (on the plugin layer: the frame would clip it); the drag area
-- stops short of it
local x = barClose()
assert(x and x.width == 12 and x.height == 12 and x.x == PANEL.root.x + PANEL.width - 12
  and x.y == PANEL.root.y, "X over the top-right corner: " .. tostring(x and x.x) .. "," .. tostring(x and x.y))
assert(x.clickthrough == false and x.hooks[ui.Hook.ONCLICK], "it takes clicks")
x.hooks[ui.Hook.ONMOUSEOVER](x); assert(x.spriteID == 18445, "hover sprite")
x.hooks[ui.Hook.ONMOUSELEAVE](x); assert(x.spriteID == 18444, "and back")
local barDrag; for _, k in ipairs(LAYER.kids) do if not k.dead and k.hooks and k.hooks[ui.Hook.ONHOLD] and k.hooks[ui.Hook.ONRELEASE] then barDrag = k end end
assert(barDrag.x + barDrag.width == x.x - 2 and barDrag.height == 13, "drag area clear of the X: " .. barDrag.width)
assert((x.front or 0) > (barDrag.front or 0), "the X raised over the drag layer")
-- clicked: hides the overlay, as the header's hide button does (next tick)
x.hooks[ui.Hook.ONCLICK](x, 0, 0)
assert(objs[PANEL], "not destroyed inside its own click")
logic()
assert(db["persistent-timers-settings"].overlayVisible == false and not objs[PANEL], "hidden")
assert(showOnly:IsSelected("overlay") == false, "the plugin window's box follows")
showOnly:click("overlay"); logic()
assert(barClose(), "shown again, with its X")
local unlockedH = PANEL.opts.height
---@diagnostic disable-next-line: missing-fields
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = { value = 1 }
ticks(25)
assert(not titleBar() and not barClose() and PANEL.dock.scroll.root.y == 0, "no bar (nor X) while locked")
assert(PANEL.opts.height == unlockedH - 13 and btn("MENU").root.y == 4 + 4, "first row near the top: " .. PANEL.opts.height)
var.VarPlayer.TOPLEVEL_V2_CUSTOMIZATION_LOCK = nil
ticks(25)
assert(titleBar(), "unlocked again: the bar is back")
header:click("header"); logic()
assert(btn("PLUS") and btn("MENU").root.y == 4 and PANEL.dock.scroll.root.y == 26, "header back")

-- the plugin window shows a test popup at the saved spot, and resets it
-- popup duration: a whole number >= 0; anything else is refused with a message
local secs; for _, a in ipairs(VIEW.added) do if a.GetText and a.text == "5" then secs = a end end
assert(secs, "duration field shows the default 5")
local secsIcon; for i, a in ipairs(VIEW.added) do if a == secs then secsIcon = VIEW.added[i + 1] end end
assert(secs.o.tooltip == nil and secsIcon and secsIcon.sprite and secsIcon.o.inline
  and secsIcon.o.tooltip:find("0 keeps a popup open") and secsIcon.root.spriteID == id.Sprite.RS3_ICON_INFO_21PX_2
  and secsIcon.o.offsetY == (30 - 17) // 2, "0 explained on an info icon right of the field, not on the field")
secs.text = "-2"; secs.o.onChange(secs); logic()
assert(db["persistent-timers-settings"].popupSeconds ~= -2, "negative refused")
local errText; for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("whole number") then errText = a end end
assert(errText and errText.rgba == 0xFF6A5AFF, "error shown in the label, in red")
secs.text = "0"; secs.o.onChange(secs); logic()
assert(db["persistent-timers-settings"].popupSeconds == 0 and errText.content == "Close popups after (seconds):" and errText.rgba ~= 0xFF6A5AFF, "0 accepted, label back")
VIEW:find("Show test popup").fn(); logic()
ticks(50 * 30)
assert(objs[POPUP], "0 keeps the popup open")
POPUP:Close(); logic()
secs.text = "2"; secs.o.onChange(secs); logic()
VIEW:find("Show test popup").fn(); logic()
ticks(2 * 50 + 1)
assert(not objs[POPUP], "closes after the chosen 2 s")
secs.text = "5"; secs.o.onChange(secs); logic()
VIEW:find("Show test popup").fn(); logic()
assert(objs[POPUP] and POPUP.opts.x == 50 and POPUP.opts.y == 60, "test popup at the saved spot")
VIEW:find("Reset popup position").fn(); logic()
assert(objs[POPUP] and POPUP.opts.x == 650 and POPUP.opts.y == 20 and db["persistent-timers-settings"].popupX == nil, "reset to top centre")
POPUP:Close(); logic() -- the window's own X
assert(not objs[POPUP], "its X dismisses it")
-- a popup with nothing to draw on doesn't keep its name for a later one
LAYER_GONE = true
VIEW:find("Show test popup").fn(); logic()
LAYER_GONE = false
assert(not objs[POPUP] or POPUP.opts.title == "TIMER FINISHED")
VIEW:find("Show test popup").fn(); logic()
assert(POPUP.opts.title == "TIMER FINISHED", "only the new name: " .. POPUP.opts.title)
-- ...nor does one reset with nothing to draw on
LAYER_GONE = true
VIEW:find("Reset popup position").fn(); logic()
LAYER_GONE = false
VIEW:find("Show test popup").fn(); logic()
assert(POPUP.opts.title == "TIMER FINISHED", "reset without a layer drops the names: " .. POPUP.opts.title)
POPUP:Close(); logic()

-- two Save clicks in one tick add one timer, not two
local countBefore = #db["persistent-timers"]
VIEW:find("Add timer").fn(); logic()
local ff = fieldsOf(WINDOW); ff[3].text = "5"
WINDOW:find("Add timer").fn(); WINDOW:find("Add timer").fn(); logic()
assert(#db["persistent-timers"] == countBefore + 1, "one timer added: " .. #db["persistent-timers"] - countBefore)
logic()

-- the plugin window closed by the client: refresh leaves its dead parts alone,
-- going by the interface id read at mount (its components aren't asked again)
local windowLayer = comp(); windowLayer.interfaceID = 77
layerSub({ component = windowLayer })
local summaryText = VIEW.added[2]
DEAD[77] = true
summaryText.content = "untouched"
ticks(25)
assert(summaryText.content == "untouched", "no writes to a closed plugin window")
-- nor a deferred callback queued as it closed (the seconds field submits on focus loss)
local closedSeconds; for _, a in ipairs(VIEW.added) do if a.GetText then closedSeconds = a end end
closedSeconds.text = "7"; closedSeconds.o.onChange(); logic()
assert(db["persistent-timers-settings"].popupSeconds ~= 7, "closed window's field not read")
DEAD[77] = nil
objs[VIEW] = nil -- the client unloaded it; the plugin forgot it rather than destroying it
for _, a in ipairs(VIEW.added) do if a.pick and a.GetValue then objs[a] = nil end end -- its pickers with it
layerSub({ component = comp() }) -- reopening the plugin window mounts a fresh view

-- remounting the plugin window destroys the previous view
local oldView = VIEW
layerSub({ component = comp() })
assert(objs[oldView] == nil, "old plugin window view destroyed on remount")

-- a game clock that stops changing (hidden) puts a warning on the overlay; a change clears it
local function warning()
  for _, k in ipairs(PANEL.content.kids) do
    if type(k.content) == "string" and k.content:find("Game clock hidden") then return k end
  end
end
nextMinute(); ticks(25)
assert(not warning(), "no warning while the clock is changing")
local plainHeight = PANEL.opts.height
ticks(60 * 50)
assert(not warning(), "a minute without a change is normal")
ticks(20 * 50)
local w = warning()
assert(w, "warning after 75 s without a change")
assert(PANEL.opts.height == plainHeight + 4 + 20, "the overlay grows to fit it: " .. PANEL.opts.height)
local tipFound; for _, t in ipairs(TIPS) do if objs[t] and type(t.text) == "string" and t.text:find("Settings > Interfaces > Game Clock") then tipFound = true end end
assert(tipFound, "its tooltip says how to show the clock")
nextMinute(); ticks(25)
assert(not warning() and PANEL.opts.height == plainHeight, "cleared as soon as the clock changes")

-- no rebuild dropped and re-added PrettyUI's panel subscription in one tick
assert(not SUBSCRIPTION_LOST, "a rebuild lost PrettyUI's resize / Alt-drag subscription")

-- shutdown leaves nothing
btn("PLUS").action(); logic()
assert(objs[WINDOW], "editor open at shutdown")
btn("MENU").action(); logic()
assert(objs[MENU], "a menu open at shutdown too")
PluginShutdown()
local leftover = 0 for o in pairs(objs) do leftover = leftover + 1; realPrintLeft = (o.o and "confirm") or (o.sprite and "button:" .. o.sprite) or (o.opts and "host") or "tooltip"; print("left:", realPrintLeft) end
assert(leftover == 0, "prettyui objects left: " .. leftover)
assert(logic == nil and layerSub == nil)
print("OK; writes:", writes)
