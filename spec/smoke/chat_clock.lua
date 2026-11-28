-- spec/smoke/chat_clock.lua — The exact catch-up from the plugin's chat line, and readings in the save's own minute.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- The chat fallback is DORMANT (plugin.json doesn't offer chatAccess): these checks
-- run it as if offered, so the notice suggests allowing chat. Off again at the end.
local ChatClockModule = require("src/monitors/chat_clock")
ChatClockModule.OFFERED = true

-- a popup with alarm None is silent: the popup plays no sound of its own
db["persistent-timers"] = { { name = "hush", length = 600, remaining = 1, sound = "", notify = true } }
db["persistent-timers-clock"] = { wall = M0 * 60 }
setMinute(M0 + 1) -- a minute on (one in the save's own minute would wait for a change)
dofile("main.lua")
local before = #played
ticks(2 * 50)
assert(popupShows("hush") and #played == before, "popup shown, nothing played: " .. (#played - before))
PluginShutdown()

-- with chat access: the exact time from the plugin's own chat line, even with the
-- game clock hidden (its value stale: a minute that ended before the save)
CHAT_OK = true
db["persistent-timers"] = {
  { name = "a", length = 3600, remaining = 1000 },
  { name = "b", length = 600, remaining = 100 },
  { name = "c", length = 600, remaining = 300, paused = true },
  { name = "d", length = 600, remaining = 200, repeats = true }, -- finished while away, into its next round
}
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
setMinute(M0 - 1) -- stale: the clock is hidden
CHAT_TS = M0 * 60 + 20 + 615 -- 10m 15s after the save
local logBefore = #CHATLOG
dofile("main.lua")
assert(#CHATLOG == logBefore, "nothing in chat until the next update")
assert(overlayText("Checking the time...") and overlayText("WAITING"), "waiting for the chat line's time")
logic()
assert(#CHATLOG == logBefore + 1, "one chat line")
assert(CHATLOG[#CHATLOG] == "[Persistent Timers] Away 10m 15s: 3 timers counted down, 2 finished.",
  "the line is rewritten into a summary: " .. CHATLOG[#CHATLOG])
local live = LIVE["persistent-timers"]
assert(math.abs(live[1].remaining - (1000 - 615 - 0.02)) < 1e-3, "exact catch-up (then one tick): " .. live[1].remaining)
assert(not overlayText("Checking the time...") and not overlayText("WAITING"), "the notice goes once the time is known")
assert(live[2].remaining == 0 and live[3].remaining == 300, "finished one; paused one untouched")
assert(math.abs(tonumber(db["persistent-timers-clock"].wall) - CHAT_TS) < 0.05, "saved at the exact time")
ticks(80 * 50)
local warned = false
for _, k in ipairs(PANEL.content.kids) do if type(k.content) == "string" and k.content:find("Game clock hidden") then warned = true end end
assert(not warned, "no 'game clock hidden' warning when chat gives the time")
PluginShutdown()
assert(next(chatSubs) == nil, "chat subscription removed on shutdown")

-- nothing running at load: no chat line
db["persistent-timers"] = { { name = "p", length = 600, remaining = 300, paused = true } }
logBefore = #CHATLOG
dofile("main.lua"); logic(); logic()
assert(#CHATLOG == logBefore, "no chat line when there's nothing to catch up")
PluginShutdown()

-- an unusable timestamp: say so, and wait for the game clock (hidden: the time is unknown)
db["persistent-timers"] = { { name = "a", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
CHAT_TS = 0
dofile("main.lua"); logic()
assert(CHATLOG[#CHATLOG]:find("Couldn't read the time"), "fallback line: " .. CHATLOG[#CHATLOG])
ticks(2)
assert(overlayText("WAITING") and overlayText("Time unknown: show the game clock"), "no catch-up from a bad timestamp: time unknown")
local waitingPause; for _, b in ipairs(buttons) do if objs[b] and b.sprite == "PAUSE" then waitingPause = b end end
assert(waitingPause and waitingPause.disabled, "a waiting timer's pause is greyed out")
-- the game clock shown again: it moves on, and the timer settles from its end time
setMinute(M0 + 5); ticks(25)
assert(overlayText("12:00") and not overlayText("Time unknown: show the game clock"),
  "settled once the clock changes: 1000 + 20 - 300 s left")
local settledPause; for _, b in ipairs(buttons) do if objs[b] and b.sprite == "PAUSE" then settledPause = b end end
assert(settledPause and not settledPause.disabled, "its pause works again once settled")
PluginShutdown()
-- dev plugin: the plugin window's "Chat access" checkbox (on by default) grants
-- chatAccess at every load (ppr, then ppe), since prl clears it; unticked, it's
-- revoked (ppd) and stays off, and the plugin falls back to the game clock
CHAT_OK = false
Plugin.RemoteID = -7
local consoleCalls = {}
ExecuteConsoleCommand = function(cmd)
  consoleCalls[#consoleCalls + 1] = cmd
  if cmd == "ppe persistent-timers chatAccess" then CHAT_OK = true end
  if cmd == "ppd persistent-timers chatAccess" then CHAT_OK = false end
end
local function chatToggle()
  for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.chat ~= nil then return a end end
end
local function waitingLoad()
  db["persistent-timers"] = { { name = "a", length = 3600, remaining = 1000 } }
  db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
  setMinute(M0 - 1) -- the clock hidden (stale: a minute before the save)
  dofile("main.lua")
  layerSub({ component = comp() }) -- the plugin window
end
db["persistent-timers-dev-chat-access"] = nil
CHAT_TS = M0 * 60 + 20 + 100
logBefore = #CHATLOG
-- the developer console (dev.log): chat access is logged at load and when it changes
local devLog = {}
log = function(m) devLog[#devLog + 1] = m end
local function logged(text) for _, m in ipairs(devLog) do if m == text then return true end end return false end
waitingLoad(); logic()
assert(logged("chat access: granted"), "the console says it's granted")
assert(#consoleCalls == 2 and consoleCalls[1] == "ppr persistent-timers" and consoleCalls[2] == "ppe persistent-timers chatAccess",
  "dev grant at load: request, then enable")
assert(#CHATLOG == logBefore + 1, "granted at load, so the chat line goes out the same load")
assert(chatToggle() and chatToggle():IsSelected("chat"), "the checkbox shows it on")
PluginShutdown()
CHAT_OK = false -- prl cleared it
waitingLoad(); logic()
assert(#consoleCalls == 4 and CHAT_OK, "granted again at the next load")
-- unticked: revoked, and stays off at the next load
chatToggle():click("chat"); logic()
assert(consoleCalls[#consoleCalls] == "ppd persistent-timers chatAccess" and not CHAT_OK, "unticked: revoked")
assert(devLog[#devLog] == "chat access: not granted", "...and the console says so: " .. tostring(devLog[#devLog]))
PluginShutdown()
local callsBefore = #consoleCalls
logBefore = #CHATLOG
waitingLoad(); logic()
assert(#consoleCalls == callsBefore, "off: nothing to revoke, nothing granted")
assert(not chatToggle():IsSelected("chat"), "the checkbox shows it off")
assert(#CHATLOG == logBefore, "without chat access: no chat line")
local NO_CHAT = "Time unknown: show clock / allow chat"
assert(overlayText("WAITING") and overlayText(NO_CHAT),
  "and no chat catch-up: the time is unknown at once (the clock's reading is before the save), and chat access is suggested")
-- restarted, it counts from now: nothing waits any more, so the notice goes
btn("MENU").action(); logic()
MENU:find("Restart").fn(); logic(); ticks(2)
assert(not overlayText("WAITING") and not overlayText(NO_CHAT),
  "the notice goes once nothing waits for the time")
PluginShutdown()
-- ticked while timers wait: granted, and the chat line goes out at the next refresh
logBefore = #CHATLOG
waitingLoad(); ticks(60)
assert(#CHATLOG == logBefore and overlayText(NO_CHAT), "off: waiting")
chatToggle():click("chat"); ticks(25)
assert(CHAT_OK and #CHATLOG == logBefore + 1, "ticked: granted, and the chat line went out")
ticks(2)
assert(not overlayText("WAITING"), "settled from it")
PluginShutdown()
db["persistent-timers-dev-chat-access"] = nil

Plugin.RemoteID = nil
ExecuteConsoleCommand = nil
log = nil
CHAT_OK = false
print("OK: exact catch-up from a chat line")

-- chat access granted while timers wait (the clock hidden): the chat line goes out
-- then, and its time settles them
db["persistent-timers"] = { { name = "a", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
setMinute(M0 - 1) -- hidden
-- loaded 100 s after the save; the line is posted at tick 75 (1.5 s later)
CHAT_TS = M0 * 60 + 20 + 100 + 1.5
logBefore = #CHATLOG
dofile("main.lua"); ticks(60)
assert(#CHATLOG == logBefore and overlayText("Time unknown: show clock / allow chat"), "no chat access: waiting, suggests it")
CHAT_OK = true; ticks(25)
assert(#CHATLOG == logBefore + 1 and CHATLOG[#CHATLOG] == "[Persistent Timers] Away 1m 40s: 1 timer counted down.",
  "granted: the chat line goes out at the next refresh, away counted to the load: " .. tostring(CHATLOG[#CHATLOG]))
ticks(2)
assert(not overlayText("WAITING") and math.abs(L()[1].remaining - (900 - 1.5 - 12 * 0.02)) < 1e-3, "settled from it (then 12 ticks): " .. L()[1].remaining)
ticks(25)
assert(#CHATLOG == logBefore + 1, "once a load")
PluginShutdown()
CHAT_OK = false
print("OK: chat access granted while waiting")

-- a timer restarted while waiting no longer counts the time away: the line leaves it out
CHAT_OK = false
db["persistent-timers"] = {
  { name = "a", length = 3600, remaining = 1000 },
  { name = "b", length = 600, remaining = 500 },
}
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
setMinute(M0 - 1) -- hidden
CHAT_TS = M0 * 60 + 20 + 100 + 1.5
logBefore = #CHATLOG
dofile("main.lua"); ticks(10)
btn("MENU", 2).action(); logic()
MENU:find("Restart").fn(); logic()
ticks(50 - 12)
CHAT_OK = true; ticks(26) -- posted at the refresh (tick 75), back the tick after
assert(#CHATLOG == logBefore + 1, "the chat line went out")
assert(CHATLOG[#CHATLOG] == "[Persistent Timers] Away 1m 40s: 1 timer counted down.",
  "the restarted one left out: " .. tostring(CHATLOG[#CHATLOG]))
PluginShutdown()
CHAT_OK = false
print("OK: a restarted timer isn't in the chat summary")

-- reloaded in the save's own minute, no chat: that reading might be kept from a clock
-- hidden then, so the timers wait ("checking") until the minute changes
db["persistent-timers"] = { { name = "q", length = 600, remaining = 300 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
setMinute(M0)
dofile("main.lua")
layerSub({ component = comp() }) -- the plugin window
ticks(60 * 50)
assert(overlayText("WAITING") and overlayText("Checking the time..."), "same minute as the save: still checking")
local function summary() for _, a in ipairs(VIEW.added) do if type(a.content) == "string" and a.content:find("finished%.$") then return a.content end end end
assert(summary() == "1 timer: 0 running, 1 waiting, 0 finished.", "the plugin window counts it as waiting: " .. tostring(summary()))
ticks(6 * 50)
assert(overlayText("Time unknown: show clock / allow chat"), "no change after a minute: unknown (no chat access)")
setMinute(M0 + 1); ticks(25)
assert(overlayText("03:54") and not overlayText("WAITING"), "settled: the save plus the 66 s of ticks is past the minute's start: 300 - 66 s left")
assert(summary() == "1 timer: 1 running, 0 finished.", "running once settled: " .. tostring(summary()))
PluginShutdown()
print("OK: a reading in the save's own minute waits")

ChatClockModule.OFFERED = false
-- not offered (as released): the time unknown without suggesting chat
db["persistent-timers"] = { { name = "a", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
setMinute(M0 - 1) -- hidden
dofile("main.lua"); ticks(60)
assert(overlayText("WAITING") and overlayText("Time unknown: show the game clock")
  and not overlayText("Time unknown: show clock / allow chat"), "chat not offered: not suggested")
PluginShutdown()
print("OK: chat not suggested while plugin.json doesn't offer it")
