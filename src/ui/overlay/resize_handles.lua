-- src/ui/overlay/resize_handles.lua — Width-only resizing for the overlay's Panel.
--
-- PrettyUI places all twelve resize handles (edges and both arms of each corner)
-- whatever the min/max sizes, so the top, bottom, and corners would show resize
-- cursors that can't do anything. PrettyUI's handle geometry is kept (it re-places
-- handles every tick); only what each handle does changes:
--   * top/bottom edges and their corner arms ("n", "s", "*_h"): hidden and
--     clickthrough, so they show no cursor and can't be grabbed (clickthrough alone
--     still shows the vertical cursor in the client). PrettyUI shows an enabled
--     handle again on every refresh, so they're hidden again after each;
--   * the corner arms on the left/right edges ("*_v"): the horizontal cursor. With
--     the height fixed, dragging one only changes the width, like the side edges.
-- PrettyUI resets a handle's clickthrough and cursor only when it enables or
-- disables it, so those are re-applied just then, not every tick. Relies on PrettyUI
-- 1.3.0 internals (panel.dockResize, its `handles`, and `_Refresh`); skipped if they
-- aren't there, and dropped if it ever fails (src/guard.lua): the handles are then
-- PrettyUI's own, every edge showing its cursor.

local Components = require("src/ui/overlay/components")
local guard = require("src/guard")

local M = {}

-- Make panel `p`'s resize handles change only its width.
---@param p PrettyUI.Panel
function M.widthOnly(p)
	local resize = p.dockResize
	if not (resize and resize.handles and resize._Refresh) then
		return
	end
	local horizontal = config and config.Cursor and config.Cursor.TOPLEVEL_V2_SCALE_HORZ
	local adjustedFor = {} -- handle key -> the enabled state last adjusted for
	-- After each of PrettyUI's refreshes; runs as PrettyUI: upvalues only.
	guard.after("overlay: width-only resize handles", resize, "_Refresh", function(self)
		for key, handle in pairs(self.handles or {}) do
			local enabled = handle.enabled == true
			local vertical = key ~= "e" and key ~= "w" and key:sub(-2) ~= "_v"
			if vertical and not handle.hidden then
				handle.hidden = true
			end
			if adjustedFor[key] ~= enabled then
				adjustedFor[key] = enabled
				if enabled and key ~= "e" and key ~= "w" then
					if key:sub(-2) == "_v" then
						Components.setCursor(handle, horizontal)
					else
						handle.clickthrough = true
					end
				end
			end
		end
	end)
	resize:Refresh()
end

return M
