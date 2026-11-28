-- spec/smoke/popup.lua — The finish popup across reloads: its duration and position.
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

db["persistent-timers"] = { { name = "p", length = 3600, remaining = 600 } }
db["persistent-timers-settings"] = { overlayX = 40, overlayY = 120, overlayWidth = 300, overlayVisible = true,
  popupSeconds = 5.0, popupX = 5000, popupY = 5000 }
dofile("main.lua")
layerSub({ component = comp() })
-- a duration saved as a float (as PersistentDB hands it back) shows as a whole number
local secsField; for _, a in ipairs(VIEW.added) do if a.GetText then secsField = a end end
assert(secsField.text == "5", "popup seconds after a reload: " .. secsField.text)
-- a popup position saved in a larger game window: shown on screen, the saved one kept
VIEW:find("Show test popup").fn(); logic()
assert(POPUP.opts.x + POPUP.opts.width <= LAYER.width and POPUP.opts.y + POPUP.opts.height <= LAYER.height,
  "popup on screen: " .. POPUP.opts.x .. ", " .. POPUP.opts.y)
assert(db["persistent-timers-settings"].popupX == 5000, "saved position kept")
-- resetting the position keeps what the popup says
POPUP:Close(); logic()
VIEW:find("Show test popup").fn(); logic()
local popupLines = {}
for _, a in ipairs(POPUP.added) do popupLines[#popupLines + 1] = a.content end
VIEW:find("Reset popup position").fn(); logic()
local after = {}
for _, a in ipairs(POPUP.added) do after[#after + 1] = a.content end
assert(#after == #popupLines and after[1] == popupLines[1] and db["persistent-timers-settings"].popupX == nil,
  "reset moves the popup, keeping its lines")
POPUP:Close(); logic()
PluginShutdown()
print("OK: the popup across reloads")
