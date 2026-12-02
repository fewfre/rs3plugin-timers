-- src/ui/overlay/overlay.lua — The always-visible timers overlay (PrettyUI standalone Panel).
--
-- A semi-transparent PrettyUI Panel on the plugin build layer. It follows the
-- game's interface lock, like the game's own interfaces: locked, it can't be
-- moved or resized; unlocked, drag its header (or, with the header hidden, the
-- thin bar it then shows along its top) to move it, and its left or right edge to
-- resize it. Alt-drag moves it either way. Its height fits its timers, up to the
-- game window's height, then it scrolls; with settings.overlayManualHeight its top
-- and bottom edges set the height instead. Position, width, and that height are
-- saved. The header (which the plugin window can hide) holds the title and the
-- Add / Hide buttons, and stays put while the timers below it scroll. One cell per
-- timer, laid out as the plugin window chooses (settings.overlayLayout, and
-- .overlayCompact for the smaller version of either):
--
--   list     one row each, countdown centred as in Alt1:
--              [fill....] Name ...        12:34              (||) (:)
--            split into settings.overlayColumns side-by-side columns sharing the
--            width evenly (fewer while the overlay is too narrow for them); filled
--            along each line, then the next.
--            Compact: shorter rows without the buttons, the countdown on the right:
--              [fill....] Name ...                     12:34
--   cards    side by side, each as wide as its name needs (110 to 220 px),
--            wrapping onto new lines:
--              [Name ...        (||)]  [Name ...        (||)]
--              [12:34            (:)]  [PAUSED           (:)]
--            Compact: small pills, just the name over the fill, each as wide as
--            its name needs (up to 140 px), as many per line as fit:
--              [Herb r...] [Farm run] [Bird h...]
--
-- With buttons, the first pauses / resumes (restarts once done) and the second
-- opens a small action menu under it: Restart, Edit, Delete, and Up / Down to
-- reorder (with more than one timer). Compact cells have no buttons: clicking one
-- opens the menu, which then also has Pause / Resume, and its tooltip has the
-- details. A click anywhere else on the overlay closes the menu.
--
-- Each timer's cell is src/ui/overlay/cells.lua (hand-built: PrettyUI has no
-- progress bar); the action and layout menus, small PrettyUI Panels of their own,
-- src/ui/overlay/menus.lua; the sizes and how cells fit a width,
-- src/ui/overlay/layout.lua.
--
-- The header sits in the panel's frame container above PrettyUI's
-- scroll area, which is moved down to start under it; only the cells scroll.
--
-- The panel is rebuilt (destroyed and recreated) when the set of timers changes.
-- A resize only repositions the existing parts (layout()), so the drag isn't
-- interrupted, and the height follows the number of lines as the width changes
-- (followHeight()). Once the drag ends it is rebuilt only to add or drop the
-- scrollbar (by hand, the height decides that). refresh() updates the cells in
-- place every 500 ms.

local Timers = require("src/timers")
local textfit = require("src/ui/textfit")
local Layout = require("src/ui/overlay/layout") -- the layouts, and how cells fit a width
local Cells = require("src/ui/overlay/cells") -- one timer's cell
local Components = require("src/ui/overlay/components") -- native components and labels
local Notices = require("src/ui/overlay/notices") -- the notice line under the timers
local Menus = require("src/ui/overlay/menus") -- a timer's actions, and the layouts
local InfoIcon = require("src/ui/info_icon") -- the notice line's (i), carrying its tooltip
local Interface = require("src/ui/interface") -- whether the plugin layer is still loaded
local DelayedTooltip = require("src/ui/delayed_tooltip") -- a timer's tooltips, shown after a moment
local ResizeHandles = require("src/ui/overlay/resize_handles") -- width-only resizing
local guard = require("src/guard") -- PrettyUI internals that may change

local M = {}

local native, rect, text = Components.native, Components.rect, Components.text
local setCursor = Components.setCursor
local HOOK_ID = Components.HOOK_ID

-- Sizes (src/ui/overlay/layout.lua).
local DEFAULT_WIDTH = Layout.DEFAULT_WIDTH
local MIN_WIDTH = Layout.MIN_WIDTH
local PAD = Layout.PAD
local HEADER_TOP = Layout.HEADER_TOP
local HEADER_H = Layout.HEADER_H
local ROW_GAP = Layout.ROW_GAP
local BTN = Layout.BTN
local BTN_GAP = Layout.BTN_GAP
local CELL_GAP = Layout.CELL_GAP
local SCROLLBAR = Layout.SCROLLBAR
local PANEL_BORDER = Layout.PANEL_BORDER
-- The layouts, and how cells fit a width.
local LAYOUTS = Layout.LAYOUTS
local layoutOf, columnsOf, clampWidth = Layout.layoutOf, Layout.columnsOf, Layout.clampWidth
local fit, linesHeight, perLineFor, cellWidth = Layout.fit, Layout.linesHeight, Layout.perLineFor, Layout.cellWidth
local measureCards, cardWidth, packCards = Layout.measureCards, Layout.cardWidth, Layout.packCards

local NOTICE_H = 20 -- the notice line under the cells (the time, or the game clock hidden)
local NOTICE_ICON_GAP = 4 -- between the notice and its (i)
-- The panel's frame sprites (PrettyUI's panel surface: src/panel.lua createSurface in
-- 1.3.x, src/core/panel_surface.lua in 1.4.0), hidden with the border.
local FRAME_PARTS = { "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft", "bottomRight" }
local BORDER_REVEAL_ALPHA = 0.5
local BORDER_REVEAL_FRAME = 0.35 -- the frame, when it shows only while customising
-- The thin bar shown along the top of the overlay, inside its frame, while the
-- header is hidden and the interface is unlocked, to drag it by. As the game's
-- own interfaces show it (measured from a screenshot of one): a 9 px brown strip,
-- then one border under it (the frame's top edge, PANEL_BORDER tall; with its
-- bottom edge too, two borders showed), then the content.
local BAR_H = 9
local BAR_BAND = BAR_H + PANEL_BORDER
local BAR_FILL = 0x402816FF
local BAR_TOP = 0x341B0BFF -- its darker top line
-- The bar's close button, at its right end: the game's compact close sprite (12 x
-- 12 in the client's cache, as is its hover sprite), like the X on the game's own
-- bars, which sits over the frame's top-right corner, flush with it (compared in
-- the client). It hides the overlay, as the header's hide button does.
local BAR_CLOSE = 12
local HIDE_TIP = "Hide (show again from the plugin window)"
-- A drag by the header or bar with no ONHOLD for this many ticks has ended.
local RELEASE_TICKS = 25
-- Once a resize's edge has been still this many ticks, its new size is saved.
local RESIZE_SAVE_TICKS = 25
-- Finished-timer pulse (src/ui/colour.lua), updated every PULSE_EVERY ticks.
local PULSE_EVERY = 2
local TITLE = 0xD2A84EFF -- the header's TIMERS

-- The game's "lock interface" setting, read as PrettyUI reads it for its own
-- windows and panels (src/core/native_interface_settings.lua). If the client
-- doesn't know the name, the overlay counts as unlocked (always movable).
-- ponytail: PrettyUI 1.3.2+ ignores this lock in classic UI mode, and 1.4.0 locks
-- its components there instead (unless its "Unlock PrettyUI in classic UI mode"
-- setting is on), Alt-drag and resizing included; the overlay follows this lock in
-- either mode. Classic UI mode isn't tested.
local LOCK_VARBIT = "TOPLEVEL_V2_CUSTOMIZATION_LOCK"
local function interfaceLocked()
	local ok, value = pcall(function()
		return var.VarPlayer[LOCK_VARBIT].value
	end)
	return ok and type(value) == "number" and value ~= 0
end

-- Whether the plugin layer's interface is still loaded (src/ui/interface.lua): its
-- number is read at build, while the layer is there, and checked by number.
local interfaceLoaded = Interface.loaded

-- Interface units per raw mouse pixel. Mouse.GetPosition() is in window pixels,
-- which may include the game's interface scale and the OS display scaling; a
-- hook's x, y are interface units inside the component. Worked out from one
-- hook as PrettyUI's InterfaceMouse does, else the interface scale setting.
local function screenScale(component, x, y, raw)
	local origin = component.xyGlobal
	if raw and origin then
		for _, pair in ipairs({ { raw.x, origin.x + x }, { raw.y, origin.y + y } }) do
			local expected = pair[2]
			if math.abs(expected) >= 32 then
				local scale = pair[1] / expected
				if scale >= 0.5 and scale <= 4 then
					return scale
				end
			end
		end
	end
	local option = game and game.options and game.options.InterfaceScale
	local percent = option and tonumber(option.setting) or 100
	return percent > 0 and percent / 100 or 1
end

-- app fields used:
--   timers, settings (its overlay* fields and the default colours: src/settings.lua),
--   layer() -> parent
--   clockStale, timeStatus, chatOffered: the notice line (src/ui/overlay/notices.lua)
--   defer(fn), ticks() -> Event.Logic ticks since load
--   isSoundRepeating(t): its alarm keeps playing (the speaker button, or marker, shows)
--   now() -> the wall-clock time in Unix seconds, nil while unknown (end times)
--   endsAt(t) -> when a running timer ends (Unix seconds; late rather than early)
--   actions: openEditor(t?), togglePause(t), restart(t), confirmDelete(t),
--            moveTimer(t, delta), setOverlayVisible(bool), setOverlayLayout(key),
--            setOverlayCompact(bool), saveSettings(), stopSound(t)
function M.create(app)
	local actions = app.actions

	local panel ---@type PrettyUI.Panel?

	local buttons = {} ---@type PrettyUI.SpriteButton[] destroyed with the panel
	local tooltips = {} -- Tooltip.attach handles, destroyed with the panel
	local header ---@type { hideBtn: PrettyUI.SpriteButton, plusBtn: PrettyUI.SpriteButton, layoutBtn: PrettyUI.SpriteButton }? nil while hidden
	local catcher ---@type ui.Layer? behind the cells: takes the clicks nothing else does (closes a menu)
	local emptyText -- "No timers yet...", with none
	local notice ---@type { label: table, icon: ui.Sprite, text: string }? the notice line under the cells
	local cells = {} -- per timer: its cell (src/ui/overlay/cells.lua)
	local layoutName = "list" -- the layout the panel was built with
	local builtColumns = 1 -- the list's columns it was built with
	local builtPerLine = 1 -- cells per line it was built for
	local builtLines = 1 -- lines of cells it was built for (or laid out for since)
	local builtScrolls = false -- whether it was built with a scrollbar
	local builtManual = false -- built with settings.overlayManualHeight (height resizable)
	local builtLayerH -- the plugin layer's height it was built for (caps the height)
	local builtCapped = false -- the height was cut to the plugin layer's
	local builtExtra = 0 -- what scrolls with the lines of cells: their top gap, the notice line, PAD
	local innerWidth = DEFAULT_WIDTH - 2 * PANEL_BORDER - 2 * PAD
	local contentH = 0
	local rawSetSize -- PrettyUI's Panel:SetSize, before build() wrapped it
	local dirty = false -- rebuild requested (deferred to the next tick)
	local resized = false -- the panel's width changed; lay out on the next tick
	local saveIn = 0 -- ticks until a resize's new size is saved (0 = nothing pending)
	local tickCount = 0
	-- The cells' and buttons' tooltips, shown once the pointer has stayed a moment.
	local delayedTips = DelayedTooltip.new()
	local reopenMenuFor ---@type Timer? reopen the menu for this timer after a rebuild
	local menu ---@type { panel: PrettyUI.Panel, timer: Timer?, layout: boolean? }? the open menu (a timer's actions, or layouts)
	local band = 0 -- height of the fixed top band (the header, or 0 for none)
	local listTop = PAD -- the first line of cells, inside the scrolling content
	local container ---@type ui.Layer? the panel's frame container: holds the band
	local dragLayer ---@type ui.Layer? on the plugin layer over the header or bar: drags the overlay (unlocked)
	local titleBar ---@type { fill: ui.Rectangle, top: ui.Rectangle, edge: ui.Sprite, close: ui.Sprite }?
	local dragW = 0 -- the header's draggable width (left of its buttons)
	local placedX, placedY -- where the panel was when onTick last placed the handles
	local drag ---@type { rawX: number, rawY: number, scale: number, x: number, y: number, expanded: boolean?, moved: boolean?, heldAt: integer }?
	local builtLocked = false -- the interface lock the panel was built for
	local panelBusy = false -- PrettyUI was moving (Alt) or resizing the panel last tick
	local partsHidden = false -- our parts on the plugin layer hidden with the panel (followPanelHidden)
	local restY, restBottom -- the panel's top and bottom while PrettyUI last wasn't moving or resizing it
	local builtInterfaceID -- the plugin layer's interface, read at build while it was loaded
	-- The background's alpha, 0 to 1, from the plugin window's opacity slider.
	local function backgroundAlpha()
		return (tonumber(app.settings.overlayOpacity) or 60) / 100
	end
	-- With the border hidden (settings.overlayBorder off), the frame shows only
	-- while the overlay can be moved or resized: the interface unlocked, Alt held
	-- with the pointer over the overlay, or an Alt-drag going on. Then it's faint
	-- (BORDER_REVEAL_FRAME), and the background at least BORDER_REVEAL_ALPHA, so its
	-- edges can be seen. Alt alone doesn't: the game has many Alt shortcuts.
	-- PrettyUI 1.3.0 internals: the panel's frame sprites (`panel.dock`), which
	-- PrettyUI doesn't change after building them, and its Alt-drag layer
	-- (`panel.dockDragLayer`), which takes the mouse over the panel only while Alt is
	-- held: the pointer entering it is Alt and hover. The client reports that entry
	-- once until the pointer leaves (seen in the client: Alt pressed again over the
	-- overlay showed nothing until the pointer went out and back), so it also gives
	-- the mouse's scale (pointerScale), and after that Alt checks where the mouse is.
	local frameShown -- whether the frame shows now (nil: not applied yet)
	local altHover = false -- the pointer entered PrettyUI's Alt-drag layer since Alt went down
	local pointerScale -- raw mouse pixels per interface unit, from the Alt-drag layer's hover
	-- Whether the mouse is over the panel, once pointerScale is known.
	local function pointerOver()
		local root = panel and panel.root
		local origin = root and root.xyGlobal
		local scale = pointerScale
		if not (root and origin and scale) then
			return false
		end
		local ok, raw = pcall(Mouse.GetPosition)
		if not (ok and raw) then
			return false
		end
		local x, y = raw.x / scale, raw.y / scale
		return x >= origin.x and x < origin.x + (root.width or 0) and y >= origin.y and y < origin.y + (root.height or 0)
	end
	local function altDown()
		local ok, down = pcall(function()
			return Keyboard.IsAvailable() and Keyboard.IsAltDown()
		end)
		return ok and down == true
	end
	local function applyFrame(force)
		local p = panel
		local dock = p and p.dock
		if not (p and dock and interfaceLoaded(builtInterfaceID)) then
			return
		end
		local hideable = app.settings.overlayBorder == false
		local alt = altDown()
		if not alt then
			-- Let go, the layer stops taking the mouse and may never see it leave.
			altHover = false
		end
		local show = not hideable or not builtLocked or (alt and (altHover or pointerOver())) or p.dragState ~= nil
		if show == frameShown and not force then
			return
		end
		frameShown = show
		for _, key in ipairs(FRAME_PARTS) do
			if dock[key] then
				dock[key].hidden = not show
				dock[key].alpha = hideable and BORDER_REVEAL_FRAME or 1
			end
		end
		local alpha = backgroundAlpha()
		if hideable and show then
			alpha = math.max(alpha, BORDER_REVEAL_ALPHA)
		end
		-- As PrettyUI 1.3.0 applies it (Panel:_SetBackgroundTransparency).
		p.backgroundAlpha = alpha
		if dock.background then
			dock.background.alpha = alpha * (p.transparencyScale or 1)
		end
	end
	-- How far the cells are scrolled: menus dropped from them move up by this much.
	local function scrollOffset()
		return panel and panel.dock and panel.dock.scroll and panel.dock.scroll.scrollY or 0
	end
	-- Whether the scrollbar shows: as built, or, while the height is set by hand,
	-- as PrettyUI shows it now (it adds or drops it as the edge moves).
	local function showsScrollbar()
		local scroll = panel and panel.dock and panel.dock.scroll
		if builtManual and scroll and scroll.scrollbarVisible ~= nil then
			return scroll.scrollbarVisible == true
		end
		return builtScrolls
	end
	-- fit() for the panel at `width` by `height` (frame included), as built.
	local function measure(width, height)
		return fit(layoutName, width, #app.timers, height - band - 2 * PANEL_BORDER, builtExtra, builtColumns)
	end
	-- PrettyUI keeps its own idea of where the panel is (1.3.0 internals: dockBounds):
	-- bring it up to date after we move the panel, if it's there.
	local function clampBounds(p)
		local bounds = p.dockBounds
		if type(bounds) == "table" and type(bounds.Clamp) == "function" then
			guard.run("overlay: PrettyUI's own panel position", bounds.Clamp, bounds)
		end
	end
	-- Wheel turns over something that takes the mouse (a cell's buttons, a compact cell, the
	-- click catcher) stop there: pass them on to the scrolling area, as PrettyUI's
	-- own parts do (1.3.0 internals: the scroll controller's handler; without it, or
	-- should it fail, return true, passing the turn on).
	local function forwardsWheel(component)
		component:Subscribe(ui.Hook.ONSCROLLWHEEL, HOOK_ID, function(c, delta)
			local scroll = panel and panel.dock and panel.dock.scroll
			local handler = scroll and scroll._onScrollWheel
			if type(handler) == "function" then
				local ok, passOn = pcall(handler, c, delta)
				if ok then
					return passOn
				end
				guard.report("overlay: wheel turns to the scrolling area", passOn)
			end
			return true
		end)
	end
	local toggleMenu -- forward: the cells' menu buttons call it (cellHost)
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

	-- A tooltip on `target` that shows once the pointer has stayed a moment
	-- (src/ui/delayed_tooltip.lua), above it so it doesn't cover a cell's name and
	-- time; destroyed with the panel.
	local function delayedTip(target, parent, text)
		local tip = delayedTips.attach(target, parent, text)
		tooltips[#tooltips + 1] = tip
		return tip
	end

	-- `parent` must be a PrettyUI content container (the panel's content): the
	-- button's tooltip builds its own container there, which PrettyUI refuses
	-- inside a plain native layer such as a cell. The action runs deferred
	-- (app.defer) and closes the action menu first, unless `keepMenu`.
	-- layout() places it.
	local function button(parent, sprite, tooltip, action, keepMenu)
		local run = function()
			if not keepMenu then
				closeMenu()
			end
			action()
		end
		-- Its tooltip waits a moment too (not PrettyUI's own, which shows at once).
		local b = prettyui.SpriteButton.new(parent, sprite, app.defer(run), { size = BTN })
		tooltips[#tooltips + 1] = delayedTips.onButton(b, parent, tooltip)
		buttons[#buttons + 1] = b
		return b
	end

	-- Tooltips in the frame container (the header's) are placed through a context
	-- like the one PrettyUI registers for the scrolling content: without one they
	-- would be built inside the container, clipped to the panel.
	local function registerTipContext(p, frame, layer)
		if prettyui.Tooltip.registerContext then
			prettyui.Tooltip.registerContext(frame, layer, function(target)
				return p.root.x + PANEL_BORDER + (target.x or 0), p.root.y + PANEL_BORDER + (target.y or 0)
			end)
		end
	end

	-- Destroy a panel and what we made for it (buttons, tooltips, the drag layer).
	-- PrettyUI's own Destroy checks that its interface is still loaded; the plain
	-- components (the drag layer, the bar's X) are only touched while it is. Each
	-- destroy is guarded (src/guard.lua): takeParts() has already forgotten them, so
	-- one that fails mustn't keep the rest, the panel above all, from going.
	local function destroyPart(part)
		guard.run("overlay: destroying its parts", function()
			part:Destroy() -- from Lua, not passed straight to pcall (AGENTS.md)
		end)
	end
	local function dropParts(parts)
		-- The tooltips first: they unhook from their targets, the buttons among them.
		for _, tip in ipairs(parts.tooltips) do
			destroyPart(tip)
		end
		for _, b in ipairs(parts.buttons) do
			destroyPart(b)
		end
		if interfaceLoaded(parts.interfaceID) then
			if parts.barClose then
				destroyPart(parts.barClose)
			end
			if parts.dragLayer then
				destroyPart(parts.dragLayer)
			end
		end
		if parts.container and prettyui.Tooltip.unregisterContext then
			guard.run("overlay: destroying its parts", prettyui.Tooltip.unregisterContext, parts.container)
		end
		if parts.panel then
			destroyPart(parts.panel)
		end
	end

	-- Hand over the panel and what we made for it, and forget them, for dropParts():
	-- now (destroyPanel) or once the new panel exists (build).
	local function takeParts()
		local parts = { panel = panel, buttons = buttons, tooltips = tooltips, dragLayer = dragLayer,
			container = container, barClose = titleBar and titleBar.close, interfaceID = builtInterfaceID }
		panel, buttons, tooltips, cells, resized = nil, {}, {}, {}, false
		header, catcher, emptyText, notice = nil, nil, nil, nil
		partsHidden = false
		dragLayer, container, titleBar, drag = nil, nil, nil, nil
		delayedTips.forget()
		return parts
	end

	local function destroyPanel()
		guard.run("overlay: destroying its parts", closeMenu) -- mustn't keep the panel from going
		dropParts(takeParts())
	end

	-- Size the title bar to the frame, and put the drag layer over the bar or the
	-- header's title, unless a drag has it covering the screen.
	local function placeHandles()
		if not panel then
			return
		end
		local root = panel.root
		local w = math.max(1, dragW)
		local bar = titleBar
		if bar then
			local barW = panel.width - 2 * PANEL_BORDER
			bar.fill:SetSize(barW, BAR_H)
			bar.top:SetSize(barW, 1)
			bar.edge:SetSize(barW, PANEL_BORDER)
			-- The X, on the plugin layer: over the frame's top-right corner.
			local closeX = panel.width - BAR_CLOSE -- from the panel's left
			bar.close:SetPos(root.x + closeX, root.y)
			w = math.max(1, closeX - PANEL_BORDER - BTN_GAP) -- the drag area stops short of it
		end
		if dragLayer and not drag then
			dragLayer:SetPos(root.x + PANEL_BORDER, root.y + PANEL_BORDER)
			dragLayer:SetSize(w, band)
		end
	end

	-- Position everything for the panel's current width (at build and after a resize).
	local function layout()
		if not panel or not catcher then
			return
		end
		-- Cells keep clear of the scrollbar.
		innerWidth = panel.width - 2 * PANEL_BORDER - 2 * PAD - (showsScrollbar() and SCROLLBAR or 0)
		catcher:SetSize(innerWidth + 2 * PAD, contentH)
		-- The band spans the whole frame, over the scrollbar too.
		local bandW = panel.width - 2 * PANEL_BORDER
		local hideX = bandW - PAD - BTN
		dragW = bandW
		if header then
			header.hideBtn.root:SetPos(hideX, HEADER_TOP)
			-- Right to left: hide, layout, add.
			header.layoutBtn.root:SetPos(hideX - BTN - BTN_GAP * 2, HEADER_TOP)
			header.plusBtn.root:SetPos(hideX - 2 * (BTN + BTN_GAP * 2), HEADER_TOP)
			dragW = hideX - 2 * (BTN + BTN_GAP * 2) - BTN_GAP -- up to the buttons
		end
		placeHandles()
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
			per = perLineFor(layoutName, innerWidth, #app.timers, builtColumns)
			lines = math.max(1, math.ceil(#app.timers / per))
		end
		if notice then
			-- Under the last line: a width drag can change the number of lines.
			local y = listTop + linesHeight(layoutName, lines) + ROW_GAP
			notice.label:SetPos(PAD, y)
			-- Its (i) right after the text, which is cut to leave room for it.
			local textW = innerWidth - InfoIcon.SIZE - NOTICE_ICON_GAP
			local fitted = textfit.fit(notice.text, textW)
			notice.label:SetSize(textW, NOTICE_H)
			notice.label.content = fitted
			local shownW = math.min(textW, textfit.width(fitted) or textW)
			notice.icon:SetPos(PAD + shownW + NOTICE_ICON_GAP, y + (NOTICE_H - InfoIcon.SIZE) // 2)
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
	end

	-- The header, in the frame container (`content` here) above the scrolling cells:
	-- its title and buttons.
	local function buildHeader(content)
		local title = text(content, PAD, HEADER_TOP, 90, 20, TITLE) -- clear of the header buttons at MIN_WIDTH
		title.content = "TIMERS"
		title.enabled = true -- receive hover, for the tooltip (as prettyui.Text does)
		closesMenu(title) -- the tooltip makes it take clicks
		-- Above the title: left-aligned with it, just above the panel's top edge.
		-- Seen while the interface is locked (unlocked, the drag layer covers the title).
		tooltips[#tooltips + 1] = prettyui.Tooltip.attach(title, content, {
			text = "Unlock the game's interface to resize the overlay or drag it by its header. Alt-drag moves it either way.",
			placement = "above",
		})
		return {
			hideBtn = button(content, "HIDE", HIDE_TIP, function()
				actions.setOverlayVisible(false)
			end),
			plusBtn = button(content, "PLUS", "Add timer", function()
				actions.openEditor(nil)
			end),
			-- The layout choice, as in the plugin window: a menu of them under the icon.
			layoutBtn = button(content, LAYOUTS[layoutName].base == "list" and "LIST_LAYOUT" or "GRID_LAYOUT",
				"Layout<br>" .. Layout.LAYOUT_TIP .. "<br>- Compact: " .. Layout.COMPACT_TIP, function()
					toggleLayoutMenu()
				end, true),
		}
	end

	-- With the header hidden and the interface unlocked: the thin bar along the
	-- top, in the frame container (the drag layer over it takes the clicks), with
	-- the game's HUD window edge under it. placeHandles() sizes it.
	local function buildTitleBar(frame, layer)
		local function edge(spriteID, y)
			local e = native(ui.Sprite, frame)
			e.spriteID = spriteID
			e.isTiling = true
			e.clickthrough = true
			e:SetPos(0, y)
			return e
		end
		local fill, top = rect(frame, BAR_FILL), rect(frame, BAR_TOP)
		fill:SetPos(0, 0)
		top:SetPos(0, 0)
		-- The X: a plain sprite taking clicks (a SpriteButton's frame wouldn't fit
		-- the bar), its hover sprite under the pointer. On the plugin layer, as the
		-- frame container would clip it at the frame; raised with the drag layer.
		-- Hiding destroys the panel, so that waits for the next tick.
		local normal, over = id.Sprite.RS3_CHILD_COMPACT_CLOSE_BUTTON, id.Sprite.RS3_CHILD_COMPACT_CLOSE_BUTTON_OVER
		local close = native(ui.Sprite, layer, true)
		close.spriteID = normal
		close.clickthrough = false
		close:SetSize(BAR_CLOSE, BAR_CLOSE)
		local hide = app.defer(function()
			actions.setOverlayVisible(false)
		end)
		close:Subscribe(ui.Hook.ONCLICK, HOOK_ID, function()
			closeMenuLater()
			hide()
			return false
		end)
		close:Subscribe(ui.Hook.ONMOUSEOVER, HOOK_ID, function()
			close.spriteID = over or normal
			return true
		end)
		close:Subscribe(ui.Hook.ONMOUSELEAVE, HOOK_ID, function()
			close.spriteID = normal
			return true
		end)
		tooltips[#tooltips + 1] = prettyui.Tooltip.attach(close, layer, { text = HIDE_TIP, placement = "above" })
		titleBar = {
			fill = fill,
			top = top,
			edge = edge(id.Sprite.RS3_HUD_WINDOW_TOP_TILE, BAR_H),
			close = close,
		}
	end

	-- Stop dragging by the band; save where the overlay ended up if it moved.
	local function stopDrag()
		local d = drag
		drag = nil
		if not d then
			return false
		end
		layout() -- the drag layer back over the band
		if d.moved and panel then
			local settings = app.settings ---@type Settings
			settings.overlayX, settings.overlayY = panel.root.x, panel.root.y
			app.defer(actions.saveSettings)()
		end
		return false
	end

	-- Our own parts on the plugin layer (the drag layer, the bar's X) hide with the
	-- panel here. PrettyUI 1.4.0 hides its components while the world map has focus
	-- (src/core/world_map.lua): every top-level component made through
	-- Components.new (prettyui.NewComponent), so the panel's root and these two
	-- as well, by setting `hidden` and putting back what it was when the map closes
	-- (a tick or more later). This follows the root's `hidden` too, so the parts
	-- hide however PrettyUI hides the panel; left showing, the drag layer would take
	-- clicks over the map. Our writes here only ever agree with PrettyUI's: true
	-- while the panel is hidden, false once it's back.
	-- ponytail: read from 1.4.0's source (Nov 2026), not yet seen in the client.
	local function followPanelHidden()
		local root = panel and panel.root
		if not root then
			return
		end
		local hidden = root.hidden == true or root.visibleGlobal == false
		if hidden == partsHidden then
			return
		end
		partsHidden = hidden
		if hidden and drag then
			stopDrag()
		end
		if dragLayer then
			dragLayer.hidden = hidden
		end
		if titleBar then
			titleBar.close.hidden = hidden
		end
	end

	-- The drag layer: on the plugin layer (not in the panel), so that once a drag
	-- starts it can cover the whole screen and keep receiving the held mouse, as
	-- PrettyUI's window title bars do. Moves follow the raw mouse, so they don't
	-- depend on where the hook's x, y are measured from once the layer has grown.
	local function buildDragLayer(layer)
		local d = native(ui.Layer, layer, true)
		d.clickthrough = false
		setCursor(d, config.Cursor and config.Cursor.TOPLEVEL_V2_MOVE)
		d:Subscribe(ui.Hook.ONCLICK, HOOK_ID, function(component, x, y)
			closeMenuLater()
			if not panel or interfaceLocked() then
				return false
			end
			local raw = Mouse.GetPosition()
			if not raw then
				return false
			end
			drag = {
				rawX = raw.x,
				rawY = raw.y,
				scale = screenScale(component, x, y, raw),
				x = panel.root.x,
				y = panel.root.y,
				heldAt = tickCount,
			}
			panel.root:MoveToFront()
			d:MoveToFront()
			if titleBar then
				titleBar.close:MoveToFront()
			end
			return false
		end)
		local function move()
			local held, p = drag, panel
			local raw = held and p and Mouse.GetPosition()
			if not (held and p and raw) then
				return false
			end
			held.heldAt = tickCount
			if not held.expanded then
				held.expanded = true
				d:SetPos(0, 0)
				d:SetSize(layer.width, layer.height)
			end
			local root = p.root
			local x = math.floor(held.x + (raw.x - held.rawX) / held.scale + 0.5)
			local y = math.floor(held.y + (raw.y - held.rawY) / held.scale + 0.5)
			x = math.max(0, math.min(x, layer.width - root.width))
			y = math.max(0, math.min(y, layer.height - root.height))
			if x ~= root.x or y ~= root.y then
				root:SetPos(x, y)
				-- PrettyUI keeps its own idea of where the panel is (to hold it on screen
				-- when the game window resizes); Clamp updates it and moves the resize
				-- handles and Alt-drag layer along.
				clampBounds(p)
				held.moved = true
				placeHandles() -- the bar's X comes along
				if menu then
					closeMenu() -- it would be left behind
				end
			end
			return false
		end
		d:Subscribe(ui.Hook.ONHOLD, HOOK_ID, move)
		d:Subscribe(ui.Hook.ONRELEASE, HOOK_ID, stopDrag)
		d:Subscribe(ui.Hook.ONDRAGCOMPLETE, HOOK_ID, stopDrag)
		return d
	end

	-- What the cells borrow from the overlay (src/ui/overlay/cells.lua).
	local cellHost = {
		app = app,
		button = button,
		delayedTip = delayedTip,
		forwardsWheel = forwardsWheel,
		toggleMenu = function(t)
			toggleMenu(t)
		end,
		menuOpenFor = function(t)
			return menu ~= nil and menu.timer == t
		end,
	}

	-- Open the action menu under a cell's menu button (or under a compact cell), or close
	-- it if it is open for that timer.
	toggleMenu = function(t)
		local wasFor = menu and menu.timer
		closeMenu()
		local cell = cells[t]
		local layer = app.layer()
		if wasFor == t or not cell or not panel or not layer then
			return
		end
		local x = panel.root.x + PANEL_BORDER + cell.anchorX - Menus.MENU_W -- right edges line up
		local y = panel.root.y + PANEL_BORDER + band + cell.anchorY + 2 - scrollOffset()
		local index, count = 0, #app.timers
		for i, other in ipairs(app.timers) do
			if other == t then
				index = i
			end
		end
		-- Compact cells have no pause button, so their menu has Pause / Resume (not
		-- once done: Restart covers that).
		-- Not while the timer waits for the time: what's left isn't known, so it can't pause.
		-- No Stop sound here: full cells have their speaker button, and a click on a
		-- compact one stops the alarm before this opens.
		local pause = not LAYOUTS[layoutName].buttons and t.remaining > 0 and not Timers.isWaiting(t)
		menu = {
			panel = Menus.actions(app, layer, x, y, t, {
				pause = pause,
				index = index,
				count = count,
				oneColumn = builtLines >= count, -- one timer per line, whatever the layout
				close = closeMenu,
				moved = function()
					reopenMenuFor = t
				end,
			}),
			timer = t,
		}
	end

	-- The header's layout menu under the icon: the layouts, the current one greyed
	-- out, and the Compact checkbox; closed again by the icon, a choice, or a click
	-- elsewhere.
	toggleLayoutMenu = function()
		local wasOpen = menu and menu.layout
		closeMenu()
		local layer = app.layer()
		if wasOpen or not panel or not header or not layer then
			return
		end
		local btnRoot = header.layoutBtn.root
		local x = panel.root.x + PANEL_BORDER + btnRoot.x + BTN - Menus.LAYOUT_MENU_W -- right edges line up
		local y = panel.root.y + PANEL_BORDER + btnRoot.y + BTN + 2 -- the header doesn't scroll
		menu = { panel = Menus.layouts(app, layer, x, y, LAYOUTS[layoutName], closeMenu), layout = true }
	end

	-- The panel's heights at `width`, frame and band included, for the layout as
	-- built: the least (one line of cells), the one that shows every line, and the most
	-- (the game window's height, `layerH`; nil: no limit); and the cells per line
	-- and lines at that width.
	local function heightsFor(width, layerH)
		local _, per, lines = fit(layoutName, width, #app.timers, nil, nil, builtColumns)
		local chrome = band + 2 * PANEL_BORDER + builtExtra
		local minH = chrome + linesHeight(layoutName, 1)
		local allH = chrome + linesHeight(layoutName, lines)
		return minH, allH, math.max(minH, math.floor(layerH or allH)), per, lines
	end

	local buildingOld -- the parts a build has taken over and not yet dropped
	local function buildParts()
		dirty = false
		closeMenu()
		-- Keep the old panel until the new one exists. PrettyUI drops its per-tick
		-- Logic subscriptions (resize handles, Alt-drag) when its last panel is
		-- destroyed and re-adds them for the next; we rebuild inside our own Logic
		-- tick, and a subscription dropped and re-added under the same name during
		-- one dispatch is lost for good (UberMouse/rsplugins docs/api-concepts.md,
		-- "Dispatch edge cases"): the resize edges would stay hidden and Alt-drag
		-- would stop after a rebuild.
		if drag and panel and interfaceLoaded(builtInterfaceID) then
			stopDrag() -- save where a drag in progress got to, rather than snap back
		end
		local old = takeParts()
		buildingOld = old
		local function dropOld()
			buildingOld = nil
			dropParts(old)
		end

		local settings = app.settings ---@type Settings
		local layer = app.layer()
		if not settings.overlayVisible or not layer then
			dropOld()
			return
		end
		builtInterfaceID = layer.interfaceID

		layoutName = layoutOf(settings)
		builtColumns = columnsOf(settings)
		if LAYOUTS[layoutName].fitsNames then
			measureCards(LAYOUTS[layoutName], app.timers)
		end
		-- Drawn no wider than the screen, but the saved width stays as chosen: a game
		-- window made narrower for a while mustn't shrink the overlay for good. Only
		-- a resize by hand (applyResize) changes it.
		settings.overlayWidth = clampWidth(settings.overlayWidth)
		local width = clampWidth(settings.overlayWidth, layer.width)
		-- The fixed band on top: the header; else, while the interface is unlocked,
		-- the thin bar to drag by; else nothing. The cells start right under the
		-- header, else PAD down. PAD below the last line, like the sides.
		local showHeader = settings.overlayHeader ~= false
		builtLocked = interfaceLocked()
		band = showHeader and HEADER_H or not builtLocked and BAR_BAND or 0
		listTop = showHeader and 0 or PAD
		local shownNotice = Notices.of(app)
		local noticeH = shownNotice and ROW_GAP + NOTICE_H or 0
		builtExtra = listTop + noticeH + PAD
		-- The height, frame (PANEL_BORDER top and bottom) included: all the lines,
		-- or as set by hand (at least one line), and no taller than the game window;
		-- the rest scrolls. Like the width, a height set by hand is kept as chosen.
		builtManual = settings.overlayManualHeight == true
		builtLayerH = layer.height
		local minH, height, maxH = heightsFor(width, layer.height)
		if builtManual then
			local chosen = tonumber(settings.overlayHeight)
			if chosen then
				height = chosen
			else
				-- Just switched to by hand (or reset): fix the height it has now, so
				-- it stops following the timers before the first drag of an edge.
				settings.overlayHeight = math.max(minH, math.min(math.floor(height), maxH))
				app.defer(actions.saveSettings)()
			end
		end
		local wanted = math.max(minH, math.floor(height))
		height = math.min(wanted, maxH)
		builtCapped = height < wanted
		local _, per, lines, scrolls = measure(width, height)
		builtPerLine, builtLines, builtScrolls = per, lines, scrolls
		local listH = linesHeight(layoutName, lines)
		contentH = listTop + listH + noticeH + PAD -- what scrolls: everything under the band

		local p = prettyui.Panel.new(layer, {
			categoryID = "auto",
			x = settings.overlayX,
			y = settings.overlayY,
			width = width,
			height = height,
			backgroundAlpha = backgroundAlpha(),
			-- By hand, PrettyUI shows the scrollbar as the height needs it.
			scrollable = scrolls or builtManual,
			contentHeight = contentH,
			-- Width only, unless the height is set by hand; not while the game's
			-- interface is locked (rebuilt when the lock changes).
			resizable = not builtLocked,
			minWidth = MIN_WIDTH,
			minHeight = builtManual and minH or height,
			maxHeight = builtManual and maxH or height,
			-- Alt-drag moves it even while the game's interface is locked. PrettyUI's
			-- lock would also stop resizing, which `resizable` above sees to instead.
			respectInterfaceLock = false,
			onPositionChange = function(_, movedX, movedY)
				settings.overlayX, settings.overlayY = movedX, movedY
				-- Deferred: PersistentDB fails in PrettyUI's context. The menu would be
				-- left behind where the overlay was, so close it.
				app.defer(function()
					closeMenu()
					actions.saveSettings()
				end)()
			end,
		})
		panel = p
		altHover = false
		local altLayer = p.dockDragLayer
		if altLayer and altLayer.Subscribe then
			altLayer:Subscribe(ui.Hook.ONMOUSEOVER, HOOK_ID, function(component, x, y)
				altHover = true
				local ok, raw = pcall(Mouse.GetPosition)
				local at = type(x) == "number" and type(y) == "number"
				pointerScale = screenScale(component or altLayer, at and x or 0, at and y or 0, at and ok and raw or nil)
				return true
			end)
			altLayer:Subscribe(ui.Hook.ONMOUSELEAVE, HOOK_ID, function()
				altHover = false
				return true
			end)
		end
		if not builtManual then
			guard.run("overlay: width-only resize handles", ResizeHandles.widthOnly, p)
		end
		-- PrettyUI has no resize callback, but its resize handles call SetSize.
		-- That runs as PrettyUI, so only note it; onTick lays out and saves.
		local baseSetSize = p.SetSize
		rawSetSize = baseSetSize
		p.SetSize = function(self, w, h)
			baseSetSize(self, w, h)
			if self == panel then
				resized = true
			end
		end

		local content = p.content
		-- The band goes in the frame container, above PrettyUI's scroll area, which
		-- is moved down to start under it (PrettyUI 1.3.0 internals; without them the
		-- band is drawn over the top of the cells, which still works).
		local frame = p.dock and p.dock.container
		local scroll = p.dock and p.dock.scroll
		local banded = false
		if frame and scroll and scroll.root and scroll.SetSize then
			banded = guard.run("overlay: the band above the scroll area", function()
				scroll.root:SetPos(0, band)
				scroll:SetSize(0, -band, 1.0, 1.0)
			end)
			if not banded then
				pcall(function()
					scroll.root:SetPos(0, 0) -- back where PrettyUI put it, should SetSize have failed
				end)
			end
		end
		if not banded then
			frame = content
		end
		container = frame ~= content and frame or nil
		if container then
			registerTipContext(p, container, layer)
			closesMenu(container)
		end
		-- A click anywhere on the overlay that no button takes closes the action menu.
		-- Made first, so it sits behind everything; cells and labels are clickthrough,
		-- so their clicks land here. The frame's clicks reach the panel root. (The game
		-- API has no global click event.)
		catcher = native(ui.Layer, content)
		catcher:SetPos(0, 0)
		catcher.clickthrough = false
		closesMenu(catcher)
		forwardsWheel(catcher)
		closesMenu(p.root)

		if showHeader then
			header = buildHeader(frame)
		end
		if not builtLocked then
			-- Unlocked: drag by the header, or by the thin bar.
			if not showHeader then
				buildTitleBar(frame, layer)
			end
			dragLayer = buildDragLayer(layer)
			if titleBar then
				titleBar.close:MoveToFront() -- over the drag layer
			end
		end
		if #app.timers == 0 then
			emptyText = text(content, PAD, listTop + 4, 20, 20, Components.TEXT_PAUSED)
			emptyText.content = showHeader and "No timers yet. Click + to add one."
				or "No timers yet. Add one from the plugin window."
		end
		local spec = LAYOUTS[layoutName]
		for _, t in ipairs(app.timers) do
			cells[t] = Cells.build(cellHost, content, t, spec)
		end
		if shownNotice then
			-- src/time/sync.lua sets timeStatus and clockStale, and asks for a rebuild
			-- when they change.
			local label = text(content, PAD, listTop + listH + ROW_GAP, 20, NOTICE_H, Components.TEXT_DONE)
			label.enabled = true -- a click on it closes a menu, as anywhere on the overlay
			closesMenu(label)
			forwardsWheel(label)
			-- The tooltip goes on an (i) after the text (placed by layout()), as in the
			-- plugin window: hovering plain text for one isn't obvious.
			local icon = native(ui.Sprite, content)
			icon.spriteID = InfoIcon.SPRITE
			icon:SetSize(InfoIcon.SIZE, InfoIcon.SIZE)
			icon.enabled = true -- receive hover, for the tooltip
			closesMenu(icon) -- the tooltip makes it take clicks
			forwardsWheel(icon)
			tooltips[#tooltips + 1] = prettyui.Tooltip.attach(icon, content, { text = shownNotice.tip, placement = "above" })
			notice = { label = label, icon = icon, text = shownNotice.text }
		end
		layout()
		-- contentHeight is set through the options: Panel itself has no SetContentHeight
		-- (only its inner content owners do).
		refresh()
		frameShown = nil
		applyFrame(true)
		dropOld() -- now that the new panel holds PrettyUI's subscriptions
	end

	-- Build (or rebuild) the overlay. Should it fail partway (a PrettyUI internal
	-- changed, say), drop both what it made and the old parts it took over, then pass
	-- the error on (main.lua notes it, src/guard.lua): the next try (main.lua retries
	-- while it isn't built) starts clean, rather than leaving another panel behind.
	local function build()
		local before = panel
		local ok, err = pcall(buildParts)
		if not ok then
			reopenMenuFor = nil -- not for a later build to open unasked
			local old = buildingOld
			buildingOld = nil
			if old then
				pcall(dropParts, old)
			end
			-- Failed before taking the old parts over (closing the menu, ending a drag): the
			-- overlay as it was is still whole, so keep it, and try the rebuild again next
			-- tick (each of those steps forgets its own state first, so it isn't hit again).
			if old or panel ~= before then
				pcall(destroyPanel)
			else
				dirty = true
			end
			error(err, 0)
		end
	end

	-- The width that shows the timers without wrapping, for the plugin window's
	-- "Auto-fit width" (Layout.fitWidth), measured against the overlay as built (its
	-- header, the notice line): nil while it isn't (hidden), as without a layer.
	local function fitWidth()
		local layer = app.layer()
		if not layer or not panel then
			return nil
		end
		-- The lines get the overlay's height (set by hand), else up to the game window's.
		local tallest = builtManual and panel.height or layer.height
		return Layout.fitWidth(app.settings, app.timers, layer.width, tallest - band - 2 * PANEL_BORDER, builtExtra)
	end

	-- While the width is dragged, with the height not set by hand: the height follows
	-- the lines the new width needs, as build() would size it, so none end up out of
	-- sight below. Scrolling is left to the rebuild once the drag settles: not while
	-- it scrolls, and lines past the game window's height (the height stops there)
	-- stay hidden, with no scrollbar, until then. Uses PrettyUI 1.3.0 internals: the
	-- panel's and its resize controller's min/max height pin the height (so the top
	-- and bottom edges can't change it), and the controller keeps the height it
	-- finds on the panel when the drag moves.
	local function followHeight()
		if builtManual or builtScrolls or not panel or not rawSetSize then
			return
		end
		local layer = app.layer()
		local _, wanted, maxH, per, lines = heightsFor(panel.width, layer and layer.height)
		local height = math.min(wanted, maxH)
		builtCapped = height < wanted
		builtPerLine, builtLines = per, lines -- so the settled resize doesn't rebuild for it
		if height == panel.height then
			return
		end
		panel.minHeight, panel.maxHeight = height, height
		for _, resize in ipairs({ panel.dockResize, panel.overlayResize }) do
			resize.minHeight, resize.maxHeight = height, height
		end
		rawSetSize(panel, panel.width, height)
		-- Taller, PrettyUI may push it up to stay on screen (without onPositionChange,
		-- so the saved y stays). Shorter again, back down towards where it was put, as
		-- a rebuild would place it, rather than staying up until the next rebuild.
		local savedY = tonumber(app.settings.overlayY)
		local root = panel.root
		if savedY and layer then
			local y = math.max(0, math.min(savedY, math.floor(layer.height) - height))
			if y > root.y then
				root:SetPos(root.x, y)
				clampBounds(panel)
			end
		end
		contentH = builtExtra + linesHeight(layoutName, lines)
		local scroll = panel.dock and panel.dock.scroll
		if scroll and scroll.SetContentHeight then
			scroll:SetContentHeight(contentH)
		end
	end

	-- After a resize: lay the parts out again, and save the new width (and height,
	-- if set by hand, and the position: dragging the left or top edge moves the
	-- panel) once the edge has been still for 25 ticks, rather than on every tick.
	local function applyResize()
		resized = false
		if not panel then
			return
		end
		closeMenu()
		followHeight()
		layout()
		refresh()
		local settings = app.settings ---@type Settings
		settings.overlayWidth = panel.width
		settings.overlayX = panel.root.x
		if builtManual then
			settings.overlayHeight = panel.height or settings.overlayHeight
			-- Dragging the top edge moves the panel, its bottom staying put: save the
			-- new y then. Otherwise leave y alone, as root.y may be where PrettyUI
			-- pushed the overlay to keep it on screen, not where it was put.
			local y = panel.root.y
			if restY and y ~= restY and y + (panel.height or 0) == restBottom then
				settings.overlayY = y
			end
		end
		saveIn = RESIZE_SAVE_TICKS
	end

	-- Once a resize has settled: rebuild to add or drop the scrollbar (by hand, the
	-- height decides it), or for a different number of cells per line that
	-- followHeight() didn't take in (while it scrolls, or by hand).
	local function settledResize()
		actions.saveSettings()
		if panel then
			local _, per, _, scrolls = measure(panel.width, panel.height or 0)
			if per ~= builtPerLine or scrolls ~= builtScrolls then
				dirty = true
			end
		end
	end

	local function pulse()
		for _, t in ipairs(app.timers) do
			local cell = cells[t]
			if cell then
				Cells.pulse(cell, t, app)
			end
		end
	end

	-- Update every cell in place (src/ui/overlay/cells.lua): name, countdown,
	-- progress fill, colours, buttons, and a compact cell's tooltip.
	refresh = function()
		if not panel or not interfaceLoaded(builtInterfaceID) then
			return
		end
		for _, t in ipairs(app.timers) do
			local cell = cells[t]
			if cell then
				Cells.refresh(cell, t, app)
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
		-- Forget a resized size still waiting to be saved ("Reset all settings").
		dropPendingSave = function()
			saveIn = 0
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
			if panel and not interfaceLoaded(builtInterfaceID) then
				-- The plugin layer's interface was unloaded: forget the panel without
				-- touching what's on it; main.lua builds a new one once the layer is back.
				-- A layer that's only missing for a while with its interface still loaded
				-- leaves the panel as it is. A safeguard: logging out to the lobby stops
				-- the plugin altogether (it comes back disabled), so that isn't this path.
				closeMenu()
				dropParts(takeParts())
			end
			followPanelHidden()
			if drag and tickCount - drag.heldAt > RELEASE_TICKS then
				-- ONHOLD repeats while the button is held: none for a while means the
				-- release never reached us (say, let go outside the game window). End
				-- the drag, or the drag layer would stay over the whole screen.
				stopDrag()
			end
			if panel and refreshDue and interfaceLocked() ~= builtLocked then
				-- The interface was locked or unlocked: rebuild to add or drop the drag
				-- layer and the resize edges (and, with the header hidden, the title bar).
				dirty = true
			end
			if panel and refreshDue then
				-- The game window changed height: rebuild if the overlay no longer fits,
				-- or was cut to the old height (it may now get more room).
				local layer = app.layer()
				if layer and layer.height ~= builtLayerH then
					builtLayerH = layer.height
					if builtCapped or layer.height < (panel.height or 0) then
						dirty = true
					end
				end
			end
			if panel and not drag then
				-- PrettyUI raises the panel when an Alt-drag or a resize starts, which
				-- puts it over our drag layer: raise that again once it's over. And keep
				-- the drag layer on the band wherever the panel went (Alt-drag, or held on
				-- screen as the game window resized).
				local busy = panel.dragState ~= nil or (panel.dockResize and panel.dockResize.dragState) ~= nil
				if dragLayer then
					if panelBusy and not busy then
						dragLayer:MoveToFront()
						if titleBar then
							titleBar.close:MoveToFront()
						end
					end
					local root = panel.root
					if root.x ~= placedX or root.y ~= placedY then
						placedX, placedY = root.x, root.y
						placeHandles()
					end
				end
				panelBusy = busy
				if not busy and not resized then
					-- Not while a resize waits for applyResize(): a top edge moved in the
					-- same tick as the release would look unmoved, and its y not saved.
					restY, restBottom = panel.root.y, panel.root.y + (panel.height or 0)
				end
			end
			if panel and app.settings.overlayBorder == false then
				applyFrame() -- Alt pressed or let go
			end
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
			delayedTips.onTick()
		end,
		destroy = destroyPanel,
		fitWidth = fitWidth,
		isBuilt = function()
			return panel ~= nil
		end,
		-- Apply settings.overlayOpacity to the background, without a rebuild (the
		-- plugin window's slider calls this as it moves).
		setOpacity = function()
			if not interfaceLoaded(builtInterfaceID) then
				return
			end
			local p = panel
			if p and not (p.dock and p.dock.background) then
				dirty = true -- no PrettyUI internals: rebuild to apply it
				return
			end
			applyFrame(true)
		end,
		-- Apply settings.overlayBorder, without a rebuild.
		applyBorder = function()
			applyFrame(true)
		end,
	}
end

return M
