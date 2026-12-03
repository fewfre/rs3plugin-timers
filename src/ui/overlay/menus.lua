-- src/ui/overlay/menus.lua — The overlay's small menus: a timer's actions, and the
-- header's layouts.
--
-- Each is a second, small PrettyUI Panel on the plugin layer (PrettyUI's MiniMenu
-- only extends the game's right-click menu), placed by src/ui/overlay/overlay.lua,
-- which keeps track of the open one and closes it (`close`) on a choice or a click
-- elsewhere.
--
-- app fields used: defer(fn), and actions: togglePause(t), restart(t), openEditor(t),
-- confirmDelete(t), moveTimer(t, delta), setOverlayLayout(key), setOverlayCompact(bool)

local Timers = require("src/timers")
local Layout = require("src/ui/overlay/layout")

local M = {}

local PANEL_BORDER = Layout.PANEL_BORDER
M.MENU_W = 110 -- a timer's actions
M.LAYOUT_MENU_W = 150
local MENU_PAD = 6
local MENU_ITEM_H = 24 -- PrettyUI SimpleButton text height
local MENU_GAP = 4

-- Menu height for `lines` lines of items.
local function menuHeight(lines)
	return 2 * PANEL_BORDER + 2 * MENU_PAD + lines * MENU_ITEM_H + (lines - 1) * MENU_GAP
end

local function newPanel(layer, x, y, width, lines)
	return prettyui.Panel.new(layer, {
		categoryID = "auto",
		x = x,
		y = y,
		width = width,
		height = menuHeight(lines),
		backgroundAlpha = 0.95,
		scrollable = false,
		respectInterfaceLock = false,
		layout = { padding = MENU_PAD, startY = MENU_PAD, rowGap = MENU_GAP },
	})
end

---@class ActionMenuOptions
---@field pause boolean add Pause / Resume
---@field index integer the timer's place in the list
---@field count integer how many timers there are
---@field oneColumn boolean the overlay shows one timer per line
---@field close fun() closes this menu
---@field moved fun() the timer moved: reopen the menu under it after the rebuild

-- Timer `t`'s action menu at x, y on `layer`, with these items:
-- - Pause / Resume, if `o.pause`
-- - Restart (not for an alarm, which follows the clock)
-- - Edit and Delete
-- - arrows to reorder, with more than one timer: up / down while the overlay
--   shows one timer per line, else left / right
---@param t Timer
---@param o ActionMenuOptions
---@return PrettyUI.Panel
function M.actions(app, layer, x, y, t, o)
	local actions = app.actions
	local reorder = o.count > 1
	local restart = not Timers.isAlarm(t)
	local lines = 2 + (restart and 1 or 0) + (reorder and 1 or 0) + (o.pause and 1 or 0)
	local m = newPanel(layer, x, y, M.MENU_W, lines)
	local itemW = M.MENU_W - 2 * PANEL_BORDER - 2 * MENU_PAD
	local function item(label, action)
		-- Runs as PrettyUI: defer, then close the menu (it holds this button).
		m:AddSimpleButton(label, app.defer(function()
			o.close()
			action(t)
		end), { width = itemW })
	end
	if o.pause then
		item(Timers.isPaused(t) and "Resume" or "Pause", actions.togglePause)
	end
	if restart then
		item("Restart", actions.restart)
	end
	item("Edit", actions.openEditor)
	item("Delete", actions.confirmDelete)
	if reorder then
		-- Back and forward share a line. The menu reopens under the moved timer, so
		-- it can be moved again straight away.
		local halfW = (itemW - MENU_GAP) // 2
		-- A number makes SimpleButton draw that sprite as a centred icon: the game's
		-- direction arrows (up / down are the ones PrettyUI's ARROW_UP / ARROW_DOWN
		-- buttons use).
		local function move(icon, delta, disabled, inline)
			local b = m:AddSimpleButton(icon, app.defer(function()
				o.close()
				-- Only when it moved: no move means no rebuild, and a leftover
				-- request would pop the menu open at some later rebuild.
				if actions.moveTimer(t, delta) then
					o.moved()
				end
			end), { width = halfW, height = MENU_ITEM_H, iconSize = 16, inline = inline })
			b:SetDisabled(disabled)
		end
		local back = o.oneColumn and id.Sprite.RS3_ICON_DIRECTION_UP_32PX_2 or id.Sprite.RS3_ICON_DIRECTION_LEFT_32PX_2
		local forward = o.oneColumn and id.Sprite.RS3_ICON_DIRECTION_DOWN_32PX_2 or id.Sprite.RS3_ICON_DIRECTION_RIGHT_32PX_2
		move(back, -1, o.index == 1, false)
		move(forward, 1, o.index == o.count, true)
	end
	return m
end

-- The header's layout menu at x, y on `layer`: the layouts, the current one
-- (`spec`, a Layout.LAYOUTS entry) greyed out, and the Compact checkbox. `close()`
-- closes this menu. Returns the menu's panel.
---@return PrettyUI.Panel
function M.layouts(app, layer, x, y, spec, close)
	local actions = app.actions
	-- The checkbox row is a little shorter than a button's.
	local m = newPanel(layer, x, y, M.LAYOUT_MENU_W, #Layout.LAYOUT_CHOICES + 1)
	local itemW = M.LAYOUT_MENU_W - 2 * PANEL_BORDER - 2 * MENU_PAD
	for _, choice in ipairs(Layout.LAYOUT_CHOICES) do
		local key = choice.key
		-- Runs as PrettyUI: defer, then close the menu (it holds this button).
		local b = m:AddSimpleButton(choice.label, app.defer(function()
			close()
			actions.setOverlayLayout(key)
		end), { width = itemW })
		b:SetDisabled(key == spec.base)
	end
	m:AddCheckboxButton({ { text = "Compact", value = "compact", selected = spec.compact == true } }, {
		onChange = app.defer(function(_, _, _, selected)
			close()
			actions.setOverlayCompact(selected)
		end),
	})
	return m
end

return M
