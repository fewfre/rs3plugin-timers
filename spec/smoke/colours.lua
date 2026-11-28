-- spec/smoke/colours.lua — Timers' bar colours, the buff bar, and the default colours.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- a timer's own bar colours and its buff bar entry
assert(#BUFFS == 0, "shutdown removed every buff bar entry")
db["persistent-timers"] = { { name = "Tea", length = 60, remaining = 60, buffBar = "debuff", fillColour = "zz" } }
db["persistent-timers-clock"] = {} -- saved without a time: it runs on from what's left
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
dofile("main.lua")
layerSub({ component = comp() })
local r = {} -- one local: the main chunk is near Lua's 200
r.fill = function() for _, k in ipairs(PANEL.content.kids) do if k.kids and k.kids[2] and k.kids[2].fill then return k.kids[2] end end end
assert(r.fill().rgba == 0x2F5F7FCC, "a bad saved colour: the default")
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
for _, a in ipairs(WINDOW.added) do
  if a.GetSelectedValue then r.radio = a elseif a.IsSelected and a.sel.buff ~= nil then r.box = a
  elseif a.pick and a.GetValue then r.pickers = r.pickers or {}; r.pickers[#r.pickers + 1] = a
  elseif a.label == "Default" then r.default = a end
end
assert(r.box:IsSelected("buff") and r.radio.value == "debuff" and not r.radio.root.hidden, "the saved choice")
assert(#r.pickers == 2 and r.pickers[1].value == 0x2F5F7FFF and r.pickers[2].value == 0x7A5A14FF, "pickers at the defaults")
r.pickers[1]:pick(0x112233FF); r.pickers[2]:pick(0xFFFF00FF)
assert(r.pickers[1].window and not r.pickers[1].window.dead, "a picker's window, on the plugin layer")
r.default.fn(); logic()
assert(r.pickers[1].value == 0x2F5F7FFF and r.pickers[2].value == 0x7A5A14FF, "Default puts both back")
r.pickers[1]:pick(0x112233FF); r.pickers[2]:pick(0xFFFF00FF)
r.box:click("buff")
assert(r.radio.root.hidden, "unticked: the choice hides")
r.box:click("buff")
r.radio:SetSelectedValue("buff")
for _, a in ipairs(WINDOW.added) do if a.IsSelected and a.sel.pulse ~= nil and not a:IsSelected("pulse") then a:click("pulse") end end
r.window = r.pickers[1].window
WINDOW.added[#WINDOW.added - 1].fn(); logic() -- Save
assert(r.window.dead, "closing the editor closes an open picker window")
r.saved = db["persistent-timers"][1]
assert(r.saved.fillColour == "112233" and r.saved.doneColour == "FFFF00" and r.saved.buffBar == "buff", "saved per timer")
assert(r.fill().rgba == 0x112233CC, "its own running colour")
ticks(61 * 50)
assert(#BUFFS == 1 and BUFFS[1].kind == "buff" and BUFFS[1].o.borderRgba == 0xFFFF00FF, "a buff's border: the finished colour")
-- a bright finished colour pulses darker, never brighter
r.seen = {}
for _ = 1, 100 do logic(); r.seen[r.fill().rgba] = true end
-- a yellow from FFFF00 down towards black, by at most 35%
r.n, r.darkest = 0, 0xFF
for c in pairs(r.seen) do
  r.n = r.n + 1
  assert(c >> 24 == (c >> 16) & 0xFF and c & 0xFFFF == 0x00CC, string.format("a darker yellow: %08X", c))
  r.darkest = math.min(r.darkest, c >> 24)
end
assert(r.n > 10 and r.seen[0xFFFF00CC] and r.darkest == 0xA6, string.format("pulses darker: %d shades to %02X", r.n, r.darkest))
-- the bar gone for a while: no entry, tried again later
PluginShutdown()
assert(#BUFFS == 0, "shutdown removes it")
BUFFBAR_MISSING = true
dofile("main.lua")
layerSub({ component = comp() })
ticks(50)
assert(#BUFFS == 0, "no bar: nothing added")
BUFFBAR_MISSING = false
ticks(50)
assert(#BUFFS == 0, "not retried at once")
ticks(25 * 20)
assert(#BUFFS == 1, "added once tried again")
-- "Pulse when finished": the label stays white
r.labels = {}
for _ = 1, 100 do logic(); r.labels[BUFFS[1].o.labelRgba] = true end
assert(next(r.labels) == 0xFFFFFFFF and next(r.labels, 0xFFFFFFFF) == nil, "the label stays white, as the game's")
-- and a faint wash of the finished colour behind the icon (a PrettyUI internal: its entry's background)
r.washes = {}
for _ = 1, 100 do logic(); r.washes[BUFFS[1]._bar.entriesByID[BUFFS[1]._id].background.rgba] = true end
assert(r.washes[0xFFFF0000] and r.washes[0xFFFF0040], "the background pulses, at most 0x40 opaque")
for c in pairs(r.washes) do assert(c & 0xFFFFFF00 == 0xFFFF0000 and c & 0xFF <= 0x40, string.format("%08X", c)) end
-- without that internal (a later PrettyUI): the label still pulses
BUFFS[1]._bar = nil
ticks(100)
assert(BUFFS[1].live, "no internal: no pulse, nothing breaks")
-- smaller icons (the game's buff bar settings): the label in a smaller font, added again
BUFF_SLOT = 29; ticks(25)
assert(#BUFFS == 1 and BUFFS[1].o.font == 9, "small icons: the smallest font: " .. tostring(BUFFS[1].o.font))
BUFF_SLOT = 34; ticks(25)
assert(#BUFFS == 1 and BUFFS[1].o.font == 10, "medium: bold 10: " .. tostring(BUFFS[1].o.font))
BUFF_SLOT = 38; ticks(25)
assert(#BUFFS == 1 and BUFFS[1].o.font == 11, "large: bold 11")
-- an entry PrettyUI removed by itself (its own shutdown) comes back
BUFFS[1].live = false; table.remove(BUFFS, 1)
ticks(25)
assert(#BUFFS == 1 and BUFFS[1].live, "added again")
-- the buff bar's interface unloaded (logging out, before PluginShutdown): the entry is
-- forgotten, not removed (PrettyUI's removal would touch its components: a crash)
DEAD[177] = true; ticks(25)
assert(#BUFFS == 1 and BUFFS[1].live, "unloaded: not removed")
DEAD[177] = nil; ticks(25)
assert(#BUFFS == 2, "loaded again: added again (PrettyUI drops the old one itself)")
table.remove(BUFFS, 1)
DEAD[177] = true; PluginShutdown()
assert(#BUFFS == 1 and BUFFS[1].live, "shutdown with the bar unloaded: nothing removed")
DEAD[177] = nil; table.remove(BUFFS, 1)
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(#BUFFS == 1, "after a reload, still finished: back")
-- deleted: out of the bar
btn("MENU").action(); logic()
MENU:find("Delete").fn(); logic()
CONFIRM.o.onConfirm(); logic()
ticks(25)
assert(#db["persistent-timers"] == 0 and #BUFFS == 0, "deleted: removed")
PluginShutdown()
print("OK: timer colours and buff bar")

-- the plugin window's default timer colours: for timers without their own
local r
db["persistent-timers"] = {
  { name = "Run", length = 600, remaining = 600 },
  { name = "Done", length = 60, remaining = 0, buffBar = "buff", pulse = true },
  { name = "Own", length = 600, remaining = 600, fillColour = "445566" },
}
db["persistent-timers-clock"] = {}
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
dofile("main.lua")
r = { layer = comp() }; r.layer.interfaceID = 77 -- the plugin window's interface
layerSub({ component = r.layer })
ticks(25)
r.fills = function() local out = {} for _, k in ipairs(PANEL.content.kids) do if k.kids and k.kids[2] and k.kids[2].fill then out[#out + 1] = k.kids[2].rgba end end return out end
r.pickers = {}
for _, a in ipairs(VIEW.added) do if a.pick and a.GetValue then r.pickers[#r.pickers + 1] = a elseif a.label == "Reset" then r.reset = a end end
assert(#r.pickers == 2 and r.pickers[1].value == 0x2F5F7FFF and r.pickers[2].value == 0x7A5A14FF, "the built-in defaults")
assert(r.pickers[1].o.windowParent == LAYER, "picker windows on the plugin layer, not in the plugin window")
assert(#BUFFS == 1 and BUFFS[1].o.borderRgba == 0x7A5A14FF, "the built-in amber border")
r.pickers[1]:pick(0x112233FF); logic(); logic()
assert(db["persistent-timers-settings"].defaultFillColour == "112233", "saved")
assert(r.fills()[1] == 0x112233CC and r.fills()[3] == 0x445566CC, "a timer without its own follows; its own stays")
r.pickers[2]:pick(0xFF0000FF); logic(); ticks(25)
assert(#BUFFS == 1 and BUFFS[1].o.borderRgba == 0xFF0000FF, "the buff entry follows: " .. string.format("%08X", BUFFS[1].o.borderRgba or 0))
-- a new timer's edit window starts at the defaults, and keeps none of its own
btn("PLUS").action(); logic()
local wp = {}
for _, a in ipairs(WINDOW.added) do if a.pick and a.GetValue then wp[#wp + 1] = a end end
assert(wp[1].value == 0x112233FF and wp[2].value == 0xFF0000FF, "editor at the defaults")
-- the default changed while the edit window is open: saved untouched, it still follows
r.pickers[1]:pick(0x778899FF); logic(); logic()
fieldsOf(WINDOW)[3].text = "5"
WINDOW:find("Add timer").fn(); logic()
local saved = db["persistent-timers"][4]
assert(saved and saved.fillColour == nil and saved.doneColour == nil, "the defaults stored as none, even changed meanwhile")
-- picking the built-in colour stores none
r.pickers[1]:pick(0x2F5F7FFF); logic(); logic()
assert(db["persistent-timers-settings"].defaultFillColour == nil and r.fills()[1] == 0x2F5F7FCC, "the built-in: none")
-- Reset: both back, in one save
r.pickers[1]:pick(0x111111FF); logic(); logic()
r.pickers[1]:Close()
r.n = writes
r.reset.fn(); logic(); logic()
assert(db["persistent-timers-settings"].defaultDoneColour == nil and db["persistent-timers-settings"].defaultFillColour == nil
  and r.pickers[2].value == 0x7A5A14FF, "Reset puts back the blue and amber")
assert(writes - r.n == 1, "one save for both: " .. (writes - r.n))
-- a picker window open when the client closes the plugin window: closed with it
r.pickers[1]:pick(0x334455FF); logic()
r.win = r.pickers[1].window
assert(r.win and not r.win.dead, "picker window open")
DEAD[77] = true; logic()
assert(r.win.dead, "closed with the plugin window, on the next tick")
DEAD[77] = nil
-- loaded again: kept
PluginShutdown()
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
assert(r.fills()[1] == 0x334455CC, "kept across a reload")
PluginShutdown()
print("OK: default timer colours")
