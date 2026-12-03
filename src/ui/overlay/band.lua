-- src/ui/overlay/band.lua — The overlay's band: the fixed strip along its top, and
-- moving the overlay by it.
--
-- The band sits in the panel's frame container, above PrettyUI's scroll area
-- (src/ui/overlay/overlay.lua moves that down to start under it), so it stays put
-- while the cells scroll. It is the header: the TIMERS title and the Add, Layout,
-- and Hide buttons (the plugin window can hide it). With the header hidden and the
-- game's interface unlocked, it is a thin bar instead, to drag the overlay by, with
-- an X at its right end; hidden and locked, there's no band at all.
--
-- While the interface is unlocked, a drag layer over the header (up to its buttons)
-- or the bar (short of its X) moves the overlay. Alt-drag is PrettyUI's own, and
-- moves it either way.
--
-- Built with the panel and gone with it: take() hands over its parts on the plugin
-- layer (the drag layer, the bar's X) for the overlay to destroy; the rest is in
-- the panel's frame container, destroyed with the panel.

local Layout = require("src/ui/overlay/layout") -- the sizes
local Components = require("src/ui/overlay/components") -- native components, the lock, the mouse's scale

local M = {}

local native, rect, text = Components.native, Components.rect, Components.text
local setCursor = Components.setCursor
local HOOK_ID = Components.HOOK_ID

local PAD = Layout.PAD
local HEADER_TOP = Layout.HEADER_TOP
local HEADER_H = Layout.HEADER_H
local BTN = Layout.BTN
local BTN_GAP = Layout.BTN_GAP
local PANEL_BORDER = Layout.PANEL_BORDER
local LAYOUTS = Layout.LAYOUTS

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
local TITLE = 0xD2A84EFF -- the header's TIMERS

-- The band's height: the header's, else (unlocked) the bar's, else none.
function M.heightFor(showHeader, locked)
	return showHeader and HEADER_H or not locked and BAR_BAND or 0
end

-- The band for one overlay. `host` lends the overlay's own parts:
--   app: settings (overlayX, overlayY), defer(fn), and actions: openEditor(t?),
--     setOverlayVisible(bool), saveSettings()
--   button(parent, sprite, tip, action, keepMenu) -> a SpriteButton the overlay keeps
--   addTooltip(handle): a Tooltip.attach handle, destroyed with the panel
--   closesMenu(component): a click on it closes the open menu
--   closeMenuLater(): close it on the next tick (from a click)
--   closeMenu(), menuOpen() -> whether a menu is open
--   toggleLayoutMenu(): the header's layout menu
--   panel() -> the overlay's Panel (nil while there's none)
--   clampBounds(panel): tell PrettyUI where the panel is now
--   ticks() -> the overlay's tick count
function M.create(host)
	local app = host.app
	local actions = app.actions

	local height = 0 -- as built
	local header ---@type { hideBtn: PrettyUI.SpriteButton, plusBtn: PrettyUI.SpriteButton, layoutBtn: PrettyUI.SpriteButton }? nil while hidden
	local dragLayer ---@type ui.Layer? on the plugin layer over the header or bar: drags the overlay (unlocked)
	local titleBar ---@type { fill: ui.Rectangle, top: ui.Rectangle, edge: ui.Sprite, close: ui.Sprite }?
	local dragW = 0 -- the header's draggable width (left of its buttons)
	local placedX, placedY -- where the panel was when the band was last placed after it moved
	local drag ---@type { rawX: number, rawY: number, scale: number, x: number, y: number, expanded: boolean?, moved: boolean?, heldAt: integer }?
	local partsHidden = false -- our parts on the plugin layer hidden with the panel (followPanelHidden)

	-- The header, in the frame container (`content` here) above the scrolling cells:
	-- its title and buttons.
	local function buildHeader(content, layoutName)
		local title = text(content, PAD, HEADER_TOP, 90, 20, TITLE) -- clear of the header buttons at MIN_WIDTH
		title.content = "TIMERS"
		title.enabled = true -- receive hover, for the tooltip (as prettyui.Text does)
		host.closesMenu(title) -- the tooltip makes it take clicks
		-- Above the title: left-aligned with it, just above the panel's top edge.
		-- Seen while the interface is locked (unlocked, the drag layer covers the title).
		host.addTooltip(prettyui.Tooltip.attach(title, content, {
			text = "Unlock the game's interface to resize the overlay or drag it by its header. Alt-drag moves it either way.",
			placement = "above",
		}))
		return {
			hideBtn = host.button(content, "HIDE", HIDE_TIP, function()
				actions.setOverlayVisible(false)
			end),
			plusBtn = host.button(content, "PLUS", "Add timer", function()
				actions.openEditor(nil)
			end),
			-- The layout choice, as in the plugin window: a menu of them under the icon.
			layoutBtn = host.button(content, LAYOUTS[layoutName].base == "list" and "LIST_LAYOUT" or "GRID_LAYOUT",
				"Layout<br>" .. Layout.LAYOUT_TIP .. "<br>- Compact: "
					.. Layout.COMPACT_TIP:gsub("^%u", string.lower), function()
					host.toggleLayoutMenu()
				end, true),
		}
	end

	-- With the header hidden and the interface unlocked: the thin bar along the
	-- top, in the frame container (the drag layer over it takes the clicks), with
	-- the game's HUD window edge under it. place() sizes it.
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
			host.closeMenuLater()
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
		host.addTooltip(prettyui.Tooltip.attach(close, layer, { text = HIDE_TIP, placement = "above" }))
		titleBar = {
			fill = fill,
			top = top,
			edge = edge(id.Sprite.RS3_HUD_WINDOW_TOP_TILE, BAR_H),
			close = close,
		}
	end

	-- Size the title bar to the frame, and put the drag layer over the bar or the
	-- header's title, unless a drag has it covering the screen.
	local function place()
		local panel = host.panel()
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
			dragLayer:SetSize(w, height)
		end
	end

	-- Stop dragging by the band; save where the overlay ended up if it moved.
	local function stopDrag()
		local d = drag
		drag = nil
		if not d then
			return false
		end
		place() -- the drag layer back over the band
		local panel = host.panel()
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
		local panel = host.panel()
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
			host.closeMenuLater()
			local panel = host.panel()
			if not panel or Components.interfaceLocked() then
				return false
			end
			local raw = Mouse.GetPosition()
			if not raw then
				return false
			end
			drag = {
				rawX = raw.x,
				rawY = raw.y,
				scale = Components.screenScale(component, x, y, raw),
				x = panel.root.x,
				y = panel.root.y,
				heldAt = host.ticks(),
			}
			panel.root:MoveToFront()
			d:MoveToFront()
			if titleBar then
				titleBar.close:MoveToFront()
			end
			return false
		end)
		local function move()
			local held, p = drag, host.panel()
			local raw = held and p and Mouse.GetPosition()
			if not (held and p and raw) then
				return false
			end
			held.heldAt = host.ticks()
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
				host.clampBounds(p)
				held.moved = true
				place() -- the bar's X comes along
				if host.menuOpen() then
					host.closeMenu() -- it would be left behind
				end
			end
			return false
		end
		d:Subscribe(ui.Hook.ONHOLD, HOOK_ID, move)
		d:Subscribe(ui.Hook.ONRELEASE, HOOK_ID, stopDrag)
		d:Subscribe(ui.Hook.ONDRAGCOMPLETE, HOOK_ID, stopDrag)
		return d
	end

	---@class BandOptions
	---@field showHeader boolean
	---@field locked boolean the interface lock it's built for
	---@field layoutName string the header's layout icon

	return {
		-- Build the band in the panel's frame container (`frame`), its parts that
		-- move the overlay on the plugin layer (`layer`).
		---@param opts BandOptions
		build = function(frame, layer, opts)
			height = M.heightFor(opts.showHeader, opts.locked)
			if opts.showHeader then
				header = buildHeader(frame, opts.layoutName)
			end
			if not opts.locked then
				-- Unlocked: drag by the header, or by the thin bar.
				if not opts.showHeader then
					buildTitleBar(frame, layer)
				end
				dragLayer = buildDragLayer(layer)
				if titleBar then
					titleBar.close:MoveToFront() -- over the drag layer
				end
			end
		end,
		-- Lay the band out across `bandW` (the frame's inner width, over the
		-- scrollbar too), and place the drag layer and the bar's X.
		layout = function(bandW)
			local hideX = bandW - PAD - BTN
			dragW = bandW
			if header then
				header.hideBtn.root:SetPos(hideX, HEADER_TOP)
				-- Right to left: hide, layout, add.
				header.layoutBtn.root:SetPos(hideX - BTN - BTN_GAP * 2, HEADER_TOP)
				header.plusBtn.root:SetPos(hideX - 2 * (BTN + BTN_GAP * 2), HEADER_TOP)
				dragW = hideX - 2 * (BTN + BTN_GAP * 2) - BTN_GAP -- up to the buttons
			end
			place()
		end,
		-- The header's layout button (the layout menu drops from it); nil without a header.
		layoutButton = function()
			return header and header.layoutBtn
		end,
		dragging = function()
			return drag ~= nil
		end,
		stopDrag = stopDrag,
		-- Forget the band, handing over its parts on the plugin layer for destroying.
		take = function()
			local parts = { dragLayer = dragLayer, barClose = titleBar and titleBar.close }
			header, dragLayer, titleBar, drag = nil, nil, nil, nil
			partsHidden = false
			return parts
		end,
		-- Per tick: hide with the panel, and end a drag whose release never came.
		onTick = function()
			followPanelHidden()
			if drag and host.ticks() - drag.heldAt > RELEASE_TICKS then
				-- ONHOLD repeats while the button is held: none for a while means the
				-- release never reached us (say, let go outside the game window). End
				-- the drag, or the drag layer would stay over the whole screen.
				stopDrag()
			end
		end,
		-- Per tick, while not dragging: PrettyUI raises the panel when an Alt-drag or
		-- a resize starts, which puts it over the drag layer: `raise` once that's over
		-- raises it again. And keep the drag layer on the band wherever the panel went
		-- (Alt-drag, or held on screen as the game window resized).
		follow = function(raise)
			local panel = host.panel()
			if not (panel and dragLayer) then
				return
			end
			if raise then
				dragLayer:MoveToFront()
				if titleBar then
					titleBar.close:MoveToFront()
				end
			end
			local root = panel.root
			if root.x ~= placedX or root.y ~= placedY then
				placedX, placedY = root.x, root.y
				place()
			end
		end,
	}
end

return M
