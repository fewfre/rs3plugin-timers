-- spec/smoke/pc_clock.lua — The time at load from the PC's clock (Lua's math.randomseed()).
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- The developer console (dev.log), as a dev plugin sees it: what's logged, in order.
local function captureLog()
  local lines = {}
  Plugin.RemoteID = -7
  log = function(m) lines[#lines + 1] = m end
  return lines
end
local function stopLog() Plugin.RemoteID = nil; log = nil end
local function logged(lines, text) for _, m in ipairs(lines) do if m == text then return true end end return false end

local function clockWarning()
  for _, k in ipairs(PANEL.content.kids) do
    if type(k.content) == "string" and k.content:find("Game clock hidden") then return true end
  end
  return false
end

-- 10m 45s away, the game clock hidden, no chat access: known at once from the PC's
-- clock, to the second, read once; no notice, and no "game clock hidden" warning
db["persistent-timers"] = {
  { name = "long", length = 3600, remaining = 1000 },
  { name = "held", length = 600, remaining = 300, paused = true },
}
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
setMinute(M0 - 1) -- hidden: an old minute
SYS_TIME = M0 * 60 + 645
local reads = SYS_READS
dofile("main.lua")
assert(SYS_READS == reads + 1, "read once at load: " .. (SYS_READS - reads))
assert(L()[1].remaining == 1000 - 645, "settled at load, to the second: " .. L()[1].remaining)
assert(L()[2].remaining == 300, "the paused one untouched")
assert(not overlayText("WAITING") and not overlayText("Checking the time..."), "no waiting, no notice")
ticks(80 * 50)
assert(not clockWarning(), "no 'game clock hidden' warning: the PC's clock gives the time at login")
assert(SYS_READS == reads + 1, "still read only once")
PluginShutdown()
assert(math.abs(tonumber(db["persistent-timers-clock"].wall) - (M0 * 60 + 645 + 80)) < 0.05,
  "saved at the PC's time plus the ticks: " .. db["persistent-timers-clock"].wall)
print("OK: the time at load from the PC's clock")

-- with chat access too: no chat line (it would be only the summary)
CHAT_OK = true
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
SYS_TIME = M0 * 60 + 645
CHAT_TS = SYS_TIME
local logBefore = #CHATLOG
dofile("main.lua"); ticks(60)
assert(#CHATLOG == logBefore, "no chat line: " .. tostring(CHATLOG[#CHATLOG]))
assert(math.abs(L()[1].remaining - (1000 - 645 - 60 * 0.02)) < 1e-3, "settled from the PC's clock: " .. L()[1].remaining)
PluginShutdown()
CHAT_OK = false
print("OK: no chat line with the PC's clock")

-- refused: the PC's clock over 2 minutes before the last save (set back), or
-- behind the game clock; then the game clock as before
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
setMinute(M0 - 1) -- hidden
SYS_TIME = M0 * 60 - 600
dofile("main.lua"); ticks(60)
assert(overlayText("WAITING"), "set back: not used, so the timer waits")
PluginShutdown()
setMinute(M0 + 10) -- shown
SYS_TIME = (M0 + 10) * 60 - 300
local lines = captureLog()
dofile("main.lua")
assert(logged(lines, "PC clock not used: 300 s behind the game clock"), "behind the game clock: refused, and the console says why")
assert(math.abs(L()[1].remaining - (1000 - 600)) < 1e-3, "settled from the clock instead: " .. L()[1].remaining)
PluginShutdown()
-- ahead of a current game clock (its minute is after the save): refused too
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
SYS_TIME = (M0 + 10) * 60 + 3600 -- the PC's clock an hour fast
lines = captureLog()
dofile("main.lua")
assert(logged(lines, "PC clock not used: 3540 s ahead of the game clock"), "an hour fast: refused")
assert(math.abs(L()[1].remaining - (1000 - 600)) < 1e-3, "settled from the game clock, not an hour early: " .. L()[1].remaining)
PluginShutdown()
stopLog()
print("OK: an implausible PC time is refused")

-- not Lua 5.4 (Lua 5.5's seed is a hash, not the time): not even read
local realVersion = _VERSION
_VERSION = "Lua 5.5"
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
SYS_TIME = M0 * 60 + 645
setMinute(M0 + 10)
reads = SYS_READS
dofile("main.lua")
assert(SYS_READS == reads, "not read under another Lua version")
assert(not overlayText("WAITING") and L()[1].remaining == 1000 - 600,
  "this load settled from the game clock instead (not the PC's 645 s): " .. L()[1].remaining)
PluginShutdown()
_VERSION = realVersion
SYS_TIME = nil
print("OK: only under Lua 5.4")

-- os.time(), should the client ever offer it: used first (Lua's documented way,
-- unchanged in Lua 5.5, and no reseed), still checked like any reading
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
setMinute(M0 - 1) -- hidden
SYS_TIME = M0 * 60 + 10 -- what math.randomseed() would give: not used
os = { time = function() return M0 * 60 + 645 end }
reads = SYS_READS
dofile("main.lua") -- under Lua 5.4, where math.randomseed() would work too
assert(SYS_READS == reads, "math.randomseed() not called when os.time() is there")
assert(L()[1].remaining == 1000 - 645, "settled from os.time(): " .. L()[1].remaining)
PluginShutdown()
_VERSION = "Lua 5.5"
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
dofile("main.lua")
assert(L()[1].remaining == 1000 - 645, "...and under Lua 5.5: " .. L()[1].remaining)
PluginShutdown()
_VERSION = realVersion
-- an os.time() that isn't Unix seconds (a stub giving milliseconds): math.randomseed() instead
os = { time = function() return (M0 * 60 + 645) * 1000 end }
SYS_TIME = M0 * 60 + 645
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
reads = SYS_READS
dofile("main.lua")
assert(SYS_READS == reads + 1 and L()[1].remaining == 1000 - 645, "milliseconds: fell through to math.randomseed()")
PluginShutdown()
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
os = { time = function() return M0 * 60 - 600 end } -- set back past the save
dofile("main.lua"); ticks(60)
assert(overlayText("WAITING"), "os.time() is checked too: refused, the timer waits")
PluginShutdown()
os, _VERSION, SYS_TIME = nil, realVersion, nil
print("OK: os.time() first, if there")

-- the copy: the plugin window's hint suggests chat access and the game clock only
-- when the PC's clock wasn't used
local function hint()
  for _, a in ipairs(VIEW.added) do
    if type(a.content) == "string" and a.content:find("^Timers keep counting") then return a.content end
  end
end
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
setMinute(M0 + 10)
SYS_TIME = M0 * 60 + 645
dofile("main.lua"); layerSub({ component = comp() }); logic()
assert(hint() == "Timers keep counting while you are logged out.", "PC clock: the short hint: " .. tostring(hint()))
PluginShutdown()
SYS_TIME = nil
dofile("main.lua"); layerSub({ component = comp() }); logic()
assert(hint() == "Timers keep counting while you are logged out. To catch up after a login, the game"
  .. " clock must be shown (Settings > Interfaces > Game Clock).", "no PC clock: the game clock hint: " .. tostring(hint()))
PluginShutdown()
local ChatClockModule = require("src/monitors/chat_clock")
ChatClockModule.OFFERED = true -- as if plugin.json offered chat access again
dofile("main.lua"); layerSub({ component = comp() }); logic()
assert(hint() and hint():find("Allow chat access for an exact catch%-up"), "no PC clock, chat offered: the chat hint: " .. tostring(hint()))
PluginShutdown()
ChatClockModule.OFFERED = false
print("OK: the copy about chat access only without the PC's clock")

-- dev plugins: the plugin window's "Use PC clock" checkbox (on by default);
-- unticked, the next load skips the PC's clock, to test the fallbacks
Plugin.RemoteID = -7
local function pcToggle()
  for _, a in ipairs(VIEW.added) do if a.IsSelected and a.sel.pcClock ~= nil then return a end end
end
db["persistent-timers-dev-pc-clock"] = nil
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
setMinute(M0 - 1) -- hidden
SYS_TIME = M0 * 60 + 645
reads = SYS_READS
dofile("main.lua"); layerSub({ component = comp() })
assert(SYS_READS == reads + 1 and not overlayText("WAITING"), "on by default: the PC's clock is used")
assert(pcToggle() and pcToggle():IsSelected("pcClock"), "the checkbox shows it on")
pcToggle():click("pcClock"); logic()
PluginShutdown()
reads = SYS_READS
dofile("main.lua"); layerSub({ component = comp() }); ticks(60)
assert(SYS_READS == reads, "unticked: not read at the next load")
assert(overlayText("WAITING"), "so the timer waits for a fallback")
assert(not pcToggle():IsSelected("pcClock"), "the checkbox shows it off")
PluginShutdown()
Plugin.RemoteID = nil -- published: the setting is ignored
reads = SYS_READS
dofile("main.lua")
assert(SYS_READS == reads + 1 and not overlayText("WAITING"), "published: the PC's clock is used whatever the setting")
PluginShutdown()
db["persistent-timers-dev-pc-clock"] = nil
SYS_TIME = nil
print("OK: the dev 'Use PC clock' checkbox")

-- the PC's clock a little slow: the game clock's first reading at load isn't a
-- minute change, so at the real one only the loaded timers catch up (their time
-- left came from the PC's time); one resumed after load keeps its real ticks
db["persistent-timers"] = {
  { name = "long", length = 3600, remaining = 1000 },
  { name = "held", length = 600, remaining = 300, paused = true },
}
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
setMinute(M0 + 10) -- shown: real time is 45 s into this minute
SYS_TIME = (M0 + 10) * 60 + 15 -- the PC's clock 30 s slow
dofile("main.lua")
assert(L()[1].remaining == 1000 - 615, "settled from the PC's time: " .. L()[1].remaining)
btn("PLAY").action(); logic() -- "held" runs on real ticks
ticks(724); setMinute(M0 + 11); ticks(25) -- the minute changes 15 s in, read at tick 750
assert(math.abs(L()[2].remaining - (300 - 750 * 0.02)) < 1e-3, "the resumed one isn't docked: " .. L()[2].remaining)
assert(math.abs(L()[1].remaining - (1000 - 660)) < 1e-3, "the loaded one caught up the 30 s (385 - 15 - 30): " .. L()[1].remaining)
PluginShutdown()
print("OK: after the PC's time, only the loaded timers catch up")

-- the last save came from a PC clock that was an hour ahead, since corrected: the
-- PC's time is before the save, and the game clock's minute agreeing with it could
-- be a hidden one, so it's refused; the game clock gives the time once it changes
-- (it's shown, so live), and the save isn't a floor (else the time would stay
-- unknown for that hour); the timer errs late, once
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60 + 3600) }
setMinute(M0) -- shown, current
SYS_TIME = M0 * 60 + 30
lines = captureLog()
dofile("main.lua"); ticks(60)
assert(logged(lines, "PC clock not used: 3570 s before the last save"), "the console says why")
stopLog()
assert(overlayText("WAITING"), "before the save, unchanged: it can't tell a hidden clock yet")
assert(overlayText("Checking the time...") and not overlayText("Time unknown"),
  "checking, not 'show the game clock': it may be shown and live")
setMinute(M0 + 1); ticks(25)
assert(not overlayText("WAITING"), "the clock changed: live, so it's taken over the save")
PluginShutdown()
print("OK: a save from a clock that was ahead doesn't keep the time unknown")

-- the game clock not sent yet at load (0): the PC's clock waits for it, up to a
-- second, to be checked against it
local minuteBefore = var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
setMinute(0)
SYS_TIME = (M0 + 10) * 60 + 3600 -- an hour fast
local reads0 = SYS_READS
lines = captureLog()
dofile("main.lua")
assert(SYS_READS == reads0 and overlayText("WAITING"), "not read yet: waits for the game clock")
ticks(10); setMinute(M0 + 10); ticks(1)
assert(SYS_READS == reads0 + 1, "read once the game clock is sent")
assert(logged(lines, "PC clock not used: 3540 s ahead of the game clock"), "an hour fast: refused")
assert(not overlayText("WAITING") and L()[1].remaining == 1000 - 600,
  "the game clock (shown, current) gives the time instead: " .. L()[1].remaining)
PluginShutdown()
stopLog()
-- never sent within the second: the PC's clock goes ahead unchecked
db["persistent-timers"] = { { name = "long", length = 3600, remaining = 1000 } }
db["persistent-timers-clock"] = { wall = tostring(M0 * 60) }
setMinute(0)
SYS_TIME = M0 * 60 + 645
reads0 = SYS_READS
dofile("main.lua"); ticks(49)
assert(SYS_READS == reads0, "still waiting within the second")
SYS_TIME = SYS_TIME + 1; ticks(1)
assert(SYS_READS == reads0 + 1 and not overlayText("WAITING"), "read after a second")
assert(L()[1].remaining == 1000 - 646, "settled from the PC's time: " .. L()[1].remaining)
PluginShutdown()
SYS_TIME = nil
setMinute(minuteBefore)
print("OK: the PC's clock waits for the game clock at load")
