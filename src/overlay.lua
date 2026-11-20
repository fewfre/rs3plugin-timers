-- src/overlay.lua — The always-visible timers overlay (PrettyUI standalone Panel).
--
-- A semi-transparent PrettyUI Panel on the plugin build layer. Hold Alt and
-- drag anywhere on it to move it; drag its left or right edge to resize it
-- (width only). Position and width are saved. A header (which the plugin window
-- can hide) holds the title and Add / Hide buttons; below it, one row per timer,
-- its countdown centred as in Alt1:
--
--   [progress fill...........................................]
--   Name ...             12:34                       (||) (:)
--
-- The first button pauses / resumes, and restarts once the timer is done. The
-- second opens a small action menu under it: Restart, Edit, Delete, and Up /
-- Down to reorder (with more than one timer). A click anywhere else on the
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
-- interrupted; refresh() updates the rows in place every 500 ms.

local textfit = require("src/textfit")

local M = {}

-- Layout, in interface units.
local DEFAULT_WIDTH = 300
M.DEFAULT_WIDTH = DEFAULT_WIDTH
local MIN_WIDTH = 220
local MAX_WIDTH = 700
local PAD = 4 -- inset of rows inside the panel content (sides, bottom, top without header)
local HEADER_TOP = 2 -- header title and buttons, from the top
local HEADER_H = 26
local ROW_H = 28
local ROW_GAP = 4
local BTN = 20
local BTN_GAP = 2
local TIME_W = 70 -- countdown cell, centred in the row
local WARN_H = 20 -- the "game clock hidden" line under the rows
local WARN_TEXT = "Game clock hidden: time away won't count"
local WARN_TIP = "The game only updates its clock while the clock is shown, so time spent"
	.. " logged out can't be counted. Show it in Settings > Interfaces > Game Clock."
local MAX_VISIBLE_ROWS = 8 -- more than this scrolls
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

local function clampWidth(w)
	return math.max(MIN_WIDTH, math.min(MAX_WIDTH, math.floor(tonumber(w) or DEFAULT_WIDTH)))
end

-- app fields used:
--   timers, Timers, overlaySettings ({ x, y, width, visible, showHeader }), layer() -> parent
--   clockStale: show the "game clock hidden" warning
--   defer(fn)
--   actions: openEditor(t?), togglePause(t), restart(t), confirmDelete(t),
--            moveTimer(t, delta), setOverlayVisible(bool), saveOverlay()
function M.create(app)
	local Timers = app.Timers
	local actions = app.actions

	local panel ---@type prettyui.Panel?
	local buttons = {} ---@type prettyui.SpriteButton[] destroyed with the panel
	local tooltips = {} -- Tooltip.attach handles, destroyed with the panel
	local header -- { catcher, title, hideBtn, plusBtn, empty? }
	local rows = {} -- per timer: { layer, track, fill, border, name, time, mainBtn, menuBtn, btnY, menuX, nameW, shown* }
	local innerWidth = DEFAULT_WIDTH - 2 * PANEL_BORDER - 2 * PAD
	local contentH = 0
	local dirty = false -- rebuild requested (deferred to the next tick)
	local resized = false -- the panel's width changed; lay out on the next tick
	local saveIn = 0 -- ticks until the new width is saved (0 = nothing pending)
	local tickCount = 0
	local reopenMenuFor ---@type Timer? reopen the menu for this timer after a rebuild
	local menu ---@type { panel: prettyui.Panel, timer: Timer }? the open action menu
	local toggleMenu -- forward: rows' menu buttons call it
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

	-- Position everything for the panel's current width (at build and after a resize).
	local function layout()
		if not panel or not header then
			return
		end
		innerWidth = (panel.contentWidth or (panel.width - 2 * PANEL_BORDER)) - 2 * PAD
		header.catcher:SetSize(innerWidth + 2 * PAD, contentH)
		local x = PAD + innerWidth - BTN
		if header.hideBtn then
			header.hideBtn.root:SetPos(x, HEADER_TOP)
			header.plusBtn.root:SetPos(x - BTN - BTN_GAP * 2, HEADER_TOP)
		end
		if header.empty then
			header.empty:SetSize(innerWidth, 20)
		end
		if header.warning then
			header.warning:SetSize(innerWidth, WARN_H)
			header.warning.content = textfit.fit(WARN_TEXT, innerWidth)
		end

		local btnX = PAD + innerWidth - 2 * BTN - BTN_GAP - 4
		local centre = innerWidth // 2
		local nameW = math.max(20, centre - TIME_W // 2 - 10)
		for _, t in ipairs(app.timers) do
			local r = rows[t]
			if r then
				r.layer:SetSize(innerWidth, ROW_H)
				r.track:SetSize(innerWidth, ROW_H)
				r.border:SetSize(innerWidth, ROW_H)
				r.name:SetSize(nameW, 20)
				r.time:SetPos(centre - TIME_W // 2, 4)
				r.mainBtn.root:SetPos(btnX, r.btnY)
				r.menuX = btnX + BTN + BTN_GAP
				r.menuBtn.root:SetPos(r.menuX, r.btnY)
				if r.nameW ~= nameW then
					r.nameW = nameW
					r.shownName = nil -- re-fit the name to the new width
				end
			end
		end
	end

	local function buildHeader(content)
		local title = text(content, PAD, HEADER_TOP, 160, 20, TITLE)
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
	end

	local function buildRow(content, t, y)
		local row = native(ui.Layer, content)
		row:SetPos(PAD, y)
		row.clickthrough = true

		local track = rect(row, TRACK)
		local fill = rect(row, FILL_RUNNING)
		fill:SetSize(0, ROW_H)
		local border = rect(row, ROW_BORDER)
		border.fill = false -- outline, drawn inward
		border.outlineThickness = 1

		local name = text(row, 6, 4, 20, 20, TEXT)
		local time = text(row, 0, 4, TIME_W, 20, TEXT, ui.AlignMode.CENTRE)
		-- Let clicks on the labels through to the catcher (closes the action menu).
		name.clickthrough = true
		time.clickthrough = true

		-- Buttons go on the panel content, not the row (see button()); layout() places them.
		-- Pause / resume, or restart once done (refresh() keeps the icon in step).
		local mainBtn = button(content, "PAUSE", "Pause", function()
			if t.remaining <= 0 then
				actions.restart(t)
			else
				actions.togglePause(t)
			end
		end)
		local menuBtn = button(content, "MENU", "More actions", function()
			toggleMenu(t)
		end, true)

		rows[t] = {
			layer = row,
			track = track,
			fill = fill,
			border = border,
			name = name,
			time = time,
			mainBtn = mainBtn,
			menuBtn = menuBtn,
			btnY = y + (ROW_H - BTN) // 2,
		}
	end

	-- Open the action menu under a row's menu button, or close it if it is open
	-- for that row.
	toggleMenu = function(t)
		local wasFor = menu and menu.timer
		closeMenu()
		local row = rows[t]
		local layer = app.layer()
		if wasFor == t or not row or not panel or not layer then
			return
		end
		-- Panel content sits inside its frame; scrolled content moves up.
		local scrollY = panel.dock and panel.dock.scroll and panel.dock.scroll.scrollY or 0
		local x = panel.root.x + PANEL_BORDER + row.menuX + BTN - MENU_W -- right edges line up
		local y = panel.root.y + PANEL_BORDER + row.btnY + BTN + 2 - scrollY
		local index, count = 0, #app.timers
		for i, other in ipairs(app.timers) do
			if other == t then
				index = i
			end
		end
		local reorder = count > 1
		local m = prettyui.Panel.new(layer, {
			categoryID = "auto",
			x = x,
			y = y,
			width = MENU_W,
			height = menuHeight(reorder and 4 or 3),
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

		local count = #app.timers
		-- n rows with gaps between (not after), and PAD below the last, like the sides.
		local function listHeight(n)
			n = math.max(n, 1)
			return n * ROW_H + (n - 1) * ROW_GAP
		end
		local listH = listHeight(count)
		-- Rows start under the header, or near the top when it is hidden.
		local top = settings.showHeader ~= false and HEADER_H or PAD
		local warnH = app.clockStale and ROW_GAP + WARN_H or 0
		contentH = top + listH + warnH + PAD
		-- The panel's height includes its frame (PANEL_BORDER top and bottom).
		local visibleH = top + listHeight(math.min(count, MAX_VISIBLE_ROWS)) + warnH + PAD + 2 * PANEL_BORDER
		settings.width = clampWidth(settings.width)

		local p = prettyui.Panel.new(layer, {
			categoryID = "auto",
			x = settings.x,
			y = settings.y,
			width = settings.width,
			height = visibleH,
			backgroundAlpha = BG_ALPHA,
			scrollable = count > MAX_VISIBLE_ROWS,
			contentHeight = contentH,
			-- Width only: the height follows the number of timers.
			resizable = true,
			minWidth = MIN_WIDTH,
			maxWidth = MAX_WIDTH,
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
		header = {}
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
		if count == 0 then
			local empty = text(content, PAD, top + 4, 20, 20, TEXT_PAUSED)
			empty.content = settings.showHeader ~= false and "No timers yet. Click + to add one."
				or "No timers yet. Add one from the plugin window."
			header.empty = empty
		end
		for i, t in ipairs(app.timers) do
			buildRow(content, t, top + (i - 1) * (ROW_H + ROW_GAP))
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

	-- Update every row in place: name, countdown, progress fill, colours, and
	-- the pause/play button.
	refresh = function()
		if not panel then
			return
		end
		for _, t in ipairs(app.timers) do
			local row = rows[t]
			if row then
				local display = Timers.displayName(t)
				if row.shownName ~= display then -- measuring text isn't free
					row.name.content = textfit.fit(display, row.nameW)
					row.shownName = display
				end

				local paused = Timers.isPaused(t)
				local done = t.remaining <= 0
				-- Same countdown cell text as Alt1: PAUSED / DONE / countdown.
				row.time.content = paused and "PAUSED" or done and "DONE" or Timers.countdownLabel(t.remaining)

				local colour = done and TEXT_DONE or paused and TEXT_PAUSED or TEXT
				row.name.rgba = colour
				row.time.rgba = colour
				row.fill.rgba = done and doneFill(t) or paused and FILL_PAUSED or FILL_RUNNING
				row.fill:SetSize(math.floor(innerWidth * Timers.progress(t) + 0.5), ROW_H)

				-- Main button: restart once done, else resume / pause.
				local mode = done and "REFRESH" or paused and "PLAY" or "PAUSE"
				if row.modeShown ~= mode then
					row.mainBtn:SetSprite(mode)
					row.mainBtn:SetTooltip(done and "Restart" or paused and "Resume" or "Pause")
					row.modeShown = mode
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
					actions.saveOverlay()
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
