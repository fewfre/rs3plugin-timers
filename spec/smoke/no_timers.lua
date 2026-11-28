-- spec/smoke/no_timers.lua — An empty overlay, and loading without PrettyUI (last: it unsets prettyui).
-- Run by spec/ui_smoke.lua, in its order, after spec/smoke/mock.lua.
---@diagnostic disable: need-check-nil, lowercase-global, redundant-parameter

-- no timers: the overlay says how to add one (default settings, not the last section's)
db["persistent-timers"] = {}
db["persistent-timers-settings"] = nil
dofile("main.lua")
layerSub({ component = comp() })
local emptyText; for _, k in ipairs(PANEL.content.kids) do if tostring(k.content):find("No timers yet") then emptyText = k end end
assert(emptyText, "empty overlay: how to add a timer")
PluginShutdown()

-- without PrettyUI the plugin loads nothing and says why
prettyui = nil
local printed
local realPrint = print
print = function(s) printed = s end
dofile("main.lua")
print = realPrint
assert(printed and printed:find("PrettyUI"), "missing dependency message")
print("OK: missing PrettyUI handled")
