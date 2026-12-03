-- spec/smoke/timer_kinds.lua — The logout and XP timers.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- "Add logout timer": a timer that starts over on any activity, finishing a minute
-- before the game's idle logout (its length from LOGOUT_TIMER_MINUTES)
local r = { sub = "persistent-timers-activity" }
db["persistent-timers"] = { { name = "Other", length = 600, remaining = 600 } }
db["persistent-timers-clock"] = {}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
---@diagnostic disable-next-line: missing-fields
var.VarPlayer.LOGOUT_TIMER_MINUTES = { value = 15 }
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(PROBE_SUBS.KeyDown[r.sub] == nil, "no logout timer: not listening for activity")
-- it's behind the arrow after "Add timer"
r.arrow = function() for _, a in ipairs(VIEW.added) do if a.label == id.Sprite.AIF_DROP_DOWN_ARROW then return a end end end
-- the caret: the button's icon, flipped when open
r.caret = function() return r.arrow().content.isFlippedVertical == true end
assert(VIEW:find("Add logout timer") == nil and r.arrow() and r.arrow().o.inline and not r.arrow().o.active
  and r.arrow().o.tooltip == nil, "hidden behind a caret button, not pressed, no tooltip")
assert(r.caret() == false, "the caret points down")
r.arrow().fn(); logic()
assert(VIEW:find("Add logout timer") and r.arrow().o.active and r.caret() == true, "the caret shows it, pressed, pointing up")
r.arrow().fn(); logic()
assert(VIEW:find("Add logout timer") == nil, "and hides it again")
r.arrow().fn(); logic()
VIEW:find("Add logout timer").fn(); logic()
assert(VIEW:find("Add logout timer") and r.caret() == true, "picked: still open, as a collapsible section is")
-- it opens in the add window, filled in; added only on "Add timer"
assert(WINDOW and objs[WINDOW] and WINDOW.opts.title == "ADD TIMER" and WINDOW:find("Add timer"), "the add window opens")
assert(fieldsOf(WINDOW)[1]:GetText() == "AFK logout" and fieldsOf(WINDOW)[3]:GetText() == "14", "filled in: AFK logout, 14 minutes")
assert(#db["persistent-timers"] == 1, "nothing added yet")
WINDOW:find("Cancel").fn(); logic()
assert(#db["persistent-timers"] == 1 and #PANEL.content.kids > 0, "Cancel: nothing added")
VIEW:find("Add logout timer").fn(); logic()
r.note = false
for _, a in ipairs(WINDOW.added) do if type(a.content) == "string" and a.content:find("Starts over whenever") and a.content:find("Yours is currently 15 minutes.", 1, true) then r.note = true end end
assert(r.note, "the edit window says what it does")
-- no Repeat for it (activity restarts it already); its alarm can still repeat
r.repeatBox, r.soundBox = false, false
for _, a in ipairs(WINDOW.added) do if a.IsSelected and a.choices[1].value == "repeats" then r.repeatBox = true end
  if a.IsSelected and a.choices[1].value == "repeatSound" then r.soundBox = true end end
assert(not r.repeatBox and r.soundBox, "logout timer: no Repeat checkbox, but the repeated alarm")
-- the player turns its popup on
for _, a in ipairs(WINDOW.added) do if a.IsSelected and a.choices[1].value == "notify" then a:click("notify") end end
WINDOW:find("Add timer").fn(); logic()
r.t = db["persistent-timers"][2]
assert(r.t and r.t.kind == "logout" and r.t.length == 14 * 60 and r.t.notify == true, "added: a logout timer, 14 minutes, its popup on")
assert(PROBE_SUBS.KeyDown[r.sub] and PROBE_SUBS.MiniMenuEntrySelected[r.sub], "listening")
ticks(60 * 50)
-- a key press, a click (menu action) or the mouse moving: back to the full length
r.row = function(name) for _, k in ipairs(PANEL.content.kids) do if k.kids then for _, c in ipairs(k.kids) do if c.content == name then return k end end end end end
PROBE_SUBS.KeyDown[r.sub]({ gameKey = 1 }); logic()
ticks(50) -- the next beat: running timers' countdowns change once a second
r.time = function() local row = r.row("AFK logout"); for _, c in ipairs(row.kids) do if type(c.content) == "string" and c.content:find("%d:%d") then return c.content end end end
assert(r.time() == "14:00" or r.time() == "13:59", "a key press: starts over: " .. tostring(r.time()))
ticks(60 * 50)
PROBE_SUBS.MiniMenuEntrySelected[r.sub]({ entry = {} }); logic(); ticks(50)
assert(r.time() == "14:00" or r.time() == "13:59", "a click: starts over: " .. tostring(r.time()))
ticks(60 * 50)
MOUSE.x = MOUSE.x + 3; logic(); ticks(50)
assert(r.time() == "14:00" or r.time() == "13:59", "the mouse moving: starts over: " .. tostring(r.time()))
-- left alone it finishes, with its popup; activity then starts it over at once
ticks(14 * 60 * 50 + 50)
assert(r.row("AFK logout") and POPUP and objs[POPUP] and popupShows("AFK logout"), "finished: popup")
MOUSE.x = MOUSE.x + 3; logic()
assert(r.time() == "14:00" or r.time() == "13:59", "finished, then activity: starts over at once: " .. tostring(r.time()))
assert(not (POPUP and objs[POPUP]), "and its popup closes")
-- sharing the popup with another line: only its own line goes (matched by timer),
-- and the popup then closes on time even if the pointer was over it
ticks(14 * 60 * 50 + 50)
VIEW:find("Show test popup").fn(); logic()
assert(popupShows("AFK logout") and popupShows("Test: drag the title bar to move it"), "two lines")
POPUP.root.hooks[ui.Hook.ONMOUSEOVER]()
MOUSE.x = MOUSE.x + 3; logic()
assert(POPUP and objs[POPUP] and not popupShows("AFK logout") and popupShows("Test: drag the title bar to move it"),
  "activity: its line goes, the other stays")
ticks(6 * 50)
assert(not (POPUP and objs[POPUP]), "closes on time after the rebuild (not held as hovered)")
-- saved and loaded again: it starts over (logging in resets the game's idle timer)
ticks(5 * 60 * 50)
PluginShutdown()
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(r.time() == "14:00" or r.time() == "13:59", "after a reload: the full length, not waiting: " .. tostring(r.time()))
-- the clock then says minutes went by untracked (other timers catch up on that):
-- the logout timer, counting from login, doesn't
-- (the first reading past the save makes the time known; the next is the catch-up)
setMinute(var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value + 40); ticks(25)
setMinute(var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value + 3); ticks(25)
assert(r.time() == "13:59" or r.time() == "13:58", "a catch-up skips the logout timer: " .. tostring(r.time()))
-- the game's length unreadable: the shortest, 5 minutes (a 4-minute timer)
---@diagnostic disable-next-line: missing-fields
var.VarPlayer.LOGOUT_TIMER_MINUTES = { value = 0 }
assert(VIEW:find("Add logout timer") == nil, "a fresh plugin window: hidden")
r.arrow().fn(); logic()
VIEW:find("Add logout timer").fn(); logic()
r.note = false
for _, a in ipairs(WINDOW.added) do if type(a.content) == "string" and a.content:find("couldn't be read", 1, true) then r.note = true end end
assert(r.note, "unknown length: the note says so")
WINDOW:find("Add timer").fn(); logic()
assert(db["persistent-timers"][3].length == 4 * 60, "unknown length: 4 minutes")
PluginShutdown()
assert(next(PROBE_SUBS.KeyDown) == nil and next(PROBE_SUBS.MiniMenuEntrySelected) == nil, "shutdown: not listening")
var.VarPlayer.LOGOUT_TIMER_MINUTES = nil
print("OK: logout timer")

-- "Add XP timer": a timer that starts over on every XP gain
local r = { sub = "persistent-timers-xp" }
-- with a logout timer too, so activity is being watched and can be shown to leave it alone
db["persistent-timers"] = { { name = "Other", length = 600, remaining = 600 },
  { name = "AFK logout", length = 840, remaining = 840, kind = "logout" } }
db["persistent-timers-clock"] = {}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(PROBE_SUBS.SkillTransmit[r.sub] == nil, "no XP timer: not listening for XP")
r.arrow = function() for _, a in ipairs(VIEW.added) do if a.label == id.Sprite.AIF_DROP_DOWN_ARROW then return a end end end
assert(VIEW:find("Add XP timer") == nil, "hidden behind the caret button")
r.arrow().fn(); logic()
VIEW:find("Add XP timer").fn(); logic()
assert(VIEW:find("Add XP timer"), "picked: still open")
assert(WINDOW and objs[WINDOW] and WINDOW.opts.title == "ADD TIMER", "the add window opens")
assert(fieldsOf(WINDOW)[1]:GetText() == "No XP" and fieldsOf(WINDOW)[3]:GetText() == ""
  and fieldsOf(WINDOW)[4]:GetText() == "30", "filled in: No XP, 30 seconds: " .. fieldsOf(WINDOW)[3]:GetText() .. ":" .. fieldsOf(WINDOW)[4]:GetText())
-- made 2 minutes for the checks below
fieldsOf(WINDOW)[3].text = "2"; fieldsOf(WINDOW)[4].text = ""
r.note = false
for _, a in ipairs(WINDOW.added) do if type(a.content) == "string" and a.content:find("gain XP in the skill below", 1, true) then r.note = true end end
assert(r.note, "the edit window says what it does")
r.skillCombo = function() for _, a in ipairs(WINDOW.added) do if a.GetSelectedID and a.o.entries[1].label == "Any skill" then return a end end end
assert(r.skillCombo() and r.skillCombo():GetSelectedID() == 0 and #r.skillCombo().o.entries == 30,
  "a skill list: Any skill (picked) and the 29 skills")
-- picked before adding: kept (Attack, which the XP below is in)
for _, e in ipairs(r.skillCombo().o.entries) do if e.label == "Attack" then r.skillCombo():pick(e.id) end end
WINDOW:find("Add timer").fn(); logic()
r.t = db["persistent-timers"][3]
assert(r.t and r.t.kind == "xp" and r.t.length == 120 and r.t.xpSkill == "ATTACK",
  "added: an XP timer for Attack, 2 minutes")
assert(PROBE_SUBS.SkillTransmit[r.sub] and PROBE_SUBS.KeyDown["persistent-timers-activity"],
  "listening for XP, and for activity (the logout timer)")
r.row = function(name) for _, k in ipairs(PANEL.content.kids) do if k.kids then for _, c in ipairs(k.kids) do if c.content == name then return k end end end end end
r.time = function() local row = r.row("No XP"); for _, c in ipairs(row.kids) do if type(c.content) == "string" and c.content:find("%d:%d") then return c.content end end end
ticks(60 * 50)
-- activity alone, or a skill change without an XP gain (a boost), doesn't restart it
MOUSE.x = MOUSE.x + 3; logic()
PROBE_SUBS.SkillTransmit[r.sub]({ skill = 0, oldXP = 500, newXP = 500, oldGameplayLevel = 10, newGameplayLevel = 12 }); logic()
ticks(50)
assert(r.time() == "01:00" or r.time() == "00:59", "no XP gained: keeps counting: " .. tostring(r.time()))
PROBE_SUBS.SkillTransmit[r.sub]({ skill = 0, oldXP = 500, newXP = 525, oldGameplayLevel = 10, newGameplayLevel = 10 }); logic()
ticks(50)
assert(r.time() == "02:00" or r.time() == "01:59", "XP gained: starts over: " .. tostring(r.time()))
-- left alone it finishes; XP then starts it over at once
ticks(2 * 60 * 50 + 50)
r.texts = function() local out = {}; for _, c in ipairs(r.row("No XP").kids) do if type(c.content) == "string" then out[#out + 1] = c.content end end; return table.concat(out, "|") end
assert(r.texts():find("DONE", 1, true), "finished: " .. r.texts())
PROBE_SUBS.SkillTransmit[r.sub]({ skill = 0, oldXP = 525, newXP = 550, oldGameplayLevel = 10, newGameplayLevel = 10 }); logic()
assert(r.time() == "02:00" or r.time() == "01:59", "finished, then XP: starts over at once: " .. tostring(r.time()))
-- saved and loaded again: still an XP timer, starting over
ticks(60 * 50)
PluginShutdown()
assert(next(PROBE_SUBS.SkillTransmit) == nil, "shutdown: not listening")
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(PROBE_SUBS.SkillTransmit[r.sub], "after a reload: listening again")
assert(r.time() == "02:00" or r.time() == "01:59", "after a reload: the full length: " .. tostring(r.time()))
PluginShutdown()
print("OK: XP timer")

-- an XP timer for one skill: XP in another (combat) doesn't restart it, its own does
db["persistent-timers"] = { { name = "Fletch", length = 120, remaining = 120, kind = "xp", xpSkill = "FLETCHING" } }
db["persistent-timers-clock"] = {}
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
r.fletchTime = function() local row = r.row("Fletch"); for _, c in ipairs(row.kids) do if type(c.content) == "string" and c.content:find("%d:%d") then return c.content end end end
ticks(30 * 50)
PROBE_SUBS.SkillTransmit[r.sub]({ skill = 0, oldXP = 500, newXP = 600, oldGameplayLevel = 10, newGameplayLevel = 10 }); logic()
ticks(25)
assert(tostring(r.fletchTime()):find("^01:2"), "Attack XP: keeps counting: " .. tostring(r.fletchTime()))
PROBE_SUBS.SkillTransmit[r.sub]({ skill = 9, oldXP = 500, newXP = 510, oldGameplayLevel = 10, newGameplayLevel = 10 }); logic()
ticks(50)
assert(r.fletchTime() == "02:00" or r.fletchTime() == "01:59", "Fletching XP: starts over: " .. tostring(r.fletchTime()))
-- the edit window shows it picked; saving starts it over; switched to Any skill,
-- Attack XP restarts it too
ticks(30 * 50)
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
r.fletching = 0; for i, e in ipairs(r.skillCombo().o.entries) do if e.label == "Fletching" then r.fletching = e.id end end
assert(r.fletching > 0 and r.skillCombo():GetSelectedID() == r.fletching, "the edit window has Fletching picked")
r.rows = r.skillCombo().dropdown
r.agility = r.skillCombo().o.entries[2] -- Agility: no sprite of that name in the mock
assert(r.rows.entriesByID[r.fletching].icon == 6904 and r.rows.entriesByID[0].icon == nil
  and r.agility.label == "Agility" and r.rows.entriesByID[r.agility.id].icon == nil and r.rows.rebuilds == 1,
  "skill icons on the list's rows (none for Any skill, or a name the client lacks), in one rebuild")
-- typing filters in one rebuild; a click elsewhere in the window closes it
r.skillCombo():_Filter("fle")
assert(r.rows.rebuilds == 2 and r.rows.entriesByID[r.fletching].visible and not r.rows.entriesByID[r.agility.id].visible,
  "skill filter: one rebuild, Fletching shown, Agility hidden")
r.skillCombo():_Filter("")
-- one letter typed, then deleted: the whole list again (PrettyUI's queued "" from
-- opening, whose event never came, would skip the empty field)
r.skillCombo():_Open()
r.skillCombo():typeText("f"); r.skillCombo():typeText("")
r.shown = 0; for _, e in pairs(r.rows.entriesByID) do if e.visible then r.shown = r.shown + 1 end end
assert(r.shown == 30, "typed and deleted: the whole list: " .. r.shown)
r.skillCombo():_Close()
r.skillCombo():_Open()
r.catcher = nil
for _, k in ipairs(WINDOW.root.kids) do if k.hooks and k.hooks[ui.Hook.ONCLICK] and not k.hidden and not k.dead then r.catcher = k end end
assert(r.skillCombo().open and r.catcher, "skill list open: a click catcher shown")
r.catcher.hooks[ui.Hook.ONCLICK]()
assert(not r.skillCombo().open and r.catcher.hidden, "a click elsewhere closes the skill list")
assert(tostring(r.fletchTime()):find("^01:"), "before saving: 01:xx: " .. tostring(r.fletchTime()))
r.skillCombo():pick(0); logic()
WINDOW:find("Save").fn(); logic()
assert(db["persistent-timers"][1].xpSkill == nil, "saved for any skill")
assert(r.fletchTime() == "02:00", "saved: starts over: " .. tostring(r.fletchTime()))
ticks(30 * 50)
PROBE_SUBS.SkillTransmit[r.sub]({ skill = 0, oldXP = 600, newXP = 700, oldGameplayLevel = 10, newGameplayLevel = 10 }); logic()
ticks(50)
assert(r.fletchTime() == "02:00" or r.fletchTime() == "01:59", "any skill: Attack XP starts it over: " .. tostring(r.fletchTime()))
PluginShutdown()
print("OK: XP timer for one skill")
