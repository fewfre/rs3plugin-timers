-- spec/smoke/missing_alarms.lua — Alarms the plugin or the game no longer has.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- missing alarms: one no longer in the list, one the game no longer has. Both play
-- the fallback (once, shared with a None timer's popup), and the editor says so
REMOVED_SOUNDS.LEVEL_UP_SPARKLE = true
db["persistent-timers"] = {
  { name = "gone", length = 600, remaining = 600, sound = "DOG_BARK_1", notify = true },
  { name = "removed", length = 600, remaining = 600, sound = "LEVEL_UP_SPARKLE" },
  { name = "quiet", length = 600, remaining = 600, sound = "", notify = true },
}
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 1) -- a minute on (one in the save's own minute would wait for a change)
dofile("main.lua")
local Sound2 = require("src/sound/controller")
assert(Sound2.isMissing("DOG_BARK_1") and Sound2.isMissing("LEVEL_UP_SPARKLE") and not Sound2.isMissing(""), "missing: not listed, or not in the game")
for _, e in ipairs(Sound2.comboEntries("")) do assert(e.label ~= "Level up sparkle", "a sound the game dropped isn't offered") end
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
local mcombo; for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then mcombo = a end end
assert(mcombo.o.entries[1].label == "Missing: DOG_BARK_1" and mcombo.o.entries[1].order == 0, "a Missing entry first: " .. mcombo.o.entries[1].label)
assert(mcombo:GetSelectedID() == Sound2.MISSING_ID, "and selected")
local note; for _, a in ipairs(WINDOW.added) do if type(a.content) == "string" and a.content:find("no longer available") then note = a end end
assert(note and note.content:find("Achievement", 1, true), "the editor says it's missing and what plays instead: " .. tostring(note and note.content))
for _, i in ipairs(INSTANCES) do i.playing = false end
mcombo:pick(Sound2.MISSING_ID); logic()
assert(playingNames() == "#11", "previewing the Missing entry plays the fallback (Achievement): " .. playingNames())
for _, i in ipairs(INSTANCES) do i.playing = false end
WINDOW:find("Save").fn(); logic()
assert(L()[1].sound == "DOG_BARK_1", "saving without a new pick keeps the key")
local before = #played
ticks(600 * 50 + 30)
-- the two missing alarms share the fallback; None's popup makes no sound of its own
assert(#played == before + 1 and played[#played] == "#11", "all three finish: the fallback plays once: " .. (#played - before))
-- the fallback the game no longer has is skipped for the next; with none left, nothing plays
REMOVED_SOUNDS.CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3 = true
assert(Sound2.alarmID("DOG_BARK_1") == 99 and Sound2.fallbackLabel() == "Info popup (Archaeology)", "next fallback: Info popup")
REMOVED_SOUNDS.ARCH_INFO_POPUP = true; REMOVED_SOUNDS.MTX91_CHALLENGE_GEMS_WIN = true
assert(Sound2.alarmID("DOG_BARK_1") == nil and Sound2.fallbackLabel() == nil, "no fallback left: silent")
REMOVED_SOUNDS.CHEEVO_ACHIEVEMENT_COMPLETE_SOUND_V3 = nil; REMOVED_SOUNDS.ARCH_INFO_POPUP = nil; REMOVED_SOUNDS.MTX91_CHALLENGE_GEMS_WIN = nil
-- picking a real sound replaces it; the Missing entry is gone next time
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then mcombo = a end end
mcombo:pick(2); logic()
WINDOW:find("Save").fn(); logic()
assert(L()[1].sound == Sound2.keyForIndex(2), "replaced")
btn("MENU").action(); logic()
MENU:find("Edit").fn(); logic()
for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then mcombo = a end end
assert(mcombo.o.entries[1].label == "None" and mcombo:GetSelectedID() == 2, "no Missing entry once replaced")
WINDOW:find("Cancel").fn(); logic()
-- a placeholder number for an unknown name (if the client answers with -1) is missing too
SOUND_OVERRIDES.CHURCH_BELL = -1
assert(Sound2.isMissing("CHURCH_BELL") and Sound2.alarmID("CHURCH_BELL") == 11, "-1 is not a sound")
SOUND_OVERRIDES.CHURCH_BELL = nil
-- dev plugins get a test entry the game doesn't have, listed anyway, to try this in the client
local testKey = Sound2.SOUNDS[#Sound2.SOUNDS].key
local function listed() for _, e in ipairs(Sound2.comboEntries("")) do if e.label:find("^Test: missing") then return true end end end
assert(not listed(), "no test entry when published")
Plugin.RemoteID = -5
assert(listed() and Sound2.isMissing(testKey), "dev plugin: the test entry, a missing sound")
Plugin.RemoteID = nil
PluginShutdown()
REMOVED_SOUNDS.LEVEL_UP_SPARKLE = nil
print("OK: missing alarms")
