-- spec/smoke/stopwatch.lua — Stopwatches: Start / Stop, Lap / Reset, several open,
-- closing one, and shutdown.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

local Stopwatch = require("src/ui/stopwatch")
assert(Stopwatch.format(0) == "00:00.0" and Stopwatch.format(6199) == "01:01.9"
  and Stopwatch.format(360000) == "1:00:00.0", "the time's format")

db["persistent-timers"] = {}
db["persistent-timers-clock"] = {}
db["persistent-timers-stopwatches"] = nil
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
local r = {}
-- in the row behind the caret after "Add timer", which stays open after it
for _, a in ipairs(VIEW.added) do if a.label == id.Sprite.AIF_DROP_DOWN_ARROW then r.arrow = a end end
r.arrow.fn(); logic()
r.open = function() VIEW:find("Open stopwatch").fn(); logic() end
r.open()
assert(#STOPWATCHES == 1 and VIEW:find("Open stopwatch"), "one open; the row stays open")
r.sw = STOPWATCHES[1]
-- The time, read back off the seven-segment display's live rectangles (made in
-- order: a digit's segments a to g, `t` one-pixel lines each, outermost first, so
-- a digit starts with a's lines, one row apart; a ":" two t-by-t squares, one
-- above the other; a "." one).
r.DIGITS = { abcdef = "0", bc = "1", abdeg = "2", abcdg = "3", bcfg = "4", acdfg = "5", acdefg = "6",
  abc = "7", abcdefg = "8", abcdfg = "9" }
r.LIT = 0xE7D7B0FF
r.display = function(w)
  for _, k in ipairs(w.content.kids) do if k.kids[1] and k.kids[1].fill then return k end end
end
-- The display's characters: ":" or ".", or a digit's segments (a to g: its lines).
r.chars = function(layer)
  local live, chars, i = {}, {}, 1
  for _, k in ipairs(layer.kids) do if not k.dead then live[#live + 1] = k end end
  while i <= #live do
    local k, nextK = live[i], live[i + 1]
    if k.height > 1 then
      local colon = nextK and nextK.height > 1 and nextK.x == k.x
      chars[#chars + 1] = colon and ":" or "."
      i = i + (colon and 2 or 1)
    else
      local t = 1
      while live[i + t] and live[i + t].height == 1 and live[i + t].y == k.y + t do t = t + 1 end
      local segments = {}
      for j = 0, 6 do
        local lines = {}
        for n = 0, t - 1 do lines[n + 1] = live[i + t * j + n] end
        segments[("abcdefg"):sub(j + 1, j + 1)] = lines
      end
      chars[#chars + 1] = segments
      i = i + 7 * t
    end
  end
  return chars
end
r.read = function(layer)
  local out = {}
  for _, ch in ipairs(r.chars(layer)) do
    if type(ch) == "string" then out[#out + 1] = ch
    else
      local lit = ""
      for name in ("abcdefg"):gmatch(".") do
        for _, line in ipairs(ch[name]) do
          assert(line.rgba == ch[name][1].rgba, "a segment in two colours")
        end
        if ch[name][1].rgba == r.LIT then lit = lit .. name end
      end
      out[#out + 1] = r.DIGITS[lit] or "?"
    end
  end
  return table.concat(out)
end
r.time = function(w) return r.read(r.display(w)) end

-- The display itself: digits all one width, the tenth smaller and on the same
-- baseline, and rebuilt (wider) only when the shape changes, as at an hour.
do
  local SevenSegment = require("src/ui/common/seven_segment")
  local o = { digit = { w = 22, h = 40, t = 4 }, small = { w = 14, h = 26, t = 3 }, gap = 5, lit = r.LIT, unlit = 1 }
  local d = SevenSegment.new(comp(), o)
  assert(d.set("12:34.5") and r.read(d.layer) == "12:34.5", "digits: " .. r.read(d.layer))
  local w1 = d.width
  assert(w1 == 4 * 22 + 4 + 4 + 14 + 6 * 5 and d.layer.width == w1 and SevenSegment.measure("12:34.5", o) == w1,
    "width: " .. w1)
  local tenthA = d.layer.kids[#d.layer.kids - 7 * 3 + 1] -- the last digit's first line: a's top
  assert(tenthA.width == 14 - 2 and tenthA.y == 40 - 26, "the tenth smaller, on the baseline")
  assert(not d.set("59:59.9") and r.read(d.layer) == "59:59.9", "same shape: not rebuilt")
  assert(d.set("1:00:00.0") and r.read(d.layer) == "1:00:00.0" and d.width > w1
    and SevenSegment.measure("1:00:00.0", o) == d.width, "an hour: rebuilt, wider")
  -- a 1 as tall as a 0, but for the corners' gaps: its side bars run to a pixel
  -- from the top and bottom edges
  d.set("11:11.1")
  local top, bottom = 40, 0
  for _, k in ipairs(d.layer.kids) do
    if not k.dead and k.rgba == r.LIT and k.x < 22 then top, bottom = math.min(top, k.y), math.max(bottom, k.y + k.height) end
  end
  assert(top == 1 and bottom == 39, "a 1's height: " .. top .. " to " .. bottom)
  -- no two segments touch, not even at a corner's edge (a diagonal is a gap), and
  -- none overlap: in a whole digit and in a tenth, with even bars and odd (the
  -- stopwatch's own sizes)
  local function touch(p, q)
    local acrossX = p.x < q.x + q.width and q.x < p.x + p.width
    local acrossY = p.y < q.y + q.height and q.y < p.y + p.height
    local nextX = p.x + p.width == q.x or q.x + q.width == p.x
    local nextY = p.y + p.height == q.y or q.y + q.height == p.y
    return (acrossX and acrossY) or (acrossX and nextY) or (acrossY and nextX)
  end
  -- bars too thick for the digit: an error, not lines of no size
  assert(not pcall(SevenSegment.new, comp(), { digit = { w = 10, h = 10, t = 3 }, small = o.small, gap = 1, lit = 1, unlit = 1 }),
    "too thick: an error")
  local odd = { digit = { w = 26, h = 48, t = 5 }, small = { w = 17, h = 31, t = 4 }, gap = 6, lit = r.LIT, unlit = 1 }
  for _, opts in ipairs({ o, odd }) do
    local d8 = SevenSegment.new(comp(), opts)
    d8.set("88:88.8")
    local chars = r.chars(d8.layer)
    for _, digit in ipairs({ chars[1], chars[7] }) do
      for s1, lines1 in pairs(digit) do for s2, lines2 in pairs(digit) do if s1 < s2 then
        for _, p in ipairs(lines1) do for _, q in ipairs(lines2) do
          assert(not touch(p, q), "segments " .. s1 .. " and " .. s2 .. " touch, t = " .. opts.digit.t)
        end end
      end end end
    end
  end
end
-- the lap table after the time and the buttons: a header, then the laps, three cells a row
r.cells = function(w, row)
  local c = {}
  for k = 1, 3 do c[k] = w.added[3 + 3 * row + k].content end
  return table.concat(c, "|")
end
r.lap = function(w, i) return r.cells(w, i) end
r.start, r.second = r.sw:find("Start"), r.sw:find("Reset")
assert(r.time(r.sw) == "00:00.0" and r.second.disabled, "at zero: Start, and Reset greyed out")
r.height = r.sw.fitted[2]
-- centred across the window's content (its width less the borders)
r.layer = r.display(r.sw)
assert(math.abs(2 * r.layer.x + r.layer.width - (r.sw.opts.width - 16)) <= 1, "the time centred: " .. r.layer.x)
-- wide enough for the time with hours (six digits 26 wide, a tenth 17, three
-- marks 5, and eight gaps of 6), with the buttons' margins (44)
assert(r.sw.opts.width - 44 >= 6 * 26 + 17 + 3 * 5 + 8 * 6, "too narrow for an hour: " .. r.sw.opts.width)

-- Start: a tick later (deferred) it counts, 2 cs a tick
r.start.fn(); logic()
assert(r.start.label == "Stop" and r.start.variant == "negative" and r.second.label == "Lap"
  and not r.second.disabled, "running: Stop and Lap")
ticks(49)
assert(r.time(r.sw) == "00:01.0", "a second: " .. r.time(r.sw))
r.second.fn(); logic()
assert(r.cells(r.sw, 0) == "Lap|Time|Total" and r.lap(r.sw, 1) == "1|00:01.0|00:01.0" and r.sw.fitted[2] > r.height,
  "a lap, with the header, and the window grows")
ticks(24)
r.second.fn(); logic()
assert(r.lap(r.sw, 1) == "2|00:00.5|00:01.5" and r.lap(r.sw, 2) == "1|00:01.0|00:01.0",
  "newest first: " .. r.lap(r.sw, 1))
-- a stripe under every other lap, only while there's a lap there
r.stripes = function(w) local n = 0
  for _, k in ipairs(w.content.kids) do if k.fill and not k.hidden and not k.dead and #k.kids == 0 then n = n + 1 end end
  return n end
assert(r.stripes(r.sw) == 1, "one stripe, under the second lap")

-- another, on its own: below and right of the first, at zero while the first counts
r.open()
r.sw2 = STOPWATCHES[2]
assert(r.sw2.opts.x > r.sw.opts.x and r.sw2.opts.y > r.sw.opts.y, "cascaded")
ticks(10)
assert(r.time(r.sw2) == "00:00.0" and r.time(r.sw) == "00:01.7", "independent: " .. r.time(r.sw))

-- Stop, then Reset: back to zero, laps gone, the window back to its first height
r.start.fn(); logic()
ticks(10)
assert(r.start.label == "Start" and r.second.label == "Reset" and r.time(r.sw) == "00:01.7", "stopped")
r.second.fn(); logic()
assert(r.time(r.sw) == "00:00.0" and r.lap(r.sw, 1) == "||" and r.cells(r.sw, 0) == "||" and r.sw.fitted[2] == r.height
  and r.stripes(r.sw) == 0
  and r.second.disabled, "reset")

-- closing one leaves the other; a click queued before it closed does nothing
r.sw2:find("Start").fn(); r.sw:find("Start").fn(); r.sw:Close(); logic()
ticks(5)
assert(objs[r.sw] == nil and r.time(r.sw2) == "00:00.1", "one closed, one running")
-- one more, after that close: not right over the one still open
r.open()
r.sw4 = STOPWATCHES[#STOPWATCHES]
assert(r.sw4 ~= r.sw2 and (r.sw4.opts.x ~= r.sw2.opts.x or r.sw4.opts.y ~= r.sw2.opts.y), "not over the open one")
PluginShutdown()
assert(objs[r.sw2] == nil, "shutdown closes the rest")

-- saved at shutdown: the two still open, oldest first, times as strings
r.saved = db["persistent-timers-stopwatches"].stopwatches
assert(#r.saved == 2 and type(r.saved[1].cs) == "string" and tonumber(r.saved[1].cs) >= 10 and r.saved[2].cs == "0"
  and r.saved[1].x == r.sw2.opts.x, "saved at shutdown")
-- the next load opens them again, stopped, where they were, with their laps
-- (only the last six kept, the rest counted, for the numbers); one that doesn't
-- read back is dropped
r.saved[1].cs, r.saved[1].x, r.saved[1].y = "360000", 300, 200
r.saved[1].laps = { "100", "200", "300", "400", "500", "600", "700", "800" }
r.saved[3] = { cs = "abc" }
r.n = #STOPWATCHES
dofile("main.lua")
layerSub({ component = comp() })
logic()
r.back = STOPWATCHES[r.n + 1]
assert(#STOPWATCHES == r.n + 2 and r.time(r.back) == "1:00:00.0" and r.back.opts.x == 300 and r.back.opts.y == 200
  and r.back:find("Start") and r.lap(r.back, 1) == "8|00:01.0|00:08.0" and r.lap(r.back, 5) == "4|00:01.0|00:04.0",
  "opened again: " .. r.time(r.back) .. ", " .. r.lap(r.back, 1))
ticks(10)
assert(r.time(r.back) == "1:00:00.0", "opened again stopped")
-- moving one, closing one, and a press each save at once
r.back.opts.onPositionChange(r.back, 320, 210); logic()
assert(db["persistent-timers-stopwatches"].stopwatches[1].x == 320, "moved: saved")
STOPWATCHES[r.n + 2]:Close(); logic()
assert(#db["persistent-timers-stopwatches"].stopwatches == 1, "closed: saved without it")
r.back:find("Start").fn(); logic()
ticks(5)
r.back:find("Stop").fn(); logic()
r.stored = db["persistent-timers-stopwatches"].stopwatches[1]
assert(tonumber(r.stored.cs) > 360000 and #r.stored.laps == 6 and r.stored.laps[1] == "300" and r.stored.dropped == "2",
  "stopped: saved, with six laps kept")
PluginShutdown()

-- one that fails to open (its window, here) doesn't lose the rest: they open on
-- the next tick
r.guard = require("src/guard")
db["persistent-timers-stopwatches"].stopwatches[2] = { cs = "500", laps = {}, dropped = "0" }
r.n, r.realWindow = #STOPWATCHES, prettyui.Window.new
---@diagnostic disable-next-line: duplicate-set-field
prettyui.Window.new = function() prettyui.Window.new = r.realWindow; error("broken on purpose") end
dofile("main.lua")
layerSub({ component = comp() })
logic(); logic()
assert((r.guard.failures["the stopwatches"] or ""):find("broken on purpose") and #STOPWATCHES == r.n + 1
  and r.time(STOPWATCHES[r.n + 1]) == "00:05.0", "the rest opened")
for name in pairs(r.guard.failures) do r.guard.failures[name] = nil end
-- a window that won't close doesn't stop the save at shutdown
STOPWATCHES[r.n + 1].Destroy = function() error("stuck on purpose") end
STOPWATCHES[r.n + 1]:find("Start").fn(); logic()
ticks(5)
PluginShutdown()
r.stored = db["persistent-timers-stopwatches"].stopwatches
assert((r.guard.failures["the stopwatches"] or ""):find("stuck on purpose") and #r.stored == 1
  and tonumber(r.stored[1].cs) > 500, "saved past a stuck window")
for name in pairs(r.guard.failures) do r.guard.failures[name] = nil end

-- dev plugins: "Stopwatch at 59:50", to see it reach an hour: wider, still centred
assert(not VIEW:find("Stopwatch at 59:50"), "published: no 59:50 button")
db["persistent-timers-stopwatches"] = nil
Plugin.RemoteID = -6
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
VIEW:find("Stopwatch at 59:50").fn(); logic()
r.sw3 = STOPWATCHES[#STOPWATCHES]
assert(r.time(r.sw3) == "59:50.0" and r.sw3:find("Start") and not r.sw3:find("Reset").disabled, "at 59:50, stopped")
r.sw3:find("Start").fn(); logic()
ticks(500)
r.layer = r.display(r.sw3)
assert(r.time(r.sw3) == "1:00:00.0", "an hour: " .. r.time(r.sw3))
assert(r.layer.x >= 0 and math.abs(2 * r.layer.x + r.layer.width - (r.sw3.opts.width - 16)) <= 1,
  "an hour, centred: " .. r.layer.x)
PluginShutdown()

-- the plugin layer unloaded: a stopwatch on it is forgotten, untouched, and stays
-- so once the layer is back; a click queued on it does nothing
LAYER.interfaceID = 88
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
VIEW:find("Stopwatch at 59:50").fn(); logic()
r.sw5 = STOPWATCHES[#STOPWATCHES]
r.sw5:find("Start").fn(); logic()
ticks(5)
r.before = r.time(r.sw5)
DEAD[88] = true
r.sw5:find("Lap").fn(); logic() -- running: Lap
DEAD[88] = nil
ticks(10)
assert(r.time(r.sw5) == r.before and r.cells(r.sw5, 1) == "||", "forgotten: " .. r.time(r.sw5))

-- a build that fails partway (here, its digits): the failure is noted, the ticks
-- carry on, and shutdown still closes the window
r.guard, r.ss = require("src/guard"), require("src/ui/common/seven_segment")
r.realNew = r.ss.new
---@diagnostic disable-next-line: duplicate-set-field
r.ss.new = function() error("broken on purpose") end
VIEW:find("Stopwatch at 59:50").fn(); logic()
r.ss.new = r.realNew
r.broken = STOPWATCHES[#STOPWATCHES]
ticks(5)
assert(r.broken ~= r.sw5 and objs[r.broken] and (r.guard.failures["a deferred action"] or ""):find("broken on purpose")
  and not r.guard.failures["the stopwatches"], "a failed build noted, the ticks unharmed")
for name in pairs(r.guard.failures) do r.guard.failures[name] = nil end
PluginShutdown()
assert(objs[r.broken] == nil, "a failed build's window closed at shutdown")
-- the one whose layer unloaded was still saved: with the 59:50 one opened again,
-- and the failed build
assert(#db["persistent-timers-stopwatches"].stopwatches == 3, "kept: " .. #db["persistent-timers-stopwatches"].stopwatches)
db["persistent-timers-stopwatches"] = nil

-- logging out: the interface unloads, then shutdown, with no tick between; the
-- window is left untouched, and the stopwatch still saved
dofile("main.lua")
layerSub({ component = comp() })
ticks(25)
VIEW:find("Stopwatch at 59:50").fn(); logic()
r.out = STOPWATCHES[#STOPWATCHES]
DEAD[88] = true
PluginShutdown()
DEAD[88] = nil
assert(objs[r.out] and #db["persistent-timers-stopwatches"].stopwatches == 1, "logging out: left untouched, saved")
db["persistent-timers-stopwatches"] = nil
LAYER.interfaceID = nil
Plugin.RemoteID = nil
print("OK: stopwatches")
