-- spec/smoke/repeat.lua — Repeat, and "Repeat sound until dismissed" with its ways to stop.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

local function fresh(compact, layout)
  db["persistent-timers"] = {}
  db["persistent-timers-clock"] = {}
  db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true, overlayLayout = layout or "list",
    overlayCompact = compact }
  dofile("main.lua")
  layerSub({ component = comp() })
  ticks(25)
end
-- add a timer of `seconds` with the Twinkle alarm and these checkboxes ticked
local function add(name, seconds, boxes)
  VIEW:find("Add timer").fn(); logic()
  local f = fieldsOf(WINDOW)
  f[1].text = name; f[4].text = tostring(seconds)
  for _, a in ipairs(WINDOW.added) do
    if a.GetSelectedID then for _, e in ipairs(a.o.entries) do if e.label == "Twinkle" then a:pick(e.id) end end end
    if a.IsSelected and boxes[a.choices[1].value] then a:click(a.choices[1].value) end
  end
  logic()
  WINDOW:find("Add timer").fn(); logic()
end

-- Repeat greys out Pulse and the buff bar (and its Buff / Debuff), keeping their
-- ticks, unless "Show until dismissed" (beside it, greyed out until Repeat) is ticked
fresh()
VIEW:find("Add timer").fn(); logic()
do
local box = {}
for _, a in ipairs(WINDOW.added) do if a.IsSelected then box[a.choices[1].value] = a end
  if a.GetSelectedValue then box.radio = a end end
box.pulse:click("pulse"); logic()
-- the game's speaker before "Alarm sound", for looks: inline at the row's left, the label past it
local label, icon
for _, x in ipairs(WINDOW.added) do
  if x.content == "Alarm sound" then label = x end
  if x.sprite == 505 then icon = x end
end
assert(label and icon and icon.root.spriteID == 505 and icon.o.inline and icon.o.size == 16
  and icon.o.x + 16 + 6 == label.o.x and icon.o.offsetY == 4, "a speaker before Alarm sound")
assert(not box.pulse.disabled and not box.buff.disabled and box.untilDismissed.disabled,
  "not greyed out to start with; Show until dismissed is")
box.repeats:click("repeats"); logic()
assert(box.pulse.disabled and box.buff.disabled and box.radio.disabled and not box.notify.disabled
  and not box.untilDismissed.disabled, "Repeat ticked: Pulse and the buff bar greyed out, Show until dismissed not")
box.untilDismissed:click("untilDismissed"); logic()
assert(not box.pulse.disabled and not box.buff.disabled and box.pulse:IsSelected("pulse"),
  "Show until dismissed ticked: Pulse and the buff bar back, Pulse still ticked")
box.repeats:click("repeats"); logic()
assert(box.untilDismissed.disabled and not box.pulse.disabled, "Repeat unticked: Show until dismissed greyed out")
end
WINDOW:find("Cancel").fn(); logic()
-- Repeat: the alarm and popup at the end of each round, never shown as finished
-- (here with Show until dismissed: ALARM until dismissed)
add("Loop", 10, { repeats = true, untilDismissed = true, notify = true })
assert(db["persistent-timers"][1].repeats == true, "Repeat saved")
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
do local pulseBox; for _, a in ipairs(WINDOW.added) do if a.IsSelected and a.choices[1].value == "pulse" then pulseBox = a end end
assert(not pulseBox.disabled, "editing one with Show until dismissed: Pulse as any") end
WINDOW:find("Cancel").fn(); logic()
local before = #played
ticks(10 * 50 + 5)
assert(#played == before + 1 and popupShows("Loop"), "end of a round: alarm and popup: " .. (#played - before))
assert(not overlayText("DONE") and db["persistent-timers"][1].remaining > 9, "straight into the next round, saved so")
-- it went off: ALARM in place of its countdown until dismissed, saved so, and the
-- speaker button (Dismiss: no sound repeats) to dismiss it
assert(overlayText("ALARM") and db["persistent-timers"][1].wentOff == true and btn("AUDIO")
  and btn("AUDIO").tooltip.text == "Dismiss", "went off: ALARM until dismissed")
ticks(10 * 50)
assert(#played == before + 2, "and again at the end of the next: " .. (#played - before))
btn("AUDIO").action(); logic()
assert(not overlayText("ALARM") and not btn("AUDIO") and db["persistent-timers"][1].wentOff == nil,
  "dismissed: its countdown back, saved so")
-- pausing dismisses it too
ticks(10 * 50)
assert(overlayText("ALARM"), "went off again")
btn("PAUSE").action(); logic()
assert(not overlayText("ALARM") and db["persistent-timers"][1].wentOff == nil, "paused: dismissed")
PluginShutdown()

-- the repeated alarm: every 5 s once finished, until dismissed
fresh()
add("Nag", 3, { repeatSound = true, notify = true })
assert(db["persistent-timers"][1].repeatSound == true, "the repeated alarm saved")
before = #played
ticks(3 * 50 + 5)
assert(#played == before + 1 and popupShows("Nag"), "finished: the alarm and popup")
-- the popup's X (while it's up: it closes itself after 5 s) stops it
POPUP:Close(); logic()
ticks(12 * 50)
assert(#played == before + 1, "popup closed: no more: " .. (#played - before))
btn("MENU").action(); logic()
MENU:find("Restart").fn(); logic()
ticks(3 * 50 + 5)
assert(#played == before + 2, "restarted and finished again: the alarm")
ticks(5 * 50)
assert(#played == before + 3, "5 s later, again (the popup timing out doesn't stop it): " .. (#played - before))
ticks(5 * 50)
assert(#played == before + 4, "and again")
-- the plugin window's slider: a shorter repeat applies at once, and is saved once still
do local slider, label
  for i, a in ipairs(VIEW.added) do
    if type(a.content) == "string" and a.content:find("^Repeat sound every: ") then slider, label = VIEW.added[i + 1], a end
  end
  assert(slider and slider:GetValue() == 5 and label.content == "Repeat sound every: 5 seconds", "the repeat slider, at 5 s")
  slider:SetValue(2); logic()
  assert(label.content == "Repeat sound every: 2 seconds", "its label follows")
  ticks(2 * 50)
  assert(#played == before + 5 and db["persistent-timers-settings"].repeatSoundSeconds == 2,
    "2 s later, again (not 5), and saved: " .. (#played - before))
  slider:SetValue(5); logic()
  before = before + 1 -- the extra play
end
-- the menu has no Stop sound (the speaker button beside the others is it), and the
-- usual height
btn("MENU").action(); logic()
assert(MENU:find("Stop sound") == nil and MENU.added[1].label == "Restart" and MENU.opts.width == 110,
  "no Stop sound in the menu")
btn("MENU").action(); logic()
btn("AUDIO").action(); logic()
ticks(12 * 50)
assert(#played == before + 4, "stopped by the speaker: no more: " .. (#played - before))
-- full rows: while it plays, the game's speaker button just left of the main button
-- (still Restart), the countdown clear of it; it silences the timer, which stays done
btn("MENU").action(); logic()
MENU:find("Restart").fn(); logic()
assert(not btn("AUDIO"), "running: the speaker button hidden")
ticks(3 * 50 + 5)
assert(#played == before + 5, "finished once more")
do local stop, pause = btn("AUDIO"), btn("PAUSE")
assert(btn("REFRESH") and pause.disabled and stop.tooltip.text == "Stop sound"
  and stop.root.x == pause.root.x - 20 - 2 and stop.root.y == pause.root.y,
  "done (a wide row): Restart as ever, the speaker just left of the buttons: " .. stop.root.x .. " " .. pause.root.x) end
local stopped = btn("AUDIO")
stopped.action(); logic()
ticks(12 * 50)
assert(#played == before + 5 and stopped.root.hidden and (stopped.tooltip.hides or 0) >= 1
  and btn("REFRESH") and overlayText("DONE"),
  "silenced: no more, the button gone, the timer still done: " .. (#played - before))
-- and Restart in one click stops it too: 3 s on (its next alarm due in 2),
-- restarted: 2.5 s later, nothing (it isn't finished again yet either)
btn("REFRESH").action(); logic()
ticks(3 * 50 + 5)
assert(#played == before + 6, "and once more")
ticks(3 * 50)
btn("REFRESH").action(); logic()
ticks(125)
assert(#played == before + 6, "restarted in one click: the alarm stopped: " .. (#played - before))
PluginShutdown()

-- a narrow row: the centred countdown moves left to clear the speaker button
fresh()
PANEL:SetSize(180, PANEL.opts.height); ticks(27)
add("Narrow", 3, { repeatSound = true })
ticks(3 * 50 + 5 + 25)
do local cell, stop = cells()[1], btn("AUDIO")
local timeText ---@type table
for _, k in ipairs(cell.kids) do if k.content == "DONE" then timeText = k end end
assert(not stop.root.hidden and cell.x + timeText.x + timeText.width + 6 <= stop.root.x,
  "narrow: the countdown clear of the speaker: " .. (cell.x + timeText.x + timeText.width) .. " " .. stop.root.x)
btn("AUDIO").action(); logic(); ticks(25)
assert(timeText.x == cell.width // 2 - timeText.width // 2, "silenced: centred again: " .. timeText.x) end
-- narrow (164), Pause and Restart share one button: Restart once done
assert(btn("REFRESH") and btn("REFRESH").tooltip.text == "Restart" and not btn("PAUSE"), "narrow: the shared button restarts")
-- widened to 300 (284 inside): Pause, greyed out once done, and Restart of its own
PANEL:SetSize(300, PANEL.opts.height); ticks(27)
assert(btn("PAUSE") and btn("PAUSE").disabled and btn("REFRESH") and btn("REFRESH").tooltip.text == "Restart",
  "widened: Pause (greyed out) and Restart, two buttons")
PANEL:SetSize(180, PANEL.opts.height); ticks(27)
assert(btn("REFRESH") and not btn("PAUSE"), "narrowed again: shared again")
-- the shared button's click: Restart once done, then Pause while it runs
btn("REFRESH").action(); logic()
assert(db["persistent-timers"][1].remaining > 2.9 and btn("PAUSE") and not btn("PAUSE").disabled,
  "narrow: the shared button restarts it: " .. db["persistent-timers"][1].remaining)
btn("PAUSE").action(); logic()
assert(db["persistent-timers"][1].paused == true and btn("PLAY"), "and then pauses it")
PluginShutdown()

-- a repeating timer: Pause stays, the speaker beside it
fresh()
add("Both", 10, { repeats = true, repeatSound = true })
before = #played
ticks(10 * 50 + 5)
assert(#played == before + 1, "repeating: the alarm at the end of a round")
assert(btn("PAUSE") and btn("AUDIO"), "repeating: Pause, and the speaker beside it")
btn("AUDIO").action(); logic()
assert(not btn("AUDIO") and btn("PAUSE"), "stopped: just Pause")
ticks(8 * 50) -- past when it would have played again (5 s), before the round ends
assert(#played == before + 1, "stopped by the speaker: no more: " .. (#played - before))
PluginShutdown()

-- cards: the speaker left of the menu button, by the countdown; the card keeps its
-- width (no room kept for it), its countdown line shorter meanwhile
fresh(false, "cards")
add("C", 3, { repeatSound = true })
do local w0 = cells()[1].width
assert(w0 == 110, "no room kept for the speaker: the card as its name needs: " .. w0)
ticks(3 * 50 + 5 + 25)
local stop, menuBtn = btn("AUDIO"), btn("MENU")
local done; for _, k in ipairs(cells()[1].kids) do if k.content == "DONE" then done = k end end
assert(not stop.root.hidden and stop.root.x == menuBtn.root.x - 20 - 2 and stop.root.y == menuBtn.root.y
  and cells()[1].width == w0, "by the menu button, the card as wide as before: " .. stop.root.x .. " " .. menuBtn.root.x)
assert(done and done.width == 110 - 12 - 20 - 4 - 22, "DONE, whole, on the shorter line: " .. tostring(done and done.width))
btn("AUDIO").action(); logic()
assert(stop.root.hidden and (stop.tooltip.hides or 0) >= 1 and done.width == 110 - 12 - 20 - 4,
  "silenced: the button and its tooltip go, the line back to full") end
-- a card's main button: Restart once done
btn("REFRESH").action(); logic()
assert(db["persistent-timers"][1].remaining > 2.9 and btn("PAUSE"), "card: the main button restarts it")
PluginShutdown()
-- a repeating card's long countdown is cut to make room
db["persistent-timers"] = { { name = "R", length = 47 * 3600 + 59 * 60 + 59, remaining = 0.5, repeats = true,
  repeatSound = true, sound = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3" } }
db["persistent-timers-clock"] = {}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true, overlayLayout = "cards" }
dofile("main.lua")
layerSub({ component = comp() })
ticks(50)
do local cut; for _, k in ipairs(cells()[1].kids) do
  if type(k.content) == "string" and k.content:find("^47h.*%.%.%.$") then cut = k end end
assert(cut and btn("AUDIO"), "repeating card: its 47h countdown cut beside the speaker") end
PluginShutdown()

-- a compact cell's speaker (the game's, 505 in the mock), hidden until its alarm repeats
local function speakerOf(cell) for _, k in ipairs(cell.kids) do if k.spriteID == 505 then return k end end end
local function nameOf(cell, name) for _, k in ipairs(cell.kids) do if k.content == name then return k end end end
-- compact: while it plays, a click on the cell stops it as it opens the menu (the
-- tooltip says so), so Restart is one more click, as without the alarm
fresh(true)
add("Pill", 3, { repeatSound = true })
local cell = cells()[1]
assert(speakerOf(cell) and speakerOf(cell).hidden, "compact row: the speaker hidden while it runs")
local runningNameW = nameOf(cell, "Pill").width
before = #played
ticks(3 * 50 + 5)
assert(#played == before + 1, "compact: finished, the alarm")
ticks(25)
cell = cells()[1]
do local sp = speakerOf(cell)
local timeText ---@type table
for _, k in ipairs(cell.kids) do if k.content == "DONE" then timeText = k end end
assert(not sp.hidden and sp.width == 16 and sp.x + 16 + 4 == timeText.x and not nameOf(cell, "Pill").hidden,
  "compact row: the speaker just left of the countdown, the name still shown: " .. sp.x .. " " .. timeText.x)
assert(nameOf(cell, "Pill").width <= timeText.x - 20 - 6 and nameOf(cell, "Pill").width < runningNameW + 1,
  "the name stops short of it") end
local tip; for _, t in ipairs(TIPS) do if objs[t] and type(t.text) == "string" and t.text:find("^Pill: ") then tip = t end end
assert(tip and tip.text == "Pill: sound playing, click to stop it", "compact tooltip: " .. tostring(tip and tip.text))
MENU = nil
cell.hooks[ui.Hook.ONCLICK](); logic()
assert(MENU and objs[MENU] and MENU:find("Restart") and not MENU:find("Stop sound"),
  "the click opens the menu, the alarm already stopped")
ticks(12 * 50)
assert(#played == before + 1, "compact: stopped by the click: " .. (#played - before))
assert(speakerOf(cell).hidden, "stopped: the speaker goes")
PluginShutdown()

-- a compact card (pill): the speaker in the middle, in place of the name
fresh(true, "cards")
add("Pill", 3, { repeatSound = true })
ticks(3 * 50 + 5 + 25)
cell = cells()[1]
do local sp = speakerOf(cell)
assert(not sp.hidden and nameOf(cell, "Pill").hidden and sp.x == (cell.width - 16) // 2
  and sp.y == (cell.height - 16) // 2, "pill: the speaker in the middle, the name hidden: " .. sp.x .. "," .. sp.y)
cell.hooks[ui.Hook.ONCLICK](); logic(); ticks(25)
assert(sp.hidden and not nameOf(cell, "Pill").hidden and cell.width == cells()[1].width, "stopped: the name back, same width") end
PluginShutdown()

-- a compact cell whose menu is open: a click that stops its sound leaves the menu open
fresh(true)
add("Open", 3, { repeatSound = true })
cells()[1].hooks[ui.Hook.ONCLICK](); logic()
assert(MENU and objs[MENU], "opened while it runs")
ticks(3 * 50 + 5)
assert(objs[MENU], "still open as it finishes")
before = #played
cells()[1].hooks[ui.Hook.ONCLICK](); logic()
ticks(12 * 50)
assert(MENU and objs[MENU] and #played == before, "the click stopped the sound, the menu still open: " .. (#played - before))
PluginShutdown()

-- a repeating timer's popup: one line, however many rounds, and it still closes
fresh()
add("Fast", 3, { repeats = true, notify = true })
ticks(3 * 50 + 5)
assert(popupShows("Fast"), "the first round's popup")
ticks(3 * 50) -- the second round ends while it's up
do local n = 0; for _, k in ipairs(POPUP.content.kids) do if k.content == "Fast" then n = n + 1 end end
assert(objs[POPUP] and n == 1, "the next round adds no line: " .. n) end
ticks(2 * 50 + 10)
assert(not objs[POPUP], "closed 5 s after it opened: the next round didn't hold it up")
PluginShutdown()

-- restarting a finished timer takes its line off the popup
fresh()
add("Ping", 3, { notify = true })
ticks(3 * 50 + 5)
assert(popupShows("Ping"), "finished: on the popup")
btn("REFRESH").action(); logic()
assert(not objs[POPUP], "restarted: its line (the only one) gone, so the popup")
-- and editing one (here, renaming it) does too: editing it is seeing it
ticks(3 * 50 + 5)
assert(popupShows("Ping"), "finished again: on the popup")
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
fieldsOf(WINDOW)[1].text = "Pong"
WINDOW:find("Save").fn(); logic()
assert(not objs[POPUP] and overlayText("DONE"), "edited: the popup gone, the timer still done")
PluginShutdown()

-- the plugin window's "Stop sound and dismiss", while any sound repeats (say, the
-- overlay hidden) or a repeating timer shows ALARM
fresh()
add("Bell", 3, { repeatSound = true })
do local stop = VIEW:find("Stop sound and dismiss")
assert(stop and stop.sprite == "AUDIO" and stop.root.hidden and stop.o.absolute, "nothing playing: the title's speaker hidden")
ticks(3 * 50 + 5 + 25)
assert(not stop.root.hidden and VIEW:find("Stop sound and dismiss") == stop, "playing: shown, the window not rebuilt")
before = #played
stop.fn(); logic(); ticks(12 * 50)
assert(#played == before and stop.root.hidden and (stop.tooltip.hides or 0) >= 1 and not btn("AUDIO"),
  "stopped: no more, the speaker and its tooltip gone, the overlay's too: " .. (#played - before)) end
-- a repeating one's ALARM (no sound repeating): shown, and it dismisses that
add("Loop", 3, { repeats = true, untilDismissed = true })
ticks(3 * 50 + 5 + 25)
do local stop = VIEW:find("Stop sound and dismiss")
assert(not stop.root.hidden and overlayText("ALARM"), "ALARM: the title's speaker shown")
stop.fn(); logic(); ticks(25)
assert(stop.root.hidden and not overlayText("ALARM"), "dismissed from the plugin window") end
PluginShutdown()

-- one sound plays once a tick: B finishes in the tick A's repeat of the same sound
-- is due (A finishes in the first tick; its repeat comes 251 ticks in, as does B's end)
db["persistent-timers"] = {
  { name = "A", length = 600, remaining = 0.01, repeatSound = true, sound = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3" },
  { name = "B", length = 600, remaining = 5.01, sound = "CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3" } }
db["persistent-timers-clock"] = {}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
dofile("main.lua")
layerSub({ component = comp() })
before = #played
ticks(1)
assert(#played == before + 1, "A finished: its alarm")
ticks(249)
assert(#played == before + 1 and LIVE["persistent-timers"][2].remaining > 0, "nothing yet")
ticks(1)
assert(LIVE["persistent-timers"][2].remaining == 0 and #played == before + 2,
  "B's finish and A's repeat in one tick: one play: " .. (#played - before))
PluginShutdown()
print("OK: repeat and the repeated alarm")

-- a reload stops the repeated alarm: the sound module stays loaded across loads,
-- and main.lua clears its state at load (sound.reset), so the last load's timers
-- don't keep playing; the finished timer comes back silent
fresh()
add("Reload", 3, { repeatSound = true })
ticks(3 * 50 + 5)
before = #played
ticks(5 * 50)
assert(#played == before + 1, "repeating before the reload: " .. (#played - before))
PluginShutdown()
dofile("main.lua")
layerSub({ component = comp() })
before = #played
ticks(12 * 50)
assert(#played == before and VIEW:find("Stop sound and dismiss").root.hidden and not btn("AUDIO") and overlayText("DONE"),
  "reloaded: still done, no alarm, no Stop sound: " .. (#played - before))
PluginShutdown()
print("OK: a reload stops the repeated alarm")
