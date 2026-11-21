-- src/overlay.lua — The always-visible timers overlay (PrettyUI standalone Panel).
--
-- A semi-transparent PrettyUI Panel on the plugin build layer. Hold Alt and
-- drag anywhere on it to move it; drag its left or right edge to resize it
-- (width only). Position and width are saved. A header (which the plugin window
-- can hide) holds the title and Add / Hide buttons; below it, one cell per timer,
-- laid out as the plugin window chooses (overlaySettings.layout):
--
--   column   one full-width row each, countdown centred as in Alt1:
--              [fill....] Name ...        12:34              (||) (:)
--   multi    the same rows, split into side-by-side columns (each at least
--            COLUMN_MIN_W wide) once the overlay is wide enough; filled down
--            the first column, then the next
--   row      cards side by side, wrapping onto new lines:
--              [Name ...        (||)]  [Name ...        (||)]
--              [12:34            (:)]  [PAUSED           (:)]
--   compact  small pills, just the name over the fill; details in a tooltip:
--              [Herb r...] [Farm run] [Bird h...]
--
-- In column, multi and row, the first button pauses / resumes (restarts once done) and the
-- second opens a small action menu under it: Restart, Edit, Delete, and Up / Down
-- to reorder (with more than one timer). A pill has no buttons: clicking it opens
-- the menu, which then also has Pause / Resume. A click anywhere else on the
-- overlay closes the menu.
--
-- Rows are hand-built from native components (like Chore Tracker's rows),
-- because PrettyUI has no progress bar and its flow rows can't layer a fill
-- behind text. Buttons are PrettyUI SpriteButtons with tooltips. The action
-- menu is a second, small PrettyUI Panel on the plugin layer (PrettyUI's
-- MiniMenu only extends the game's right-click menu).
--
-- The panel is rebuilt (destroyed and recreated) when the set of timers changes.
-- A resize only repositions the existing parts (layout()), so the drag isn't
-- interrupted; in multi, row and compact, if the number of cells per line changes,
-- it is rebuilt once the drag ends (the height follows the number of lines). refresh()
-- updates the cells in place every 500 ms.

local textfit = require("src/textfit")

local M = {}

-- Layout, in interface units.
local DEFAULT_WIDTH = 300
M.DEFAULT_WIDTH = DEFAULT_WIDTH
local MIN_WIDTH = 220
local PAD = 4 -- inset of rows inside the panel content (sides, bottom, top without header)
local HEADER_TOP = 2 -- header title and buttons, from the top
local HEADER_H = 26
local ROW_H = 28
local ROW_GAP = 4
local BTN = 20
local BTN_GAP = 2
-- The countdown cell (centred in column rows) is as wide as its own text, so the
-- name beside it gets the rest; at least as wide as "00:00". Measured with every
-- digit as "0" (digits differ in width in the game font), so it only changes with
-- the format ("1h 00:00" -> "59:59"), not every second, and the name's cut-off
-- doesn't jitter. Widths are cached per shape.
local TIME_MIN_SAMPLE = "00:00"
local TIME_W_FALLBACK = 96 -- when the font can't be measured
local timeWidths = {} ---@type table<string, integer>
local function timeWidth(text)
	local shape = (text:gsub("%d", "0"))
	local w = timeWidths[shape]
	if not w then
		local measured, least = textfit.width(shape), textfit.width(TIME_MIN_SAMPLE)
		if not measured or not least then
			return TIME_W_FALLBACK
		end
		w = math.ceil(math.max(measured, least)) + 8
		timeWidths[shape] = w
	end
	return w
end
local WARN_H = 20 -- the "game clock hidden" line under the rows
local WARN_TEXT = "Game clock hidden: time away won't count"
local WARN_TIP = "The game only updates its clock while the clock is shown, so time spent"
	.. " logged out can't be counted. Show it in Settings > Interfaces > Game Clock."
-- Cells per layout: a fixed width `w`, or `minW` (stretched to fill: as many per
-- line as fit), or neither (one per line, full width); and how many lines show
-- before the overlay scrolls. `down`: fill each column before the next.
local CELL_GAP = 4
local COLUMN_MIN_W = 220
local LAYOUTS = {
	column = { h = ROW_H, maxLines = 8 },
	multi = { minW = COLUMN_MIN_W, h = ROW_H, maxLines = 8, down = true },
	row = { w = 136, h = 44, maxLines = 4 }, -- two per line at the default width
	compact = { w = 88, h = 22, maxLines = 6 }, -- three per line at the default width
}
-- The layout choices, in the order offered (plugin window and the header's menu),
-- and the tooltip that explains them (<br> breaks lines in game text, as in
-- PrettyUI's own tooltips).
M.LAYOUT_CHOICES = {
	{ key = "column", label = "Column (single)" },
	{ key = "multi", label = "Column (multi)" },
	{ key = "row", label = "Row" },
	{ key = "compact", label = "Row (compact)" },
}
M.LAYOUT_TIP = "- Column (single): one full-width line per timer"
	.. "<br>- Column (multi): the same lines, in side-by-side columns when the overlay is wide"
	.. "<br>- Row: cards side by side, wrapping onto new lines"
	.. "<br>- Row (compact): small pills with just the name; hover for the time, click for actions"
local LAYOUT_MENU_W = 150
local SCROLLBAR = 18 -- PrettyUI's scrollbar (16) and its gap (2), taken from the content width
local BG_ALPHA = 0.6
local PANEL_BORDER = 4 -- PrettyUI Panel frame; content starts inside it
local MENU_W = 110
local MENU_PAD = 6
local MENU_ITEM_H = 24 -- PrettyUI SimpleButton text height
local MENU_GAP = 4
-- Menu height for `lines` lines of items.
local function menuHeight(lines)
	return 2 * PANEL_BORDER + 2 * MENU_PAD + lines * MENU_ITEM_H + (lines - 1) * MENU_GAP
end
local HOOK_ID = "persistenttimers"
-- Finished-timer pulse: a smooth swing between two ambers, one cycle every
-- PULSE_SECONDS (0.5 Hz: noticeable, far below flashing rates), updated every
-- PULSE_EVERY ticks.
local PULSE_SECONDS = 2
local PULSE_EVERY = 2

-- Colours, 0xRRGGBBAA. TEXT is PrettyUI's default body colour.
local TEXT = 0xE7D7B0FF
local TEXT_PAUSED = 0x9A8F78FF
local TEXT_DONE = 0xFFC04DFF
local TITLE = 0xD2A84EFF
local TRACK = 0x00000080
local FILL_RUNNING = 0x2F5F7FCC
local FILL_PAUSED = 0x4A4A4ACC
local FILL_DONE = 0x7A5A14CC
local FILL_DONE_BRIGHT = 0xD9A030CC -- the pulse's bright end
local ROW_BORDER = 0x8A7650C0 -- thin outline around each row

-- A native component under a PrettyUI host. NewComponent applies PrettyUI's
-- component-ID guards; older PrettyUI (1.2.0) lacks it, so fall back to raw.
local function native(kind, parent)
	if prettyui.NewComponent then
		return prettyui.NewComponent(kind, parent)
	end
	return kind.new(parent)
end

local function rect(parent, rgba)
	local r = native(ui.Rectangle, parent)
	r.fill = true
	r.rgba = rgba
	r.clickthrough = true
	return r
end

local function text(parent, x, y, w, h, colour, align)
	return prettyui.Text.new(parent, {
		text = "",
		x = x,
		y = y,
		width = w,
		height = h,
		colour = colour,
		font = id.Font[textfit.FONT_NAME],
		maxLines = 1,
		alignHorizontal = align,
	})
end

-- Mix two 0xRRGGBBAA colours: f = 0 gives a, 1 gives b.
local function mix(a, b, f)
	local out = 0
	for shift = 24, 0, -8 do
		local ca, cb = (a >> shift) & 0xFF, (b >> shift) & 0xFF
		out = out | (math.floor(ca + (cb - ca) * f + 0.5) << shift)
	end
	return out
end

-- Width-only resizing. PrettyUI places all twelve resize handles (edges and both
-- arms of each corner) whatever the min/max sizes, so the top, bottom and corners
-- showed resize cursors that couldn't do anything. PrettyUI's handle geometry is
-- kept (it re-places handles every tick); only what each handle does changes:
--   * top/bottom edges and their corner arms ("n", "s", "*_h"): clickthrough, so
--     they show no cursor and can't be grabbed;
--   * the corner arms on the left/right edges ("*_v"): the horizontal cursor. With
--     the height fixed, dragging one only changes the width, like the side edges.
-- PrettyUI resets a handle's clickthrough and cursor only when it enables or
-- disables it, so this re-applies just then, not every tick. Relies on PrettyUI
-- 1.3.0 internals (panel.dockResize and its handles); skipped if they aren't there.
local function setCursor(component, cursor)
	local cursorID = type(cursor) == "number" and cursor or cursor and cursor.id
	if not cursorID then
		return
	end
	pcall(function() -- as PrettyUI's Cursor.apply does
		component.opConfig:ClearOpCursors()
		component.cursorConfig.mouseOverCursor = cursorID
		component.opConfig:SetOpCursor(0, cursorID)
	end)
end

local function horizontalResizeOnly(p)
	local resize = p.dockResize
	if not (resize and resize.handles and resize._Refresh) then
		return
	end
	local horizontal = config.Cursor and config.Cursor.TOPLEVEL_V2_SCALE_HORZ
	local adjustedFor = {} -- handle key -> the enabled state last adjusted for
	local base = resize._Refresh
	resize._Refresh = function(self, raise)
		base(self, raise)
		for key, handle in pairs(self.handles or {}) do
			local enabled = handle.enabled == true
			if adjustedFor[key] ~= enabled then
				adjustedFor[key] = enabled
				if enabled and key ~= "e" and key ~= "w" then
					if key:sub(-2) == "_v" then
						setCursor(handle, horizontal)
					else
						handle.clickthrough = true
					end
				end
			end
		end
	end
	resize:Refresh()
end

-- No maximum of our own: as wide as the screen (the layer) allows. Multi adds a
-- column every COLUMN_MIN_W or so, row and compact fit more cards per line.
local function clampWidth(w, screenWidth)
	local width = math.max(MIN_WIDTH, math.floor(tonumber(w) or DEFAULT_WIDTH))
	if type(screenWidth) == "number" and screenWidth >= MIN_WIDTH then
		width = math.min(width, screenWidth)
	end
	return width
end

local function layoutOf(settings)
	return LAYOUTS[settings.layout] and settings.layout or "column"
end

-- Cells that fit on one line of `inner` width (column: always one).
local function perLine(name, inner)
	local spec = LAYOUTS[name]
	local w = spec.w or spec.minW
	if not w then
		return 1
	end
	return math.max(1, (inner + CELL_GAP) // (w + CELL_GAP))
end

-- Cells per line for `count` timers. Multi fills each column top to bottom, so
-- it uses only as many columns as that takes (3 timers never get 4 columns, nor 5
-- timers 4 with one empty); stretched (cellWidth), they fill the width.
local function perLineFor(name, inner, count)
	local per = perLine(name, inner)
	if LAYOUTS[name].down and count > 0 then
		per = math.ceil(count / math.ceil(count / per))
	end
	return per
end

-- A cell's width: fixed, or the line's width shared out (column, multi).
local function cellWidth(name, inner, per)
	local spec = LAYOUTS[name]
	return spec.w or (inner - (per - 1) * CELL_GAP) // per
end

-- Height of `lines` lines of cells, with gaps between (not after).
local function linesHeight(name, lines)
	lines = math.max(lines, 1)
	return lines * LAYOUTS[name].h + (lines - 1) * CELL_GAP
end

-- How `count` cells fit a panel `width` wide: the width cells get (the content
-- less PAD each side, and less the scrollbar when there are too many lines), cells
-- per line, lines, and whether it scrolls. Build, layout and the resize check all
-- use this, so they agree. PrettyUI's panel.contentWidth doesn't take the
-- scrollbar off, so it isn't used for this.
local function fit(name, width, count)
	local inner = width - 2 * PANEL_BORDER - 2 * PAD
	local per = perLineFor(name, inner, count)
	local lines = math.max(1, math.ceil(count / per))
	local scrolls = lines > LAYOUTS[name].maxLines
	if scrolls then
		inner = inner - SCROLLBAR
		per = perLineFor(name, inner, count)
		lines = math.max(1, math.ceil(count / per))
	end
	return inner, per, lines, scrolls
end

-- app fields used:
--   timers, Timers, overlaySettings ({ x, y, width, visible, showHeader }), layer() -> parent
--   clockStale: show the "game clock hidden" warning
--   defer(fn)
--   actions: openEditor(t?), togglePause(t), restart(t), confirmDelete(t),
--            moveTimer(t, delta), setOverlayVisible(bool), setOverlayLayout(key),
--            saveOverlay()
function M.create(app)
	local Timers = app.Timers
	local actions = app.actions

	local panel ---@type prettyui.Panel?
	local buttons = {} ---@type prettyui.SpriteButton[] destroyed with the panel
	local tooltips = {} -- Tooltip.attach handles, destroyed with the panel
	local header -- { catcher, title, hideBtn, plusBtn, empty? }
	-- Per timer: { layer, track, fill, border, name, time?, mainBtn?, menuBtn?, tip?,
	-- w, h (cell size), anchorX, anchorY (bottom-right of what the menu drops from),
	-- nameW, shown* }
	local rows = {}
	local layoutName = "column" -- the layout the panel was built with
	local builtPerLine = 1 -- cells per line it was built for
	local builtScrolls = false -- whether it was built with a scrollbar
	local innerWidth = DEFAULT_WIDTH - 2 * PANEL_BORDER - 2 * PAD
	local contentH = 0
	local dirty = false -- rebuild requested (deferred to the next tick)
	local resized = false -- the panel's width changed; lay out on the next tick
	local saveIn = 0 -- ticks until the new width is saved (0 = nothing pending)
	local tickCount = 0
	local reopenMenuFor ---@type Timer? reopen the menu for this timer after a rebuild
	local menu ---@type { panel: prettyui.Panel, timer: Timer?, layout: boolean? }? the open menu (a timer's actions, or layouts)
	-- How far the panel's content is scrolled: the header and cells scroll with it,
	-- so menus dropped from them move up by this much.
	local function scrollOffset()
		return panel and panel.dock and panel.dock.scroll and panel.dock.scroll.scrollY or 0
	end
	local toggleMenu -- forward: rows' menu buttons call it
	local toggleLayoutMenu -- forward: the header's layout button calls it
	local refresh -- forward

	local function closeMenu()
		if menu then
			local m = menu
			menu = nil
			m.panel:Destroy()
		end
	end

	-- Close the action menu on a click on `component` (deferred: it may run as
	-- PrettyUI). Returns true so later listeners on it still run.
	local closeMenuLater = app.defer(closeMenu)
	local function closesMenu(component)
		component:Subscribe(ui.Hook.ONCLICK, HOOK_ID, function()
			closeMenuLater()
			return true
		end)
	end

	-- `parent` must be a PrettyUI content container (the panel's content): the
	-- button's tooltip builds its own container there, which PrettyUI refuses
	-- inside a plain native layer such as a row. The action runs deferred
	-- (app.defer) and closes the action menu first, unless `keepMenu`.
	-- layout() places it.
	local function button(parent, sprite, tooltip, action, keepMenu)
		local run = function()
			if not keepMenu then
				closeMenu()
			end
			action()
		end
		local b = prettyui.SpriteButton.new(parent, sprite, app.defer(run), {
			size = BTN,
			-- Above, so it doesn't cover the row's name and time. PrettyUI falls back
			-- to another side when there's no room. Later SetTooltip(string) calls
			-- only change the text, so the placement stays.
			tooltip = { text = tooltip, placement = "above" },
		})
		buttons[#buttons + 1] = b
		return b
	end

	local function destroyPanel()
		closeMenu()
		for _, b in ipairs(buttons) do
			b:Destroy()
		end
		buttons = {}
		for _, tip in ipairs(tooltips) do
			tip:Destroy()
		end
		tooltips = {}
		rows = {}
		header = nil
		resized = false
		if panel then
			panel:Destroy()
			panel = nil
		end
	end

	-- A cell's countdown text, as Alt1 showed it: PAUSED / DONE / the time left.
	local function statusOf(t)
		return Timers.isPaused(t) and "PAUSED" or t.remaining <= 0 and "DONE" or Timers.countdownLabel(t.remaining)
	end

	-- Column and multi rows: centre the countdown at its text's width and return the
	-- name's width, the room left of it.
	local function placeTime(r, status)
		local tw = timeWidth(status)
		local centre = r.w // 2
		r.time:SetPos(centre - tw // 2, 4)
		r.time:SetSize(tw, 20)
		r.timeW = tw
		return math.max(20, centre - tw // 2 - 10)
	end

	-- Position everything for the panel's current width (at build and after a resize).
	local function layout()
		if not panel or not header then
			return
		end
		-- The panel keeps the scrollbar it was built with until the next build (the
		-- height, and so whether it scrolls, only changes there); cells keep clear of it.
		innerWidth = panel.width - 2 * PANEL_BORDER - 2 * PAD - (builtScrolls and SCROLLBAR or 0)
		header.catcher:SetSize(innerWidth + 2 * PAD, contentH)
		local x = PAD + innerWidth - BTN
		if header.hideBtn then
			header.hideBtn.root:SetPos(x, HEADER_TOP)
			header.plusBtn.root:SetPos(x - BTN - BTN_GAP * 2, HEADER_TOP)
			header.layoutBtn.root:SetPos(x - 2 * (BTN + BTN_GAP * 2), HEADER_TOP)
		end
		if header.empty then
			header.empty:SetSize(innerWidth, 20)
		end
		if header.warning then
			header.warning:SetSize(innerWidth, WARN_H)
			header.warning.content = textfit.fit(WARN_TEXT, innerWidth)
		end

		-- Cells in lines, as many per line as fit (column: one, full width); multi
		-- fills each column top to bottom before the next.
		local spec = LAYOUTS[layoutName]
		local per = perLineFor(layoutName, innerWidth, #app.timers)
		local lines = math.max(1, math.ceil(#app.timers / per))
		local w, h = cellWidth(layoutName, innerWidth, per), spec.h
		for i, t in ipairs(app.timers) do
			local r = rows[t]
			if r then
				local col, line = (i - 1) % per, (i - 1) // per
				if spec.down then
					col, line = (i - 1) // lines, (i - 1) % lines
				end
				local x = PAD + col * (w + CELL_GAP)
				local y = header.top + line * (h + CELL_GAP)
				r.w, r.h = w, h
				r.layer:SetPos(x, y)
				r.layer:SetSize(w, h)
				r.track:SetSize(w, h)
				r.border:SetSize(w, h)
				local nameW
				if layoutName == "column" or layoutName == "multi" then
					nameW = placeTime(r, statusOf(t))
				elseif layoutName == "row" then
					-- Two lines, each with one button on the right: the name beside the
					-- pause / restart button, the countdown beside the menu button.
					nameW = w - 12 - BTN - 4
					r.time:SetSize(w - 12 - BTN - 4, 20)
				else
					nameW = w - 8
				end
				r.name:SetSize(nameW, 20)
				if r.mainBtn and layoutName == "row" then
					-- Stacked on the right: pause / restart by the name, the menu below.
					local btnX = x + w - BTN - 4
					r.mainBtn.root:SetPos(btnX, y + 2)
					r.menuBtn.root:SetPos(btnX, y + 22)
					r.anchorX, r.anchorY = btnX + BTN, y + 22 + BTN
				elseif r.mainBtn then
					local btnX = x + w - 2 * BTN - BTN_GAP - 4
					local btnY = y + (h - BTN) // 2
					r.mainBtn.root:SetPos(btnX, btnY)
					r.menuBtn.root:SetPos(btnX + BTN + BTN_GAP, btnY)
					r.anchorX, r.anchorY = btnX + 2 * BTN + BTN_GAP, btnY + BTN
				else
					r.anchorX, r.anchorY = x + w, y + h
				end
				if r.nameW ~= nameW then
					r.nameW = nameW
					r.shownName = nil -- re-fit the name to the new width
				end
			end
		end
	end

	local function buildHeader(content)
		local title = text(content, PAD, HEADER_TOP, 100, 20, TITLE) -- clear of the header buttons
		title.content = "TIMERS"
		title.enabled = true -- receive hover, for the tooltip (as prettyui.Text does)
		closesMenu(title) -- the tooltip makes it take clicks
		-- Above the title: left-aligned with it, just above the panel's top edge.
		tooltips[#tooltips + 1] = prettyui.Tooltip.attach(title, content, {
			text = "Hold Alt and drag to move. Drag the left or right edge to resize.",
			placement = "above",
		})
		header.title = title
		header.hideBtn = button(content, "HIDE", "Hide (show again from the plugin's ribbon window)", function()
			actions.setOverlayVisible(false)
		end)
		header.plusBtn = button(content, "PLUS", "Add timer", function()
			actions.openEditor(nil)
		end)
		-- The layout choice, as in the plugin window: a menu of the four under the icon.
		local listLike = layoutName == "column" or layoutName == "multi"
		header.layoutBtn = button(content, listLike and "LIST_LAYOUT" or "GRID_LAYOUT",
			"Layout<br>" .. M.LAYOUT_TIP, function()
				toggleLayoutMenu()
			end, true)
	end

	-- One timer's cell for the current layout; layout() places and sizes it.
	local function buildCell(content, t)
		local cell = native(ui.Layer, content)
		cell.clickthrough = true

		local track = rect(cell, TRACK)
		local fill = rect(cell, FILL_RUNNING)
		local border = rect(cell, ROW_BORDER)
		border.fill = false -- outline, drawn inward
		border.outlineThickness = 1

		local r = { layer = cell, track = track, fill = fill, border = border }
		if layoutName == "compact" then
			r.name = text(cell, 4, 1, 20, 20, TEXT)
			r.name.clickthrough = true
			-- No buttons: the pill takes the click (opens the menu) and shows the
			-- details in a tooltip, which refresh() keeps up to date.
			cell.clickthrough = false
			local openMenu = app.defer(function()
				toggleMenu(t)
			end)
			cell:Subscribe(ui.Hook.ONCLICK, HOOK_ID, function()
				openMenu()
				return true
			end)
			r.tip = prettyui.Tooltip.attach(cell, content, { text = Timers.displayName(t), placement = "above" })
			tooltips[#tooltips + 1] = r.tip
		else
			if layoutName == "column" or layoutName == "multi" then
				r.name = text(cell, 6, 4, 20, 20, TEXT)
				r.time = text(cell, 0, 4, TIME_W_FALLBACK, 20, TEXT, ui.AlignMode.CENTRE) -- sized by layout()
			else -- row: name over the countdown
				r.name = text(cell, 6, 2, 20, 20, TEXT)
				r.time = text(cell, 6, 22, 20, 20, TEXT)
			end
			-- Let clicks on the labels through to the catcher (closes the action menu).
			r.name.clickthrough = true
			r.time.clickthrough = true
			-- Buttons go on the panel content, not the cell (see button()).
			-- Pause / resume, or restart once done (refresh() keeps the icon in step).
			r.mainBtn = button(content, "PAUSE", "Pause", function()
				if t.remaining <= 0 then
					actions.restart(t)
				else
					actions.togglePause(t)
				end
			end)
			r.menuBtn = button(content, "MENU", "More actions", function()
				toggleMenu(t)
			end, true)
		end
		rows[t] = r
	end

	-- Open the action menu under a cell's menu button (or under the pill), or close
	-- it if it is open for that timer.
	toggleMenu = function(t)
		local wasFor = menu and menu.timer
		closeMenu()
		local row = rows[t]
		local layer = app.layer()
		if wasFor == t or not row or not panel or not layer then
			return
		end
		local x = panel.root.x + PANEL_BORDER + row.anchorX - MENU_W -- right edges line up
		local y = panel.root.y + PANEL_BORDER + row.anchorY + 2 - scrollOffset()
		local index, count = 0, #app.timers
		for i, other in ipairs(app.timers) do
			if other == t then
				index = i
			end
		end
		local reorder = count > 1
		-- Pills have no pause button, so their menu has Pause / Resume (not once done:
		-- Restart covers that).
		local pauseItem = layoutName == "compact" and t.remaining > 0
		local lines = 3 + (reorder and 1 or 0) + (pauseItem and 1 or 0)
		local m = prettyui.Panel.new(layer, {
			categoryID = "auto",
			x = x,
			y = y,
			width = MENU_W,
			height = menuHeight(lines),
			backgroundAlpha = 0.95,
			scrollable = false,
			respectInterfaceLock = false,
			layout = { padding = MENU_PAD, startY = MENU_PAD, rowGap = MENU_GAP },
		})
		menu = { panel = m, timer = t }
		local itemW = MENU_W - 2 * PANEL_BORDER - 2 * MENU_PAD
		local function item(label, action)
			-- Runs as PrettyUI: defer, then close the menu (it holds this button).
			m:AddSimpleButton(label, app.defer(function()
				closeMenu()
				action(t)
			end), { width = itemW })
		end
		if pauseItem then
			item(Timers.isPaused(t) and "Resume" or "Pause", actions.togglePause)
		end
		item("Restart", actions.restart)
		item("Edit", actions.openEditor)
		item("Delete", actions.confirmDelete)
		if reorder then
			-- Up and Down share a line. The menu reopens under the moved timer, so it
			-- can be moved again straight away.
			local halfW = (itemW - MENU_GAP) // 2
			-- A number makes SimpleButton draw that sprite as a centred icon: the game's
			-- direction arrows (the ones PrettyUI's ARROW_UP / ARROW_DOWN buttons use).
			local function move(icon, tip, delta, disabled, inline)
				local b = m:AddSimpleButton(icon, app.defer(function()
					closeMenu()
					-- Only when it moved: no move means no rebuild, and a leftover
					-- request would pop the menu open at some later rebuild.
					if actions.moveTimer(t, delta) then
						reopenMenuFor = t
					end
				end), { width = halfW, height = MENU_ITEM_H, iconSize = 16, inline = inline, tooltip = tip })
				b:SetDisabled(disabled)
			end
			move(id.Sprite.RS3_ICON_DIRECTION_UP_32PX_2, "Move up", -1, index == 1, false)
			move(id.Sprite.RS3_ICON_DIRECTION_DOWN_32PX_2, "Move down", 1, index == count, true)
		end
	end

	-- The header's layout menu: the four layouts under the icon, the current one
	-- greyed out; closed again by the icon, a choice, or a click elsewhere.
	toggleLayoutMenu = function()
		local wasOpen = menu and menu.layout
		closeMenu()
		local layer = app.layer()
		if wasOpen or not panel or not header or not header.layoutBtn or not layer then
			return
		end
		local btnRoot = header.layoutBtn.root
		local x = panel.root.x + PANEL_BORDER + btnRoot.x + BTN - LAYOUT_MENU_W -- right edges line up
		local y = panel.root.y + PANEL_BORDER + btnRoot.y + BTN + 2 - scrollOffset()
		local m = prettyui.Panel.new(layer, {
			categoryID = "auto",
			x = x,
			y = y,
			width = LAYOUT_MENU_W,
			height = menuHeight(#M.LAYOUT_CHOICES),
			backgroundAlpha = 0.95,
			scrollable = false,
			respectInterfaceLock = false,
			layout = { padding = MENU_PAD, startY = MENU_PAD, rowGap = MENU_GAP },
		})
		menu = { panel = m, layout = true }
		local itemW = LAYOUT_MENU_W - 2 * PANEL_BORDER - 2 * MENU_PAD
		for _, choice in ipairs(M.LAYOUT_CHOICES) do
			local key = choice.key
			-- Runs as PrettyUI: defer, then close the menu (it holds this button).
			local b = m:AddSimpleButton(choice.label, app.defer(function()
				closeMenu()
				actions.setOverlayLayout(key)
			end), { width = itemW })
			b:SetDisabled(key == layoutName)
		end
	end

	local function build()
		dirty = false
		closeMenu()
		-- Keep the old panel until the new one exists. PrettyUI drops its per-tick
		-- Logic subscriptions (resize handles, Alt-drag) when its last panel is
		-- destroyed and re-adds them for the next; we rebuild inside our own Logic
		-- tick, and a subscription dropped and re-added under the same name during
		-- one dispatch is lost for good (UberMouse/rsplugins docs/api-concepts.md,
		-- "Dispatch edge cases"). Lost, the resize edges stayed hidden and Alt-drag
		-- stopped after a rebuild.
		local old = { panel = panel, buttons = buttons, tooltips = tooltips }
		panel, buttons, tooltips, rows, header, resized = nil, {}, {}, {}, nil, false
		local function dropOld()
			for _, b in ipairs(old.buttons) do
				b:Destroy()
			end
			for _, tip in ipairs(old.tooltips) do
				tip:Destroy()
			end
			if old.panel then
				old.panel:Destroy()
			end
		end

		local settings = app.overlaySettings
		local layer = app.layer()
		if not settings.visible or not layer then
			dropOld()
			return
		end

		layoutName = layoutOf(settings)
		local spec = LAYOUTS[layoutName]
		-- Drawn no wider than the screen, but the saved width stays as chosen: a game
		-- window made narrower for a while mustn't shrink the overlay for good. Only
		-- a resize by hand (applyResize) changes it.
		settings.width = clampWidth(settings.width)
		local width = clampWidth(settings.width, layer.width)
		local _, per, lines, scrolls = fit(layoutName, width, #app.timers)
		builtPerLine, builtScrolls = per, scrolls
		local listH = linesHeight(layoutName, lines)
		-- Cells start under the header, or near the top when it is hidden; PAD below
		-- the last line, like the sides.
		local top = settings.showHeader ~= false and HEADER_H or PAD
		local warnH = app.clockStale and ROW_GAP + WARN_H or 0
		contentH = top + listH + warnH + PAD
		-- The panel's height includes its frame (PANEL_BORDER top and bottom).
		local visibleH = top + linesHeight(layoutName, math.min(lines, spec.maxLines)) + warnH + PAD
			+ 2 * PANEL_BORDER

		local p = prettyui.Panel.new(layer, {
			categoryID = "auto",
			x = settings.x,
			y = settings.y,
			width = width,
			height = visibleH,
			backgroundAlpha = BG_ALPHA,
			scrollable = scrolls,
			contentHeight = contentH,
			-- Width only: the height follows the number of timers.
			resizable = true,
			minWidth = MIN_WIDTH,
			minHeight = visibleH,
			maxHeight = visibleH,
			-- Alt is already the deliberate "move" gesture, so don't also require the
			-- game's interface to be unlocked (PrettyUI's default).
			respectInterfaceLock = false,
			onPositionChange = function(_, x, y)
				settings.x, settings.y = x, y
				-- Deferred: PersistentDB fails in PrettyUI's context. The menu would be
				-- left behind where the overlay was, so close it.
				app.defer(function()
					closeMenu()
					actions.saveOverlay()
				end)()
			end,
		})
		panel = p
		horizontalResizeOnly(p)
		-- PrettyUI has no resize callback, but its resize handles call SetSize.
		-- That runs as PrettyUI, so only note it; onTick lays out and saves.
		local baseSetSize = p.SetSize
		p.SetSize = function(self, w, h)
			baseSetSize(self, w, h)
			if self == panel then
				resized = true
			end
		end

		local content = p.content
		header = { top = top }
		-- A click anywhere on the overlay that no button takes closes the action menu.
		-- Made first, so it sits behind everything; rows and labels are clickthrough,
		-- so their clicks land here. The frame's clicks reach the panel root. (The game
		-- API has no global click event.)
		local catcher = native(ui.Layer, content)
		catcher:SetPos(0, 0)
		catcher.clickthrough = false
		closesMenu(catcher)
		closesMenu(p.root)
		header.catcher = catcher

		if settings.showHeader ~= false then
			buildHeader(content)
		end
		if #app.timers == 0 then
			local empty = text(content, PAD, top + 4, 20, 20, TEXT_PAUSED)
			empty.content = settings.showHeader ~= false and "No timers yet. Click + to add one."
				or "No timers yet. Add one from the plugin window."
			header.empty = empty
		end
		for _, t in ipairs(app.timers) do
			buildCell(content, t)
		end
		if app.clockStale then
			-- main.lua sets clockStale when the game clock stops changing (hidden).
			local warn = text(content, PAD, top + listH + ROW_GAP, 20, WARN_H, TEXT_DONE)
			warn.enabled = true -- receive hover, for the tooltip
			closesMenu(warn) -- the tooltip makes it take clicks
			tooltips[#tooltips + 1] = prettyui.Tooltip.attach(warn, content, { text = WARN_TIP, placement = "above" })
			header.warning = warn
		end
		layout()
		-- contentHeight is set through the options: Panel itself has no SetContentHeight
		-- (only its inner content owners do).
		refresh()
		dropOld() -- now that the new panel holds PrettyUI's subscriptions
	end

	-- After a resize: lay the parts out again, and save the new width (and the
	-- position: dragging the left edge moves the panel) once the edge has been
	-- still for 25 ticks, rather than on every tick of the drag.
	local function applyResize()
		resized = false
		if not panel then
			return
		end
		closeMenu()
		layout()
		refresh()
		local settings = app.overlaySettings
		settings.width = panel.width
		settings.x, settings.y = panel.root.x, panel.root.y
		saveIn = 25
	end

	-- Once a resize has settled: in multi, row and compact, a different number of
	-- cells per line means a different number of lines, so rebuild to fit the height
	-- (and to add or drop the scrollbar).
	local function settledResize()
		actions.saveOverlay()
		if panel and layoutName ~= "column" then
			local _, per, _, scrolls = fit(layoutName, panel.width, #app.timers)
			if per ~= builtPerLine or scrolls ~= builtScrolls then
				dirty = true
			end
		end
	end

	-- The fill colour of a finished row: steady, or pulsing if the timer asks to.
	local function doneFill(t)
		if not t.pulse then
			return FILL_DONE
		end
		local phase = (tickCount * (1 / 50)) / PULSE_SECONDS * 2 * math.pi
		return mix(FILL_DONE, FILL_DONE_BRIGHT, (1 - math.cos(phase)) / 2)
	end

	local function pulse()
		for _, t in ipairs(app.timers) do
			local row = rows[t]
			if row and t.remaining <= 0 and t.pulse then
				row.fill.rgba = doneFill(t)
			end
		end
	end

	-- Update every cell in place: name, countdown, progress fill, colours, the
	-- pause/play button, and a pill's tooltip.
	refresh = function()
		if not panel then
			return
		end
		for _, t in ipairs(app.timers) do
			local row = rows[t]
			if row then
				local paused = Timers.isPaused(t)
				local done = t.remaining <= 0
				local status = statusOf(t)
				-- Column rows: a countdown that changed width (format, or PAUSED / DONE)
				-- is re-centred, and the name gets the room it leaves.
				if row.timeW and row.w and timeWidth(status) ~= row.timeW then
					local nameW = placeTime(row, status)
					row.name:SetSize(nameW, 20)
					if row.nameW ~= nameW then
						row.nameW = nameW
						row.shownName = nil
					end
				end

				local display = Timers.displayName(t)
				if row.shownName ~= display then -- measuring text isn't free
					row.name.content = textfit.fit(display, row.nameW)
					row.shownName = display
				end

				local colour = done and TEXT_DONE or paused and TEXT_PAUSED or TEXT
				row.name.rgba = colour
				row.fill.rgba = done and doneFill(t) or paused and FILL_PAUSED or FILL_RUNNING
				row.fill:SetSize(math.floor((row.w or innerWidth) * Timers.progress(t) + 0.5), row.h or ROW_H)
				if row.time then
					row.time.content = status
					row.time.rgba = colour
				end

				-- Main button: restart once done, else resume / pause.
				if row.mainBtn then
					local mode = done and "REFRESH" or paused and "PLAY" or "PAUSE"
					if row.modeShown ~= mode then
						row.mainBtn:SetSprite(mode)
						row.mainBtn:SetTooltip(done and "Restart" or paused and "Resume" or "Pause")
						row.modeShown = mode
					end
				end

				-- Pill: the full name and the countdown in its tooltip.
				if row.tip then
					local tipText = display .. ": " .. (paused and "paused, " .. Timers.countdownLabel(t.remaining) .. " left"
						or done and "done" or Timers.countdownLabel(t.remaining) .. " left")
					if row.tipShown ~= tipText then
						row.tip:SetText(tipText)
						row.tipShown = tipText
					end
				end
			end
		end
	end

	return {
		-- (Re)build now. Use invalidate() from inside a button's own click.
		build = build,
		-- Ask for a rebuild on the next tick, outside any click dispatch.
		invalidate = function()
			dirty = true
		end,
		refresh = refresh,
		-- Per logic tick: rebuild if asked, else apply a resize, else refresh when due.
		onTick = function(refreshDue)
			if saveIn > 0 then
				saveIn = saveIn - 1
				if saveIn == 0 then
					settledResize()
				end
			end
			tickCount = tickCount + 1
			if dirty then
				build()
				if reopenMenuFor then
					local t = reopenMenuFor
					reopenMenuFor = nil
					toggleMenu(t)
				end
			elseif resized then
				applyResize()
			elseif refreshDue then
				refresh()
			end
			if tickCount % PULSE_EVERY == 0 then
				pulse()
			end
		end,
		destroy = destroyPanel,
		isBuilt = function()
			return panel ~= nil
		end,
	}
end

return M
