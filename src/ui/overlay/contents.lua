-- src/ui/overlay/contents.lua — What scrolls in the overlay: its timers' cells, the
-- notice line under them, the "No timers yet" text, and the click catcher behind
-- them all.
--
-- Built into the panel's scrolling content with each panel and gone with it
-- (src/ui/overlay/overlay.lua rebuilds the whole panel when the timers change:
-- PrettyUI can't clear a panel, nor change its content height once made). The
-- panel decides the layout, the columns, and where the first line starts, and
-- sizes itself from the same arithmetic (src/ui/overlay/layout.lua); this places
-- the parts for a width, and refreshes and pulses the cells. Each cell is
-- src/ui/overlay/cells.lua.

local textfit = require("src/ui/common/textfit")
local Layout = require("src/ui/overlay/layout") -- the layouts, and how cells fit a width
local Cells = require("src/ui/overlay/cells") -- one timer's cell
local Components = require("src/ui/overlay/components") -- native components and labels
local InfoIcon = require("src/ui/common/info_icon") -- the notice line's (i), carrying its tooltip

local M = {}

local native, text = Components.native, Components.text

local PAD = Layout.PAD
local ROW_GAP = Layout.ROW_GAP
local CELL_GAP = Layout.CELL_GAP
local LAYOUTS = Layout.LAYOUTS
local linesHeight, perLineFor, cellWidth = Layout.linesHeight, Layout.perLineFor, Layout.cellWidth
local cardWidth, packCards = Layout.cardWidth, Layout.packCards

M.NOTICE_H = 20 -- the notice line under the cells (the time, or the game clock hidden)
local NOTICE_ICON_GAP = 4 -- between the notice and its (i)

-- The contents for one overlay. `host` lends the overlay's own parts, and is what
-- each cell borrows too (src/ui/overlay/cells.lua):
--   app: timers, and what the cells read
--   button(parent, sprite, tip, action, keepMenu), delayedTip(target, parent, text),
--   forwardsWheel(component): as for the cells
--   closesMenu(component): a click on it closes the open menu
--   addTooltip(handle): a Tooltip.attach handle, destroyed with the panel
--   toggleMenu(t), menuOpenFor(t): a timer's action menu
function M.create(host)
	local app = host.app

	local catcher ---@type ui.Layer? behind the cells: takes the clicks nothing else does (closes a menu)
	local emptyText -- "No timers yet...", with none
	local notice ---@type { label: table, icon: ui.Sprite, text: string }? the notice line under the cells
	local cells = {} -- per timer: its cell (src/ui/overlay/cells.lua)
	local layoutName = "list" -- as built
	local columns = 1 -- the list's columns, as built
	local listTop = PAD -- the first line of cells, as built

	return {
		-- First, behind everything (the band included, should it share `content`): a
		-- click anywhere on the overlay that no button takes closes the action menu.
		-- Cells and labels are clickthrough, so their clicks land here. (The game API
		-- has no global click event.)
		buildCatcher = function(content)
			catcher = native(ui.Layer, content)
			catcher:SetPos(0, 0)
			catcher.clickthrough = false
			host.closesMenu(catcher)
			host.forwardsWheel(catcher)
		end,
		---@class ContentsOptions
		---@field layoutName string
		---@field columns integer
		---@field listTop number
		---@field listH number the lines' height
		---@field showHeader boolean (the empty text's wording)
		---@field notice Notice? the notice line, if any

		-- Then the rest, in the scrolling `content`.
		---@param opts ContentsOptions
		build = function(content, opts)
			layoutName, columns, listTop = opts.layoutName, opts.columns, opts.listTop
			if #app.timers == 0 then
				emptyText = text(content, PAD, listTop + 4, 20, 20, Components.TEXT_PAUSED)
				emptyText.content = opts.showHeader and "No timers yet. Click + to add one."
					or "No timers yet. Add one from the plugin window."
			end
			local spec = LAYOUTS[layoutName]
			for _, t in ipairs(app.timers) do
				cells[t] = Cells.build(host, content, t, spec)
			end
			local shown = opts.notice
			if shown then
				-- src/time/sync.lua sets timeStatus and clockStale, and asks for a rebuild
				-- when they change.
				local label = text(content, PAD, listTop + opts.listH + ROW_GAP, 20, M.NOTICE_H, Components.TEXT_DONE)
				label.enabled = true -- a click on it closes a menu, as anywhere on the overlay
				host.closesMenu(label)
				host.forwardsWheel(label)
				-- The tooltip goes on an (i) after the text (placed by layout()), as in the
				-- plugin window: hovering plain text for one isn't obvious.
				local icon = native(ui.Sprite, content)
				icon.spriteID = InfoIcon.SPRITE
				icon:SetSize(InfoIcon.SIZE, InfoIcon.SIZE)
				icon.enabled = true -- receive hover, for the tooltip
				host.closesMenu(icon) -- the tooltip makes it take clicks
				host.forwardsWheel(icon)
				host.addTooltip(prettyui.Tooltip.attach(icon, content, { text = shown.tip, placement = "above" }))
				notice = { label = label, icon = icon, text = shown.text }
			end
		end,
		built = function()
			return catcher ~= nil
		end,
		-- Place everything for `innerWidth` (inside the padding, clear of the
		-- scrollbar), the scrolling content `contentH` tall.
		layout = function(innerWidth, contentH)
			if not catcher then
				return
			end
			catcher:SetSize(innerWidth + 2 * PAD, contentH)
			if emptyText then
				emptyText:SetSize(innerWidth, 20)
			end
			-- Cells in lines, as many per line as fit, left to right then the next line
			-- (once the columns are full, adding a timer never moves the others); cards
			-- at their own widths.
			local spec = LAYOUTS[layoutName]
			local per, lines, pillX, pillLine
			if spec.fitsNames then
				pillX, pillLine, lines = packCards(innerWidth, #app.timers, spec.minW)
			else
				per = perLineFor(layoutName, innerWidth, #app.timers, columns)
				lines = math.max(1, math.ceil(#app.timers / per))
			end
			if notice then
				-- Under the last line: a width drag can change the number of lines.
				local y = listTop + linesHeight(layoutName, lines) + ROW_GAP
				notice.label:SetPos(PAD, y)
				-- Its (i) right after the text, which is cut to leave room for it.
				local textW = innerWidth - InfoIcon.SIZE - NOTICE_ICON_GAP
				local fitted = textfit.fit(notice.text, textW)
				notice.label:SetSize(textW, M.NOTICE_H)
				notice.label.content = fitted
				local shownW = math.min(textW, textfit.width(fitted) or textW)
				notice.icon:SetPos(PAD + shownW + NOTICE_ICON_GAP, y + (M.NOTICE_H - InfoIcon.SIZE) // 2)
			end
			local cellW, h = per and cellWidth(innerWidth, per), spec.h
			for i, t in ipairs(app.timers) do
				local cell = cells[t]
				if cell then
					local w, x, line
					if pillX then
						w, x, line = cardWidth(i, innerWidth, spec.minW), PAD + pillX[i], pillLine[i]
					else
						local column = (i - 1) % per
						line = (i - 1) // per
						w, x = cellW, PAD + column * (cellW + CELL_GAP)
					end
					Cells.place(cell, t, x, listTop + line * (h + CELL_GAP), w, h)
				end
			end
		end,
		-- Timer `t`'s cell (its anchorX, anchorY place its menu), nil if it has none.
		cellOf = function(t)
			return cells[t]
		end,
		-- Update every cell in place (src/ui/overlay/cells.lua): name, countdown,
		-- progress fill, colours, buttons, and a compact cell's tooltip. With
		-- `keepTime`, the countdowns (and compact tooltips) stay as last shown.
		refresh = function(keepTime)
			for _, t in ipairs(app.timers) do
				local cell = cells[t]
				if cell then
					Cells.refresh(cell, t, app, keepTime)
				end
			end
		end,
		-- Every couple of ticks: a running cell's fill as far as it has got, and a
		-- finished (or ALARM), pulsing cell's a step further through its pulse.
		animate = function()
			for _, t in ipairs(app.timers) do
				local cell = cells[t]
				if cell then
					Cells.bar(cell, t)
					Cells.pulse(cell, t, app)
				end
			end
		end,
		-- Forget the contents (destroyed with the panel: all of it is in its content).
		take = function()
			catcher, emptyText, notice, cells = nil, nil, nil, {}
		end,
	}
end

return M
