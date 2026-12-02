-- spec/smoke/guards.lua — When a PrettyUI internal changes under the plugin: the part
-- using it drops out (src/guard.lua), noted once, and the rest keeps working.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter, duplicate-set-field

local guard = require("src/guard")
local logged = {}
log = function(text) logged[#logged + 1] = text end
Plugin.RemoteID = -4 -- a dev plugin, so its load and shutdown are logged too
local function loggedCount(pattern)
  local n = 0
  for _, l in ipairs(logged) do if l:find(pattern) then n = n + 1 end end
  return n
end

-- the overlay's tick fails every tick (an internal it reads now errors): the timer
-- still finishes, with its alarm and popup, and the popup still closes on time
db["persistent-timers"] = { { name = "g", length = 600, remaining = 2, sound = "LEVEL_UP_SPARKLE", notify = true } }
db["persistent-timers-clock"] = nil
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true }
dofile("main.lua")
layerSub({ component = comp() })
local resize = PANEL.dockResize
setmetatable(resize, { __index = function(_, k) if k == "dragState" then error("changed internals") end end })
local before = #played
ticks(3 * 50)
assert(guard.failures["the overlay"] and guard.failures["the overlay"]:find("changed internals"), "the overlay's failure noted")
assert(#played == before + 1 and played[#played] == "#12" and popupShows("g"), "the timer still finished: alarm and popup")
assert(loggedCount("the overlay failed, carrying on without it") == 1, "logged once, not every tick")
ticks(6 * 50)
assert(not popupShows("g"), "the popup still closed after its 5 seconds")
setmetatable(resize, nil)

-- the width-only resize handles fail after PrettyUI's refresh: PrettyUI's own runs,
-- and ours is dropped from then on
resize.handles[1] = comp(LAYER) -- a key the patch can't read (PrettyUI's own refresh can)
resize.handles[1].cursorConfig = {}
resize:Refresh()
assert(guard.failures["overlay: width-only resize handles"], "the resize handles' failure noted")
resize:Refresh() -- not noted again, and no error
resize.handles[1] = nil

-- the sound list's one-rebuild filter fails (an internal it reads now errors, after
-- the rebuild): noted, the list as far as it got, and no PrettyUI filter (the slow
-- path)
VIEW:find("Add timer").fn(); logic()
local combo; for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then combo = a end end
local realLayout = combo._LayoutDropdown
combo._LayoutDropdown = function() error("changed internals") end
local realRebuild, rebuilds = combo.dropdown._RebuildRows, 0
combo.dropdown._RebuildRows = function(...) rebuilds = rebuilds + 1; return realRebuild(...) end
combo:_Filter("cabbage")
local shown = 0; for _, e in pairs(combo.dropdown.entriesByID) do if e.visible then shown = shown + 1 end end
assert(guard.failures["combo box: one-rebuild filter"] and shown == 4, "the rebuild before the failure: the four cabbages: " .. shown)
assert(rebuilds == 1, "one rebuild, not PrettyUI's row by row: " .. rebuilds)
combo.dropdown._RebuildRows = realRebuild
combo:_Filter("")
shown = 0; for _, e in pairs(combo.dropdown.entriesByID) do if e.visible then shown = shown + 1 end end
assert(shown > 4, "and again for the next filter: the whole list")
combo._LayoutDropdown = realLayout
WINDOW:find("Cancel").fn(); logic()
-- a later PrettyUI without the filter's other steps (scroll to the top, say): the
-- one-rebuild filter is still used, not PrettyUI's row by row
COMBO_NO_SCROLL = true
VIEW:find("Add timer").fn(); logic()
COMBO_NO_SCROLL = nil
for name in pairs(guard.failures) do guard.failures[name] = nil end
local unscrolled; for _, a in ipairs(WINDOW.added) do if a.GetSelectedID then unscrolled = a end end
assert(not unscrolled.dropdown.SetScrollPosition, "the list made without it")
rebuilds = 0
local unscrolledRebuild = unscrolled.dropdown._RebuildRows
unscrolled.dropdown._RebuildRows = function(...) rebuilds = rebuilds + 1; return unscrolledRebuild(...) end
unscrolled:_Filter("cabbage")
assert(rebuilds == 1 and not guard.failures["combo box: one-rebuild filter"], "one rebuild: " .. rebuilds)
unscrolled.dropdown._RebuildRows = unscrolledRebuild
WINDOW:find("Cancel").fn(); logic()

-- a rebuild that fails partway (after its panel is made): what it made and the
-- overlay it was replacing are both dropped, so the retries (while it isn't built)
-- don't pile panels up on the layer; once it can build again, it does
local realNew, realComponent = prettyui.Panel.new, prettyui.NewComponent
local made, failNext = {}, false
prettyui.Panel.new = function(...)
  local p = realNew(...)
  made[#made + 1] = p
  failNext = true
  return p
end
prettyui.NewComponent = function(...)
  if failNext then failNext = false; error("changed internals") end
  return realComponent(...)
end
local oldPanel = PANEL
VIEW:find("Reset position and size").fn()
ticks(4 * 25) -- the first try, and the retries
local alive = 0; for _, p in ipairs(made) do if objs[p] then alive = alive + 1 end end
assert(#made >= 2 and alive == 0 and not objs[oldPanel], "every failed build cleaned up: " .. alive .. " of " .. #made)
prettyui.Panel.new, prettyui.NewComponent = realNew, realComponent
local tipsBefore = #TIPS -- the overlay's tooltips are the ones made from here
ticks(25)
assert(objs[PANEL] and PANEL ~= oldPanel, "built again once it can")

-- a timer's menu that fails to close: a rebuild then keeps the overlay as it was
-- and tries again next tick (the menu forgotten), and builds
btn("MENU").action(); logic()
assert(objs[MENU], "a timer's menu open")
local stuckMenu, realMenuDestroy = MENU, MENU.Destroy
stuckMenu.Destroy = function() error("can't destroy") end
local beforeRebuild = PANEL
for name in pairs(guard.failures) do guard.failures[name] = nil end
VIEW:find("Reset position and size").fn(); logic()
assert((guard.failures["the overlay"] or ""):find("can't destroy") and objs[beforeRebuild],
  "the rebuild failed early, and the overlay is kept")
logic()
assert(objs[PANEL] and PANEL ~= beforeRebuild and not objs[beforeRebuild], "rebuilt on the next tick")
stuckMenu.Destroy = realMenuDestroy; stuckMenu:Destroy()
-- and at shutdown, a menu that fails to close doesn't keep the overlay from going
btn("MENU").action(); logic()
local shutdownMenu, realShutdownMenuDestroy = MENU, MENU.Destroy
shutdownMenu.Destroy = function() error("can't destroy") end

-- shutdown: a part that fails to go doesn't keep the rest from going: the overlay's
-- tooltips fail, and its panel, the popup, and the rest still go
local stuck = {}
for i = tipsBefore + 1, #TIPS do
  local t = TIPS[i]
  if objs[t] then
    stuck[#stuck + 1] = { tip = t, destroy = t.Destroy }
    t.Destroy = function() error("can't destroy") end
  end
end
assert(#stuck > 0, "the overlay has tooltips to fail")
local popupDestroyed = false
VIEW:find("Show test popup").fn(); logic()
local realPopupDestroy = POPUP.Destroy
POPUP.Destroy = function(self) popupDestroyed = true; realPopupDestroy(self) end
for name in pairs(guard.failures) do guard.failures[name] = nil end
local overlayPanel = PANEL
PluginShutdown()
assert((guard.failures["overlay: destroying its parts"] or ""):find("can't destroy"), "the tooltips' failure noted")
assert(not objs[overlayPanel], "the overlay's panel destroyed, past its tooltips' failure")
assert(popupDestroyed and loggedCount("shutdown: done") == 1, "shutdown: the popup destroyed and the shutdown finished")
for _, s in ipairs(stuck) do s.tip.Destroy = s.destroy; s.tip:Destroy() end
shutdownMenu.Destroy = realShutdownMenuDestroy; shutdownMenu:Destroy()

-- the mock catches one of our unsubscribes inside a guard.run (AGENTS.md: they stay
-- outside pcall), so the runner fails on any
guard.run("an unsubscribe", function() Event.KeyDown.Unsubscribe("x") end)
assert((guard.failures["an unsubscribe"] or ""):find("KeyDown unsubscribed inside a guard.run"),
  "an unsubscribe inside a guard.run caught")

-- a published plugin logs its failures too (for bug reports), not its other lines
Plugin.RemoteID = 6398999
guard.report("a published part", "changed internals")
guard.flush()
assert(loggedCount("a published part failed, carrying on without it: changed internals") == 1,
  "a published plugin's failure logged")

for name in pairs(guard.failures) do guard.failures[name] = nil end
Plugin.RemoteID = nil
log = nil
print("OK: guarded parts fail alone")
