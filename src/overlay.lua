-- src/overlay.lua — The always-visible timers overlay (PrettyUI standalone Panel).
--
-- A semi-transparent PrettyUI Panel on the plugin build layer. It follows the
-- game's interface lock, like the game's own interfaces: locked, it can't be
-- moved or resized; unlocked, drag its header (or, with the header hidden, the
-- thin bar it then shows along its top) or hold Alt and drag anywhere to move it, and drag its
-- left or right edge to resize it. Its height fits its timers, up to the game
-- window's height, then it scrolls; with overlaySettings.manualHeight its top and
-- bottom edges set the height instead. Position, width and that height are saved.
-- The header (which the plugin window can hide) holds the title and Add / Hide
-- buttons and stays put while the timers below it scroll; one cell per timer,
-- laid out as the plugin window chooses (overlaySettings.layout, and .compact for
-- the smaller version of either):
--
--   list     one row each, countdown centred as in Alt1:
--              [fill....] Name ...        12:34              (||) (:)
--            split into overlaySettings.columns side-by-side columns sharing the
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
-- Rows are hand-built from native components (like Chore Tracker's rows),
-- because PrettyUI has no progress bar and its flow rows can't layer a fill
-- behind text. Buttons are PrettyUI SpriteButtons with tooltips. The action
-- menu is a second, small PrettyUI Panel on the plugin layer (PrettyUI's
-- MiniMenu only extends the game's right-click menu).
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

local store = require("src/store") -- the default width and the narrowest column
local textfit = require("src/textfit")
local InfoIcon = require("src/info_icon") -- the notice line's (i), carrying its tooltip
local Pulse = require("src/pulse")
local TimerColours = require("src/timers") -- fillOf / doneOf (app.Timers in create)

local M = {}

-- Layout, in interface units.
local DEFAULT_WIDTH = store.OVERLAY_DEFAULTS.width
local MIN_WIDTH = 180 -- the header's title and buttons; a list row's name still gets about 40 px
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
local WARN_H = 20 -- the notice line under the rows (the time, or the game clock hidden)
local WARN_ICON_GAP = 4 -- between the notice and its (i)
-- While main.lua doesn't know the time yet (app.timeStatus), in place of the
-- "game clock hidden" warning: timers that were running wait for it.
local TIME_NOTICES = {
	checking = {
		text = "Checking the time...",
		tip = "Timers that were running wait for the time, to count the time you were away."
			.. " The game clock gives only whole minutes, and right after a relog its reading may"
			.. " be an old one, so they can wait until its minute next changes (up to a minute).",
		-- Added only while plugin.json offers chat access (app.chatOffered; DORMANT:
		-- src/monitors/chat_clock.lua OFFERED).
		chatTip = " With chat access allowed (Plugin Hub), the exact time comes from a chat line"
			.. " instead, without the wait.",
	},
	unknown = {
		text = "Time unknown: show the game clock",
		tip = "Timers that were running can't count the time you were away until the plugin"
			.. " knows the time. Show the game clock (Settings > Interfaces > Game Clock).",
	},
	-- The same, while chat access isn't granted: it gives the time too (from a chat line).
	-- Only while plugin.json offers it (DORMANT: src/monitors/chat_clock.lua OFFERED).
	noChat = {
		text = "Time unknown: show clock / allow chat",
		tip = "Timers that were running can't count the time you were away until the plugin"
			.. " knows the time. Show the game clock (Settings > Interfaces > Game Clock), or"
			.. " allow this plugin chat access in the Plugin Hub: it then reads the time from"
			.. " a chat line it posts.",
	},
}
local WARN_TEXT = "Game clock hidden: timers will wait at login"
local WARN_TIP = "The game only updates its clock while the clock is shown. If it's still"
	.. " hidden at your next login, running timers wait until you show it (Settings >"
	.. " Interfaces > Game Clock) to count the time you were away."
-- Cells per layout and size (layoutOf): stretched to fill (a list's columns, at
-- least `minW`), or `fitsNames`. Cells fill each line left to right, then the next.
-- `columns`: split into the plugin window's number of columns, as many as fit at
-- `minW` each. `buttons`: pause and menu buttons (else the cell takes the click
-- and has a tooltip). `time`: the countdown beside the name, centred ("centre") or
-- at the right ("right"), its text `textY` down; on a line of its own ("below");
-- or not shown. `fitsNames`: each as wide as its name needs (`nameExtra` more for
-- its insets and buttons), `minW` to `maxW`, packed onto lines (packCards).
local CELL_GAP = 4
-- The narrowest a list column gets, kept low so the columns asked for show as
-- soon as they can still be read: the name (38 px or more), the centred countdown
-- and the buttons, about a lone column in the narrowest overlay; compact, without
-- buttons and with the countdown at the right, the name 34 px or more.
local LIST_MIN_W = 160
local LIST_COMPACT_MIN_W = 110
local PILL_PAD = 4 -- a compact card's name, in from each side
-- A compact cell's marker while its alarm keeps playing: the game's speaker icon
-- (the one PrettyUI's AUDIO button shows), in place of a pill's name, or just left
-- of a row's countdown. Only a marker: the cell takes the click.
local SPEAKER = 16
local SPEAKER_GAP = 4
-- A full list row at least this wide has room for Pause and Restart as two
-- buttons (the default 300 px overlay's one column has); narrower, they share one.
local LIST_WIDE_W = 240
local LAYOUTS = {
	list = { base = "list", minW = LIST_MIN_W, h = ROW_H, columns = true, buttons = true,
		time = "centre", textY = 4 },
	listCompact = { base = "list", compact = true, minW = LIST_COMPACT_MIN_W, h = 22, columns = true,
		time = "right", textY = 1 },
	-- The name 6 in, then the buttons on the right (BTN and 4 either side); at least
	-- wide enough for any countdown on the line below.
	cards = { base = "cards", fitsNames = true, nameExtra = 12 + BTN + 4, minW = 110, maxW = 220, h = 44,
		buttons = true, time = "below" },
	-- The name PILL_PAD in from each side.
	cardsCompact = { base = "cards", compact = true, fitsNames = true, nameExtra = 2 * PILL_PAD, minW = 40,
		maxW = 140, h = 22 },
}
-- Cards: each as wide as its name needs, within its layout's `minW` to `maxW`;
-- longer names are cut to fit. Measured from the timers at each build (a renamed
-- timer rebuilds) into `cardWidths`, in the timers' order.
local cardWidths = {} ---@type integer[]
local function measureCards(spec, timers, Timers)
	local widths = {}
	for i, t in ipairs(timers) do
		local display = Timers.displayName(t)
		local w = textfit.width(display) or #display * 8
		widths[i] = math.max(spec.minW, math.min(spec.maxW, math.ceil(w) + spec.nameExtra))
	end
	return widths
end
-- A card's width in lines of `inner` width: as measured, but no wider than a line
-- (its name is cut to fit). `fallbackW`: for a timer added since the build, until
-- the rebuild.
local function cardWidth(i, inner, fallbackW)
	return math.max(1, math.min(cardWidths[i] or fallbackW, inner))
end
-- The first `count` cards on lines of `inner` width, in order: each goes on the
-- current line if it fits, else starts the next. Each card's x and line (from 0),
-- and the number of lines.
local function packCards(inner, count, fallbackW)
	local xs, lineOf, x, line = {}, {}, 0, 0
	for i = 1, count do
		local w = cardWidth(i, inner, fallbackW)
		if x > 0 and x + w > inner then
			x, line = 0, line + 1
		end
		xs[i], lineOf[i] = x, line
		x = x + w + CELL_GAP
	end
	return xs, lineOf, line + 1
end
-- Compact list rows: the countdown's text ends this far in from the right.
local TIME_RIGHT_PAD = 6
-- The layout choices, in the order offered (plugin window and the header's menu),
-- and the tooltips that explain them and Compact (<br> breaks lines in game text,
-- as in PrettyUI's own tooltips).
M.LAYOUT_CHOICES = {
	{ key = "list", label = "List" },
	{ key = "cards", label = "Cards" },
}
M.LAYOUT_TIP = "- List: one line per timer, in side-by-side columns as the overlay widens,"
	.. " up to the plugin window's Max columns"
	.. "<br>- Cards: side by side, each as wide as its name needs, wrapping onto new lines"
M.COMPACT_TIP = "Smaller timers without buttons: click one for its actions, hover it for"
	.. " the details. Compact cards show just the name."
local LAYOUT_MENU_W = 150
-- The panel's frame sprites (PrettyUI's panel surface: src/panel.lua createSurface in
-- 1.3.x, src/core/panel_surface.lua in 1.4.0), hidden with the border.
local FRAME_PARTS = { "top", "bottom", "left", "right", "topLeft", "topRight", "bottomLeft", "bottomRight" }
local BORDER_REVEAL_ALPHA = 0.5
local BORDER_REVEAL_FRAME = 0.35 -- the frame, when it shows only while customising
local SCROLLBAR = 18 -- PrettyUI's scrollbar (16) and its gap (2), taken from the content width
local PANEL_BORDER = 4 -- PrettyUI Panel frame; content starts inside it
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
local HIDE_TIP = "Hide (show again from the plugin's ribbon window)"
local MENU_W = 110
local MENU_PAD = 6
local MENU_ITEM_H = 24 -- PrettyUI SimpleButton text height
local MENU_GAP = 4
-- Menu height for `lines` lines of items.
local function menuHeight(lines)
	return 2 * PANEL_BORDER + 2 * MENU_PAD + lines * MENU_ITEM_H + (lines - 1) * MENU_GAP
end
local HOOK_ID = "persistenttimers"
-- A drag by the header or bar with no ONHOLD for this many ticks has ended.
local RELEASE_TICKS = 25
-- Finished-timer pulse (src/pulse.lua), updated every PULSE_EVERY ticks.
local PULSE_EVERY = 2

-- Colours, 0xRRGGBBAA. TEXT is PrettyUI's default body colour.
local TEXT = 0xE7D7B0FF
local TEXT_PAUSED = 0x9A8F78FF
local TEXT_DONE = 0xFFC04DFF
local TITLE = 0xD2A84EFF
local TRACK = 0x00000080
-- Bar colours ("RRGGBB": a timer's own, else the plugin window's defaults, else
-- Timers.DEFAULT_FILL / DEFAULT_DONE; Timers.fillOf / doneOf) at FILL_ALPHA;
-- paused stays grey. The built-in finished amber pulses to FILL_DONE_BRIGHT.
local FILL_ALPHA = 0xCC
local FILL_PAUSED = 0x4A4A4ACC
local FILL_DONE_BRIGHT = 0xD9A030CC -- the built-in amber's pulse: from it to this
local ROW_BORDER = 0x8A7650C0 -- thin outline around each row

-- A native component, through PrettyUI's NewComponent (its component-ID guards).
-- Inside a PrettyUI host it takes the host's ID allocation. Made straight on the
-- plugin layer it's a root of its own, so `root` opts it in to automatic
-- allocation (categoryID = "auto"), as AGENTS.md asks of every root: else
-- PrettyUI uses its legacy allocation, to be dropped in PrettyUI v2.
local function native(kind, parent, root)
	return prettyui.NewComponent(kind, parent, root and { categoryID = "auto" } or nil)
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
local mix = Pulse.mix

-- "RRGGBB" as 0xRRGGBBAA at FILL_ALPHA.
local function fillRgba(hex)
	return (tonumber(hex, 16) or 0) << 8 | FILL_ALPHA
end

local function runningFill(t, settings)
	return fillRgba(TimerColours.fillOf(t, settings))
end

-- A finished timer's colour, and its pulse's dim and bright ends.
local function doneColours(t, settings)
	local hex = TimerColours.doneOf(t, settings)
	local c = fillRgba(hex)
	if hex == TimerColours.DEFAULT_DONE then
		return c, c, FILL_DONE_BRIGHT
	end
	return c, Pulse.ends(c)
end

-- Width-only resizing. PrettyUI places all twelve resize handles (edges and both
-- arms of each corner) whatever the min/max sizes, so the top, bottom and corners
-- showed resize cursors that couldn't do anything. PrettyUI's handle geometry is
-- kept (it re-places handles every tick); only what each handle does changes:
--   * top/bottom edges and their corner arms ("n", "s", "*_h"): hidden and
--     clickthrough, so they show no cursor and can't be grabbed (clickthrough alone
--     still showed the vertical cursor in the client). PrettyUI shows an enabled
--     handle again on every refresh, so they're hidden again after each;
--   * the corner arms on the left/right edges ("*_v"): the horizontal cursor. With
--     the height fixed, dragging one only changes the width, like the side edges.
-- PrettyUI resets a handle's clickthrough and cursor only when it enables or
-- disables it, so those are re-applied just then, not every tick. Relies on PrettyUI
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
			local vertical = key ~= "e" and key ~= "w" and key:sub(-2) ~= "_v"
			if vertical and not handle.hidden then
				handle.hidden = true
			end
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

-- Whether the interface with this id is still loaded (no id: assume so). A
-- component of an unloaded interface must not be touched, not even to read its
-- id (PrettyUI's rule): that can crash the client, past any pcall. So the id is
-- read at build, while the plugin layer is there, and checked by number.
local function interfaceLoaded(id)
	if id == nil then
		return true
	end
	local ok, iface = pcall(function()
		return ui.Interfaces:GetInterface(id)
	end)
	return ok and iface ~= nil
end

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

-- No maximum of our own: as wide as the screen (the layer) allows. A list's
-- columns widen with it (and fit more, up to its columns), cards fit more per line.
local function clampWidth(w, screenWidth)
	local width = math.max(MIN_WIDTH, math.floor(tonumber(w) or DEFAULT_WIDTH))
	if type(screenWidth) == "number" and screenWidth >= MIN_WIDTH then
		width = math.min(width, screenWidth)
	end
	return width
end

-- The LAYOUTS key for the settings: the layout (list unless cards), compact or not.
local function layoutOf(settings)
	local base = settings.layout == "cards" and "cards" or "list"
	return settings.compact == true and base .. "Compact" or base
end

-- The list's columns, as the plugin window set them.
local function columnsOf(settings)
	return store.columns(settings.columns) or store.OVERLAY_DEFAULTS.columns
end

-- Cells that fit on one line of `inner` width. A list: `columns`, or as many of
-- them as fit at the layout's `minW`.
local function perLine(name, inner, columns)
	local spec = LAYOUTS[name]
	local most = math.max(1, (inner + CELL_GAP) // (spec.minW + CELL_GAP))
	if spec.columns then
		return math.max(1, math.min(most, columns or 1))
	end
	return most
end

-- Cells per line for `count` timers. A list never has more columns than timers
-- (3 timers never get 4); stretched (cellWidth), they fill the width.
local function perLineFor(name, inner, count, columns)
	local per = perLine(name, inner, columns)
	if LAYOUTS[name].columns and count > 0 then
		per = math.min(per, count)
	end
	return per
end

-- A list cell's width: the line's width shared out.
local function cellWidth(inner, per)
	return (inner - (per - 1) * CELL_GAP) // per
end

-- Height of `lines` lines of cells, with gaps between (not after).
local function linesHeight(name, lines)
	lines = math.max(lines, 1)
	return lines * LAYOUTS[name].h + (lines - 1) * CELL_GAP
end

-- How `count` cells fit a panel `width` wide: the width cells get (the content
-- less PAD each side, and less the scrollbar when they don't fit), cells per line,
-- lines, and whether it scrolls: when the lines and `extra` (what else scrolls with
-- them) are taller than `room`, the scrolling area's height (nil: never). Build,
-- layout and the resize check all use this, so they agree. PrettyUI's
-- panel.contentWidth doesn't take the scrollbar off, so it isn't used for this.
-- `columns`: the list's columns.
-- Cards have no set number per line: their lines stand in for it (what a resize
-- compares to decide on a rebuild).
local function fit(name, width, count, room, extra, columns)
	local function arrange(inner)
		if LAYOUTS[name].fitsNames then
			local _, _, lines = packCards(inner, count, LAYOUTS[name].minW)
			return lines, lines
		end
		local per = perLineFor(name, inner, count, columns)
		return per, math.max(1, math.ceil(count / per))
	end
	local inner = width - 2 * PANEL_BORDER - 2 * PAD
	local per, lines = arrange(inner)
	local scrolls = room ~= nil and (extra or 0) + linesHeight(name, lines) > room
	if scrolls then
		inner = inner - SCROLLBAR
		per, lines = arrange(inner)
	end
	return inner, per, lines, scrolls
end

-- app fields used:
--   timers, Timers, overlaySettings ({ x, y, width, visible, showHeader, layout, columns,
--     opacity, manualHeight, height? }), layer() -> parent
--   clockStale: show the "game clock hidden" warning
--   timeStatus: nil (the time is known), "checking", "unknown" or "noChat": a notice instead
--   chatOffered: plugin.json offers chat access (the "checking" tip suggests it only then)
--   defer(fn), ticks() -> Event.Logic ticks since load
--   isSoundRepeating(t): its alarm keeps playing (the speaker button, or marker, shows)
--   now() -> the wall-clock time in Unix seconds, nil while unknown (end times)
--   endsAt(t) -> when a running timer ends (Unix seconds; late rather than early)
--   actions: openEditor(t?), togglePause(t), restart(t), confirmDelete(t),
--            moveTimer(t, delta), setOverlayVisible(bool), setOverlayLayout(key),
--            saveOverlay(), stopSound(t)
function M.create(app)
	local Timers = app.Timers
	local actions = app.actions

	local panel ---@type PrettyUI.Panel?

	local buttons = {} ---@type PrettyUI.SpriteButton[] destroyed with the panel
	local tooltips = {} -- Tooltip.attach handles, destroyed with the panel
	local header -- { catcher, title, hideBtn, plusBtn, empty? }
	-- Per timer: { layer, track, fill, border, name, time?, mainBtn?, menuBtn?, tip?,
	-- w, h (cell size), anchorX, anchorY (bottom-right of what the menu drops from),
	-- nameW, shown* }
	local rows = {}
	local layoutName = "list" -- the layout the panel was built with
	local builtColumns = 1 -- the list's columns it was built with
	local builtPerLine = 1 -- cells per line it was built for
	local builtScrolls = false -- whether it was built with a scrollbar
	local builtManual = false -- built with overlaySettings.manualHeight (height resizable)
	local builtLayerH -- the plugin layer's height it was built for (caps the height)
	local builtCapped = false -- the height was cut to the plugin layer's
	local builtExtra = 0 -- what scrolls with the lines of cells: their top gap, the warning, PAD
	local innerWidth = DEFAULT_WIDTH - 2 * PANEL_BORDER - 2 * PAD
	local contentH = 0
	local rawSetSize -- PrettyUI's Panel:SetSize, before build() wrapped it
	local dirty = false -- rebuild requested (deferred to the next tick)
	local resized = false -- the panel's width changed; lay out on the next tick
	local saveIn = 0 -- ticks until the new width is saved (0 = nothing pending)
	local tickCount = 0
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
		return (tonumber(app.overlaySettings.opacity) or 60) / 100
	end
	-- With the border hidden (overlaySettings.showBorder off), the frame shows only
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
		local hideable = app.overlaySettings.showBorder == false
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
	-- Wheel turns over something that takes the mouse (a cell's buttons, a compact cell, the
	-- click catcher) stop there: pass them on to the scrolling area, as PrettyUI's
	-- own parts do (1.3.0 internals: the scroll controller's handler; without it,
	-- return true, passing the turn on).
	local function forwardsWheel(component)
		component:Subscribe(ui.Hook.ONSCROLLWHEEL, HOOK_ID, function(c, delta)
			local scroll = panel and panel.dock and panel.dock.scroll
			local handler = scroll and scroll._onScrollWheel
			if handler then
				return handler(c, delta)
			end
			return true
		end)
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
	-- components (the drag layer, the bar's X) are only touched while it is.
	local function dropParts(parts)
		for _, b in ipairs(parts.buttons) do
			b:Destroy()
		end
		for _, tip in ipairs(parts.tooltips) do
			tip:Destroy()
		end
		if interfaceLoaded(parts.interfaceID) then
			if parts.barClose then
				parts.barClose:Destroy()
			end
			if parts.dragLayer then
				parts.dragLayer:Destroy()
			end
		end
		if parts.container and prettyui.Tooltip.unregisterContext then
			prettyui.Tooltip.unregisterContext(parts.container)
		end
		if parts.panel then
			parts.panel:Destroy()
		end
	end

	-- Hand over the panel and what we made for it, and forget them, for dropParts():
	-- now (destroyPanel) or once the new panel exists (build).
	local function takeParts()
		local parts = { panel = panel, buttons = buttons, tooltips = tooltips, dragLayer = dragLayer,
			container = container, barClose = titleBar and titleBar.close, interfaceID = builtInterfaceID }
		panel, buttons, tooltips, rows, header, resized = nil, {}, {}, {}, nil, false
		partsHidden = false
		dragLayer, container, titleBar, drag = nil, nil, nil, nil
		return parts
	end

	local function destroyPanel()
		closeMenu()
		dropParts(takeParts())
	end

	-- A cell's countdown text, as Alt1 showed it: PAUSED / DONE / the time left; or
	-- WAITING for a timer that waits for the time to be known.
	local function statusOf(t)
		return Timers.isWaiting(t) and "WAITING" or Timers.isPaused(t) and "PAUSED" or t.remaining <= 0 and "DONE"
			or Timers.countdownLabel(t.remaining)
	end

	-- The notice line under the rows, { text, tip }, or nil: the time while it isn't
	-- known, else the game clock hidden.
	local function notice()
		if app.timeStatus then
			local shown = TIME_NOTICES[app.timeStatus]
			if shown and shown.chatTip and app.chatOffered then
				return { text = shown.text, tip = shown.tip .. shown.chatTip }
			end
			return shown
		end
		if app.clockStale then
			return { text = WARN_TEXT, tip = WARN_TIP }
		end
	end

	-- List rows: place the countdown at its text's width, centred or (compact) at
	-- the right, and return the name's width, the room left of it.
	local function placeTime(r, status)
		local tw = timeWidth(status)
		local x = r.timeRight and r.w - TIME_RIGHT_PAD - tw or r.w // 2 - tw // 2
		r.time:SetPos(x, r.textY)
		r.time:SetSize(tw, 20)
		r.timeW = tw
		r.placedSound = r.soundShown
		-- A full row's buttons: with a third (wide) or the speaker button showing, the
		-- centred countdown moves left only as far as it must to clear them.
		if r.stopBtn and not r.timeRight and (r.soundShown or r.wide) then
			local n = r.wide and 3 or 2
			local left = r.w - n * BTN - (n - 1) * BTN_GAP - 4
			if r.soundShown then
				left = left - BTN_GAP - BTN
			end
			x = math.min(x, left - 6 - tw)
			r.time:SetPos(x, r.textY)
		end
		-- A compact row's speaker, while shown, between the name and the countdown.
		if r.speaker and r.soundShown then
			x = x - SPEAKER - SPEAKER_GAP
			r.speaker:SetPos(x, ((r.h or SPEAKER) - SPEAKER) // 2)
		end
		-- Centred, its text is in the middle of the box; at the right, its end, so
		-- the box's spare width is the gap to the name.
		return math.max(20, x - (r.timeRight and 6 or 10))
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
		if not panel or not header then
			return
		end
		-- Cells keep clear of the scrollbar.
		innerWidth = panel.width - 2 * PANEL_BORDER - 2 * PAD - (showsScrollbar() and SCROLLBAR or 0)
		header.catcher:SetSize(innerWidth + 2 * PAD, contentH)
		-- The band spans the whole frame, over the scrollbar too.
		local bandW = panel.width - 2 * PANEL_BORDER
		local x = bandW - PAD - BTN
		dragW = bandW
		if header.hideBtn then
			header.hideBtn.root:SetPos(x, HEADER_TOP)
			-- Right to left: hide, layout, add.
			header.layoutBtn.root:SetPos(x - BTN - BTN_GAP * 2, HEADER_TOP)
			header.plusBtn.root:SetPos(x - 2 * (BTN + BTN_GAP * 2), HEADER_TOP)
			dragW = x - 2 * (BTN + BTN_GAP * 2) - BTN_GAP -- up to the buttons
		end
		placeHandles()
		if header.empty then
			header.empty:SetSize(innerWidth, 20)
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
		if header.warning then
			-- Under the last line: a width drag can change the number of lines.
			header.warning:SetPos(PAD, listTop + linesHeight(layoutName, lines) + ROW_GAP)
			-- Its (i) right after the text, which is cut to leave room for it.
			local textW = innerWidth - InfoIcon.SIZE - WARN_ICON_GAP
			local fitted = textfit.fit(header.warningText or WARN_TEXT, textW)
			header.warning:SetSize(textW, WARN_H)
			header.warning.content = fitted
			local y = listTop + linesHeight(layoutName, lines) + ROW_GAP
			local shownW = math.min(textW, textfit.width(fitted) or textW)
			header.warningIcon:SetPos(PAD + shownW + WARN_ICON_GAP, y + (WARN_H - InfoIcon.SIZE) // 2)
		end
		local cellW, h = per and cellWidth(innerWidth, per), spec.h
		for i, t in ipairs(app.timers) do
			local r = rows[t]
			if r then
				local w, x, line
				if pillX then
					w, x, line = cardWidth(i, innerWidth, spec.minW), PAD + pillX[i], pillLine[i]
				else
					local col = (i - 1) % per
					line = (i - 1) // per
					w, x = cellW, PAD + col * (cellW + CELL_GAP)
				end
				local y = listTop + line * (h + CELL_GAP)
				r.w, r.h = w, h
				r.wide = r.restartBtn ~= nil and w >= LIST_WIDE_W -- refresh() follows it
				r.layer:SetPos(x, y)
				r.layer:SetSize(w, h)
				r.track:SetSize(w, h)
				r.border:SetSize(w, h)
				local nameW
				if r.timeW then
					nameW = placeTime(r, statusOf(t))
				elseif spec.time == "below" then
					-- Two lines, each with one button on the right: the name beside the
					-- pause / restart button, the countdown beside the menu button.
					nameW = w - 12 - BTN - 4
					-- The countdown line, less the speaker button while it shows (refresh()).
					r.timeLineW = w - 12 - BTN - 4
					r.time:SetSize(r.timeLineW - (r.soundShown and BTN + BTN_GAP or 0), 20)
				else
					nameW = w - 2 * PILL_PAD
					if r.speaker then
						r.speaker:SetPos((w - SPEAKER) // 2, (h - SPEAKER) // 2) -- the pill's middle
					end
				end
				r.name:SetSize(nameW, 20)
				if r.mainBtn and spec.time == "below" then
					-- Stacked on the right: pause / restart by the name, the menu below.
					local btnX = x + w - BTN - 4
					r.mainBtn.root:SetPos(btnX, y + 2)
					r.menuBtn.root:SetPos(btnX, y + 22)
					r.stopBtn.root:SetPos(btnX - BTN - BTN_GAP, y + 22) -- by the menu, under the name
					r.anchorX, r.anchorY = btnX + BTN, y + 22 + BTN
				elseif r.mainBtn then
					-- Pause (or the shared Pause / Restart), Restart when wide, the menu.
					local n = r.wide and 3 or 2
					local btnX = x + w - n * BTN - (n - 1) * BTN_GAP - 4
					local btnY = y + (h - BTN) // 2
					r.mainBtn.root:SetPos(btnX, btnY)
					if r.restartBtn then
						r.restartBtn.root.hidden = not r.wide
						r.restartBtn.root:SetPos(btnX + BTN + BTN_GAP, btnY)
					end
					r.menuBtn.root:SetPos(btnX + (n - 1) * (BTN + BTN_GAP), btnY)
					r.stopBtn.root:SetPos(btnX - BTN - BTN_GAP, btnY)
					r.anchorX, r.anchorY = btnX + n * BTN + (n - 1) * BTN_GAP, btnY + BTN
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

	-- The header, in the frame container (`content` here) above the scrolling cells.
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
		header.hideBtn = button(content, "HIDE", HIDE_TIP, function()
			actions.setOverlayVisible(false)
		end)
		header.plusBtn = button(content, "PLUS", "Add timer", function()
			actions.openEditor(nil)
		end)
		-- The layout choice, as in the plugin window: a menu of them under the icon.
		header.layoutBtn = button(content, LAYOUTS[layoutName].base == "list" and "LIST_LAYOUT" or "GRID_LAYOUT",
			"Layout<br>" .. M.LAYOUT_TIP .. "<br>- Compact: " .. M.COMPACT_TIP, function()
				toggleLayoutMenu()
			end, true)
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
			local settings = app.overlaySettings
			settings.x, settings.y = panel.root.x, panel.root.y
			app.defer(actions.saveOverlay)()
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
				if p.dockBounds then
					p.dockBounds:Clamp()
				end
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

	-- One timer's cell for the current layout; layout() places and sizes it.
	local function buildCell(content, t)
		local cell = native(ui.Layer, content)
		cell.clickthrough = true

		local track = rect(cell, TRACK)
		local fill = rect(cell, runningFill(t, app.overlaySettings))
		local border = rect(cell, ROW_BORDER)
		border.fill = false -- outline, drawn inward
		border.outlineThickness = 1

		local spec = LAYOUTS[layoutName]
		local r = { layer = cell, track = track, fill = fill, border = border, textY = spec.textY }
		if spec.time == "centre" or spec.time == "right" then
			r.timeRight = spec.time == "right"
			r.timeW = TIME_W_FALLBACK -- placed and sized by layout()
			r.name = text(cell, 6, spec.textY, 20, 20, TEXT)
			r.time = text(cell, 0, spec.textY, TIME_W_FALLBACK, 20, TEXT,
				r.timeRight and ui.AlignMode.BOTTOMRIGHT or ui.AlignMode.CENTRE)
		elseif spec.time == "below" then -- the name over the countdown
			r.name = text(cell, 6, 2, 20, 20, TEXT)
			r.time = text(cell, 6, 22, 20, 20, TEXT)
		else -- a pill: just the name
			r.name = text(cell, PILL_PAD, 1, 20, 20, TEXT)
		end
		-- Let clicks on the labels through to the cell or the catcher behind.
		r.name.clickthrough = true
		if r.time then
			r.time.clickthrough = true
		end
		if not spec.buttons then
			-- No buttons: the cell takes the click (opens the menu) and shows the
			-- details in a tooltip, which refresh() keeps up to date. While its alarm
			-- keeps playing, the click also stops it (Restart is then one more click,
			-- as without the alarm).
			cell.clickthrough = false
			local openMenu = app.defer(function()
				if app.isSoundRepeating(t) then
					actions.stopSound(t)
					if menu and menu.timer == t then
						return -- already open: stopping it doesn't close it
					end
				end
				toggleMenu(t)
			end)
			cell:Subscribe(ui.Hook.ONCLICK, HOOK_ID, function()
				openMenu()
				return true
			end)
			forwardsWheel(cell)
			r.speaker = native(ui.Sprite, cell) -- shown by refresh() while the alarm repeats
			r.speaker.spriteID = id.Sprite.RS3_AUDIO_OPTION_ICONS_5
			r.speaker:SetSize(SPEAKER, SPEAKER)
			r.speaker.clickthrough = true
			r.speaker.hidden = true
			r.tip = prettyui.Tooltip.attach(cell, content, { text = Timers.displayName(t), placement = "above" })
			tooltips[#tooltips + 1] = r.tip
		else
			-- Buttons go on the panel content, not the cell (see button()).
			-- Pause / resume, or restart once done (refresh() keeps the icon in step).
			r.mainBtn = button(content, "PAUSE", "Pause", function()
				if t.remaining <= 0 then
					if not r.wide then -- wide, it's greyed out: Restart is its own button
						actions.restart(t)
					end
				else
					actions.togglePause(t)
				end
			end)
			r.menuBtn = button(content, "MENU", "More actions", function()
				toggleMenu(t)
			end, true)
			-- While its alarm keeps playing ("Repeat sound until dismissed"): the game's
			-- speaker, left of the main button (a card's: of the menu button, by the
			-- countdown). Silences it without restarting, or pausing a repeating timer.
			r.stopBtn = button(content, "AUDIO", "Stop sound", function()
				actions.stopSound(t)
			end)
			r.stopBtn.root.hidden = true -- refresh() shows it
			-- A wide list row's own Restart (layout() shows it), so the main button
			-- can stay Pause / Resume.
			if spec.time == "centre" then
				r.restartBtn = button(content, "REFRESH", "Restart", function()
					actions.restart(t)
				end)
				r.restartBtn.root.hidden = true
				forwardsWheel(r.restartBtn.root)
			end
			forwardsWheel(r.mainBtn.root)
			forwardsWheel(r.menuBtn.root)
			forwardsWheel(r.stopBtn.root)
		end
		rows[t] = r
	end

	-- Open the action menu under a cell's menu button (or under a compact cell), or close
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
		local y = panel.root.y + PANEL_BORDER + band + row.anchorY + 2 - scrollOffset()
		local index, count = 0, #app.timers
		for i, other in ipairs(app.timers) do
			if other == t then
				index = i
			end
		end
		local reorder = count > 1
		-- Compact cells have no pause button, so their menu has Pause / Resume (not
		-- once done: Restart covers that).
		-- Not while the timer waits for the time: what's left isn't known, so it can't pause.
		local pauseItem = not LAYOUTS[layoutName].buttons and t.remaining > 0 and not Timers.isWaiting(t)
		-- No Stop sound here: full cells have their speaker button, and a click on a
		-- compact one stops the alarm before this opens.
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

	-- The header's layout menu under the icon: the layouts, the current one greyed
	-- out, and the Compact checkbox; closed again by the icon, a choice, or a click
	-- elsewhere.
	toggleLayoutMenu = function()
		local wasOpen = menu and menu.layout
		closeMenu()
		local layer = app.layer()
		if wasOpen or not panel or not header or not header.layoutBtn or not layer then
			return
		end
		local btnRoot = header.layoutBtn.root
		local x = panel.root.x + PANEL_BORDER + btnRoot.x + BTN - LAYOUT_MENU_W -- right edges line up
		local y = panel.root.y + PANEL_BORDER + btnRoot.y + BTN + 2 -- the header doesn't scroll
		local m = prettyui.Panel.new(layer, {
			categoryID = "auto",
			x = x,
			y = y,
			width = LAYOUT_MENU_W,
			height = menuHeight(#M.LAYOUT_CHOICES + 1), -- the checkbox row is a little shorter
			backgroundAlpha = 0.95,
			scrollable = false,
			respectInterfaceLock = false,
			layout = { padding = MENU_PAD, startY = MENU_PAD, rowGap = MENU_GAP },
		})
		menu = { panel = m, layout = true }
		local itemW = LAYOUT_MENU_W - 2 * PANEL_BORDER - 2 * MENU_PAD
		local spec = LAYOUTS[layoutName]
		for _, choice in ipairs(M.LAYOUT_CHOICES) do
			local key = choice.key
			-- Runs as PrettyUI: defer, then close the menu (it holds this button).
			local b = m:AddSimpleButton(choice.label, app.defer(function()
				closeMenu()
				actions.setOverlayLayout(key)
			end), { width = itemW })
			b:SetDisabled(key == spec.base)
		end
		m:AddCheckboxButton({ { text = "Compact", value = "compact", selected = spec.compact == true } }, {
			onChange = app.defer(function(_, _, _, selected)
				closeMenu()
				actions.setOverlayCompact(selected)
			end),
		})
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
		if drag and panel and interfaceLoaded(builtInterfaceID) then
			stopDrag() -- save where a drag in progress got to, rather than snap back
		end
		local old = takeParts()
		local function dropOld()
			dropParts(old)
		end

		local settings = app.overlaySettings
		local layer = app.layer()
		if not settings.visible or not layer then
			dropOld()
			return
		end
		builtInterfaceID = layer.interfaceID

		layoutName = layoutOf(settings)
		builtColumns = columnsOf(settings)
		if LAYOUTS[layoutName].fitsNames then
			cardWidths = measureCards(LAYOUTS[layoutName], app.timers, Timers)
		end
		-- Drawn no wider than the screen, but the saved width stays as chosen: a game
		-- window made narrower for a while mustn't shrink the overlay for good. Only
		-- a resize by hand (applyResize) changes it.
		settings.width = clampWidth(settings.width)
		local width = clampWidth(settings.width, layer.width)
		-- The fixed band on top: the header; else, while the interface is unlocked,
		-- the thin bar to drag by; else nothing. The cells start right under the
		-- header, else PAD down. PAD below the last line, like the sides.
		local showHeader = settings.showHeader ~= false
		builtLocked = interfaceLocked()
		band = showHeader and HEADER_H or not builtLocked and BAR_BAND or 0
		listTop = showHeader and 0 or PAD
		local warnH = notice() and ROW_GAP + WARN_H or 0
		builtExtra = listTop + warnH + PAD
		-- The height, frame (PANEL_BORDER top and bottom) included: all the lines,
		-- or as set by hand (at least one line), and no taller than the game window;
		-- the rest scrolls. Like the width, a height set by hand is kept as chosen.
		builtManual = settings.manualHeight == true
		builtLayerH = layer.height
		local chrome = band + 2 * PANEL_BORDER
		local _, _, allLines = fit(layoutName, width, #app.timers, nil, nil, builtColumns)
		local minH = chrome + builtExtra + linesHeight(layoutName, 1)
		local maxH = math.max(minH, math.floor(layer.height))
		local height = chrome + builtExtra + linesHeight(layoutName, allLines)
		if builtManual then
			local chosen = tonumber(settings.height)
			if chosen then
				height = chosen
			else
				-- Just switched to by hand (or reset): fix the height it has now, so
				-- it stops following the timers before the first drag of an edge.
				settings.height = math.max(minH, math.min(math.floor(height), maxH))
				app.defer(actions.saveOverlay)()
			end
		end
		local wanted = math.max(minH, math.floor(height))
		height = math.min(wanted, maxH)
		builtCapped = height < wanted
		local _, per, lines, scrolls = measure(width, height)
		builtPerLine, builtScrolls = per, scrolls
		local listH = linesHeight(layoutName, lines)
		contentH = listTop + listH + warnH + PAD -- what scrolls: everything under the band

		local p = prettyui.Panel.new(layer, {
			categoryID = "auto",
			x = settings.x,
			y = settings.y,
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
			horizontalResizeOnly(p)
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
		if frame and scroll and scroll.root and scroll.SetSize then
			scroll.root:SetPos(0, band)
			scroll:SetSize(0, -band, 1.0, 1.0)
		else
			frame = content
		end
		container = frame ~= content and frame or nil
		if container then
			registerTipContext(p, container, layer)
			closesMenu(container)
		end
		header = {}
		-- A click anywhere on the overlay that no button takes closes the action menu.
		-- Made first, so it sits behind everything; rows and labels are clickthrough,
		-- so their clicks land here. The frame's clicks reach the panel root. (The game
		-- API has no global click event.)
		local catcher = native(ui.Layer, content)
		catcher:SetPos(0, 0)
		catcher.clickthrough = false
		closesMenu(catcher)
		forwardsWheel(catcher)
		closesMenu(p.root)
		header.catcher = catcher

		if showHeader then
			buildHeader(frame)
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
			local empty = text(content, PAD, listTop + 4, 20, 20, TEXT_PAUSED)
			empty.content = showHeader and "No timers yet. Click + to add one."
				or "No timers yet. Add one from the plugin window."
			header.empty = empty
		end
		for _, t in ipairs(app.timers) do
			buildCell(content, t)
		end
		local shown = notice()
		if shown then
			-- main.lua sets timeStatus and clockStale, and asks for a rebuild when they change.
			local warn = text(content, PAD, listTop + listH + ROW_GAP, 20, WARN_H, TEXT_DONE)
			warn.enabled = true -- a click on it closes a menu, as anywhere on the overlay
			closesMenu(warn)
			forwardsWheel(warn)
			-- The tooltip goes on an (i) after the text (placed by layout()), as in the
			-- plugin window: hovering plain text for one isn't obvious.
			local icon = native(ui.Sprite, content)
			icon.spriteID = InfoIcon.SPRITE
			icon:SetSize(InfoIcon.SIZE, InfoIcon.SIZE)
			icon.enabled = true -- receive hover, for the tooltip
			closesMenu(icon) -- the tooltip makes it take clicks
			forwardsWheel(icon)
			tooltips[#tooltips + 1] = prettyui.Tooltip.attach(icon, content, { text = shown.tip, placement = "above" })
			header.warning = warn
			header.warningIcon = icon
			header.warningText = shown.text
		end
		layout()
		-- contentHeight is set through the options: Panel itself has no SetContentHeight
		-- (only its inner content owners do).
		refresh()
		frameShown = nil
		applyFrame(true)
		dropOld() -- now that the new panel holds PrettyUI's subscriptions
	end

	-- The width that shows the timers without wrapping, for the plugin window's
	-- "Auto-fit width": cards, every card on one line; a list, its columns as wide
	-- as the longest name in full beside its countdown and the buttons (if any)
	-- need, and no narrower than a column gets. Too wide for the
	-- game window (the layer): the fewest lines that fit, split as evenly as possible.
	-- Frame included, and the scrollbar if the lines are taller than the overlay can
	-- be. Measured against the overlay as built (its header, the warning line): nil
	-- while it isn't (hidden), as without a layer.
	local function fitWidth()
		local layer = app.layer()
		if not layer or not panel then
			return nil
		end
		local settings = app.overlaySettings
		local name = layoutOf(settings)
		local spec = LAYOUTS[name]
		local count = #app.timers
		local columns = columnsOf(settings)
		local frame = 2 * PANEL_BORDER + 2 * PAD
		if spec.fitsNames then
			cardWidths = measureCards(spec, app.timers, Timers)
		end
		local cellW, per = nil, count
		if spec.columns then
			-- Each timer's name in full and the widest countdown it shows.
			-- Centred, the countdown leaves each half the name (or the buttons) and
			-- half of it; at the right (compact), the name, a gap and the countdown.
			local buttons = spec.buttons and 2 * BTN + BTN_GAP + 4 + 6 or 0
			local half, row = buttons, 0
			for _, t in ipairs(app.timers) do
				local display = Timers.displayName(t)
				local nameW = textfit.width(display) or #display * 8
				local timeW = math.max(timeWidth("PAUSED"), timeWidth("DONE"),
					timeWidth(Timers.countdownLabel(t.length or 0)), timeWidth(Timers.countdownLabel(t.remaining or 0)))
				half = math.max(half, math.max(nameW + 10, buttons) + timeW / 2)
				row = math.max(row, 6 + nameW + 6 + timeW + TIME_RIGHT_PAD)
			end
			cellW = math.max(spec.minW, spec.time == "right" and math.ceil(row) or 2 * math.ceil(half))
			-- As many columns as it will show: no more than the timers.
			per = math.min(columns, math.max(1, count))
		end
		-- The width that puts the timers on `lines` lines: cards, the narrowest width
		-- they pack into that many; a list, its columns (its lines follow from them).
		local function widthFor(lines)
			if spec.fitsNames then
				local lo, hi = 0, 0
				for i = 1, count do
					lo = math.max(lo, cardWidths[i])
					hi = hi + cardWidths[i] + (i > 1 and CELL_GAP or 0)
				end
				while lo < hi do
					local mid = (lo + hi) // 2
					if select(3, packCards(mid, count, spec.minW)) <= lines then
						hi = mid
					else
						lo = mid + 1
					end
				end
				return lo + frame
			end
			return per * (cellW + CELL_GAP) - CELL_GAP + frame
		end
		-- Plus the scrollbar (it comes off the cells' width) when the lines don't fit
		-- the overlay's height.
		local tallest = builtManual and panel and panel.height or layer.height
		local function fittedWidth(lines)
			local width = widthFor(lines)
			local _, _, allLines = fit(name, width, count, nil, nil, columns)
			if builtExtra + linesHeight(name, allLines) > tallest - band - 2 * PANEL_BORDER then
				width = width + SCROLLBAR
			end
			return width
		end
		-- The fewest lines that fit the screen, scrollbar included.
		local most = spec.columns and 1 or math.max(1, count) -- a list's lines follow its columns
		local lines, width = 1, fittedWidth(1)
		while lines < most and width > layer.width do
			lines = lines + 1
			width = fittedWidth(lines)
		end
		return clampWidth(width, layer.width)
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
		local _, per, lines = fit(layoutName, panel.width, #app.timers, nil, nil, builtColumns)
		local chrome = band + 2 * PANEL_BORDER
		local minH = chrome + builtExtra + linesHeight(layoutName, 1)
		local wanted = chrome + builtExtra + linesHeight(layoutName, lines)
		local maxH = math.max(minH, math.floor(layer and layer.height or wanted))
		local height = math.min(wanted, maxH)
		builtCapped = height < wanted
		builtPerLine = per -- so the settled resize doesn't rebuild for it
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
		local savedY = tonumber(app.overlaySettings.y)
		local root = panel.root
		if savedY and layer then
			local y = math.max(0, math.min(savedY, math.floor(layer.height) - height))
			if y > root.y then
				root:SetPos(root.x, y)
				if panel.dockBounds then
					panel.dockBounds:Clamp()
				end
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
		local settings = app.overlaySettings
		settings.width = panel.width
		settings.x = panel.root.x
		if builtManual then
			settings.height = panel.height or settings.height
			-- Dragging the top edge moves the panel, its bottom staying put: save the
			-- new y then. Otherwise leave y alone, as root.y may be where PrettyUI
			-- pushed the overlay to keep it on screen, not where it was put.
			local y = panel.root.y
			if restY and y ~= restY and y + (panel.height or 0) == restBottom then
				settings.y = y
			end
		end
		saveIn = 25
	end

	-- Once a resize has settled: rebuild to add or drop the scrollbar (by hand, the
	-- height decides it), or for a different number of cells per line that
	-- followHeight() didn't take in (while it scrolls, or by hand).
	local function settledResize()
		actions.saveOverlay()
		if panel then
			local _, per, _, scrolls = measure(panel.width, panel.height or 0)
			if per ~= builtPerLine or scrolls ~= builtScrolls then
				dirty = true
			end
		end
	end

	-- The fill colour of a finished row: steady, or pulsing if the timer asks to.
	local function doneFill(t)
		local steady, dim, bright = doneColours(t, app.overlaySettings)
		if not t.pulse then
			return steady
		end
		return mix(dim, bright, Pulse.amount(app.ticks()))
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
	-- pause/play button, and a compact cell's tooltip.
	refresh = function()
		if not panel or not interfaceLoaded(builtInterfaceID) then
			return
		end
		for _, t in ipairs(app.timers) do
			local row = rows[t]
			if row then
				local paused = Timers.isPaused(t)
				local done = t.remaining <= 0
				local status = statusOf(t)
				local soundRepeating = app.isSoundRepeating(t)
				-- Compact: the speaker while its alarm keeps playing; a pill shows it
				-- instead of its name, a row beside the countdown (placed below).
				-- Full: the speaker button, the same way (a list row's countdown clears it).
				if (row.speaker or row.stopBtn) and row.soundShown ~= soundRepeating then
					row.soundShown = soundRepeating
					if row.speaker then
						row.speaker.hidden = not soundRepeating
						if not row.time then
							row.name.hidden = soundRepeating
						end
					else
						row.stopBtn.root.hidden = not soundRepeating
						-- A card's countdown line makes room for it (the card keeps its width;
						-- a long countdown is cut meanwhile, below).
						if row.timeLineW then
							row.time:SetSize(row.timeLineW - (soundRepeating and BTN + BTN_GAP or 0), 20)
						end
						-- Hidden under the pointer (just clicked), it gets no mouse-leave, so
						-- its tooltip would stay up: take it down too.
						local tip = row.stopBtn.tooltip
						if not soundRepeating and type(tip) == "table" and tip.Hide then
							tip:Hide()
						end
					end
				end
				-- Column rows: a countdown that changed width (format, or PAUSED / DONE)
				-- is re-centred, and the name gets the room it leaves.
				if row.timeW and row.w and (timeWidth(status) ~= row.timeW or row.placedSound ~= row.soundShown) then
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
				row.fill.rgba = done and doneFill(t) or paused and FILL_PAUSED or runningFill(t, app.overlaySettings)
				row.fill:SetSize(math.floor((row.w or innerWidth) * Timers.progress(t) + 0.5), row.h or ROW_H)
				if row.time then
					-- A card's countdown, while the speaker button shortens its line, cut
					-- to fit ("DONE" always does; a repeating timer's time may not).
					row.time.content = row.timeLineW and soundRepeating
						and textfit.fit(status, row.timeLineW - BTN - BTN_GAP) or status
					row.time.rgba = colour
				end

				-- Main button: restart once done (its alarm stops with it), else resume /
				-- pause; on a wide row, with its own Restart beside it, only resume / pause,
				-- greyed out once done. Greyed out too while the timer waits for the time
				-- (what's left isn't known, so it can't pause).
				if row.mainBtn then
					local restarts = done and not row.wide
					local mode = restarts and "REFRESH" or paused and "PLAY" or "PAUSE"
					if row.modeShown ~= mode then
						row.mainBtn:SetSprite(mode)
						row.mainBtn:SetTooltip(restarts and "Restart" or paused and "Resume" or "Pause")
						row.modeShown = mode
					end
					local disabled = Timers.isWaiting(t) or (row.wide and done) or false
					if row.disabledShown ~= disabled then
						row.mainBtn:SetDisabled(disabled)
						row.disabledShown = disabled
					end
				end

				-- Compact: the full name and the countdown in its tooltip, and while it
				-- runs, when it ends (once the time is known).
				if row.tip then
					local now = app.now()
					local tipText = soundRepeating and display .. ": sound playing, click to stop it"
						or display .. ": " .. (Timers.isWaiting(t) and "waiting for the time"
						or paused and "paused, " .. Timers.countdownLabel(t.remaining) .. " left"
						or done and "done" or Timers.countdownLabel(t.remaining) .. " left"
						.. (now and ", " .. Timers.endTimeLabel(app.endsAt(t), now) or ""))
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
		-- Forget a resized width still waiting to be saved (main.lua's settings reset).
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
			if panel and app.overlaySettings.showBorder == false then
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
		end,
		destroy = destroyPanel,
		fitWidth = fitWidth,
		isBuilt = function()
			return panel ~= nil
		end,
		-- Apply overlaySettings.opacity to the background, without a rebuild (the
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
		-- Apply overlaySettings.showBorder, without a rebuild.
		applyBorder = function()
			applyFrame(true)
		end,
	}
end

return M
