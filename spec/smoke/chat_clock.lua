-- spec/smoke/chat_clock.lua — The exact catch-up from the plugin's chat line, and readings in the save's own minute.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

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
-- dev plugin: chatAccess is self-granted once (ppr, then ppe); turned off later
-- (ppd), it stays off, and the plugin falls back to the game clock with no line
CHAT_OK = false
Plugin.RemoteID = -7
local consoleCalls = {}
ExecuteConsoleCommand = function(cmd)
  consoleCalls[#consoleCalls + 1] = cmd
  if cmd == "ppe persistent-timers chatAccess" then CHAT_OK = true end
end
db["persistent-timers-dev-chat-grant"] = nil
db["persistent-timers"] = { { name = "a", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
CHAT_TS = M0 * 60 + 20 + 100
logBefore = #CHATLOG
dofile("main.lua"); logic()
assert(#consoleCalls == 2 and consoleCalls[1] == "ppr persistent-timers" and consoleCalls[2] == "ppe persistent-timers chatAccess",
  "dev self-grant: request, then enable")
assert(#CHATLOG == logBefore + 1, "granted at load, so the chat line goes out the same load")
PluginShutdown()
CHAT_OK = false -- the developer ran ppd persistent-timers chatAccess
db["persistent-timers"] = { { name = "a", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 20) }
setMinute(M0 - 1) -- the clock hidden (stale: a minute before the save)
logBefore = #CHATLOG
dofile("main.lua"); logic()
assert(#consoleCalls == 2, "not granted again: ppd sticks")
assert(#CHATLOG == logBefore, "without chat access: no chat line")
assert(overlayText("WAITING") and overlayText("Time unknown: show the game clock"),
  "and no chat catch-up: the time is unknown at once (the clock's reading is before the save)")
-- restarted, it counts from now: nothing waits any more, so the notice goes
btn("MENU").action(); logic()
MENU:find("Restart").fn(); logic(); ticks(2)
assert(not overlayText("WAITING") and not overlayText("Time unknown: show the game clock"),
  "the notice goes once nothing waits for the time")
PluginShutdown()

Plugin.RemoteID = nil
ExecuteConsoleCommand = nil
CHAT_OK = false
print("OK: exact catch-up from a chat line")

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
assert(overlayText("Time unknown: show the game clock"), "no change after a minute: unknown")
setMinute(M0 + 1); ticks(25)
assert(overlayText("03:54") and not overlayText("WAITING"), "settled: the save plus the 66 s of ticks is past the minute's start: 300 - 66 s left")
assert(summary() == "1 timer: 1 running, 0 finished.", "running once settled: " .. tostring(summary()))
PluginShutdown()
print("OK: a reading in the save's own minute waits")
