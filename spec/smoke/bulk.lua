-- spec/smoke/bulk.lua — The plugin window's bulk actions: restart finished, delete
-- finished, pause all, and resume all.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

local function load(list)
  db["persistent-timers"] = list
  db["persistent-timers-clock"] = {}
  db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
  dofile("main.lua")
  layerSub({ component = comp() })
  ticks(25)
end
local function named(name) for _, t in ipairs(L()) do if t.name == name then return t end end end
local function disabled(label) return VIEW:find(label).disabled == true end

load({
  { name = "Run", length = 600, remaining = 600 },
  { name = "Done1", length = 300, remaining = 0 },
  { name = "Done2", length = 120, remaining = 0 },
  { name = "Held", length = 600, remaining = 300, paused = true },
})
-- one row after the hint: the label, then the overlay's icons, inline
do local hint, label, first
for i, a in ipairs(VIEW.added) do
  local text = type(a.content) == "string" and a.content or ""
  if text:find("keep counting while you are logged out", 1, true) then hint = i end
  if text == "All timers:" then label = i end
  if a == VIEW:find("Restart finished") then first = i end
end
assert(hint and label == hint + 1 and first == label + 1, "below the hint, after its label")
for _, name in ipairs({ "Restart finished", "Delete finished", "Pause all", "Resume all" }) do
  assert(VIEW:find(name).o.inline, name .. ": on the label's row")
end
assert(VIEW:find("Pause all").sprite == "PAUSE" and VIEW:find("Resume all").sprite == "PLAY", "the overlay's icons")
end
assert(not disabled("Restart finished") and not disabled("Delete finished") and not disabled("Pause all")
  and not disabled("Resume all"), "each has something to do: enabled")

-- Pause all: the running one paused, the paused one as it was; Resume all: both run
VIEW:find("Pause all").fn(); logic()
assert(named("Run").paused and named("Held").paused and named("Held").remaining == 300, "Pause all")
assert(disabled("Pause all") and not disabled("Resume all"), "nothing left running: Pause all greyed out")
local left = named("Run").remaining
ticks(50)
assert(named("Run").remaining == left, "paused: not counting")
VIEW:find("Resume all").fn(); logic()
assert(not named("Run").paused and not named("Held").paused and disabled("Resume all"), "Resume all")
assert(named("Done1").remaining == 0 and not named("Done1").paused, "finished ones untouched by either")

-- Restart finished: both from their full length, the rest untouched
VIEW:find("Restart finished").fn(); logic()
assert(named("Done1").remaining > 299 and named("Done2").remaining > 119 and #L() == 4, "Restart finished")
assert(disabled("Restart finished") and disabled("Delete finished"), "none finished: both greyed out")
PluginShutdown()

-- Delete finished asks first; Cancel keeps them, DELETE removes only the finished ones
load({
  { name = "Run", length = 600, remaining = 600 },
  { name = "Done1", length = 300, remaining = 0 },
  { name = "Done2", length = 120, remaining = 0 },
})
CONFIRM = nil
VIEW:find("Delete finished").fn(); logic()
assert(CONFIRM and CONFIRM.o.body == "Delete the 2 finished timers?", "asks: " .. tostring(CONFIRM and CONFIRM.o.body))
CONFIRM.o.onCancel(); logic()
assert(#L() == 3, "Cancel: nothing deleted")
VIEW:find("Delete finished").fn(); logic()
-- one restarted before DELETE stays
for _, a in ipairs(L()) do if a.name == "Done2" then a.remaining = 120 end end
CONFIRM.o.onConfirm(); logic()
assert(#L() == 2 and named("Run") and named("Done2") and not named("Done1"), "DELETE: the one still finished goes")
assert(#db["persistent-timers"] == 2, "saved")
PluginShutdown()

-- one finished: named in the dialog
load({ { name = "Herbs", length = 300, remaining = 0 } })
VIEW:find("Delete finished").fn(); logic()
assert(CONFIRM.o.body == 'Delete "Herbs"?', "one: by name")
CONFIRM.o.onConfirm(); logic()
assert(#L() == 0 and disabled("Delete finished") and disabled("Pause all"), "deleted; nothing left to do")
PluginShutdown()
print("OK: bulk actions")
