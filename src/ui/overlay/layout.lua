-- src/ui/overlay/layout.lua — The overlay's layouts, and how its cells fit a width.
--
-- The sizes (interface units), the layouts' cells (LAYOUTS), and the arithmetic
-- that build, layout, and the resize checks in src/ui/overlay/overlay.lua share, so
-- they agree, and the plugin window's "Auto-fit width" (fitWidth). Measures text
-- (src/ui/common/textfit.lua) but builds nothing.

local Timers = require("src/timers") -- names and countdowns, to measure
local Settings = require("src/settings") -- the default width and columns
local textfit = require("src/ui/common/textfit")

local M = {}

-- Layout, in interface units.
local DEFAULT_WIDTH = Settings.DEFAULTS.overlayWidth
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
-- A compact cell's marker while there's something to dismiss: the game's speaker icon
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
-- timer rebuilds) into `cardWidths`, in the timers' order. Module-level, so it
-- outlives a load (AGENTS.md), but harmlessly: every build, and fitWidth, measures
-- again before anything reads it, and a timer added since falls back to `minW`.
-- timeWidths (above) is a plain cache, by the text's shape.
local cardWidths = {} ---@type integer[]
local function measureCards(spec, timers)
	local widths = {}
	for i, t in ipairs(timers) do
		local display = Timers.displayName(t)
		local w = textfit.width(display) or #display * 8
		widths[i] = math.max(spec.minW, math.min(spec.maxW, math.ceil(w) + spec.nameExtra))
	end
	cardWidths = widths
end
-- Card `i`'s width as measured (nil for a timer added since).
local function measuredWidth(i)
	return cardWidths[i]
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

-- PrettyUI's panel parts, taken from the width cells get.
local SCROLLBAR = 18 -- PrettyUI's scrollbar (16) and its gap (2), taken from the content width
local PANEL_BORDER = 4 -- PrettyUI Panel frame; content starts inside it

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
---@param settings Settings
local function layoutOf(settings)
	local base = settings.overlayLayout == "cards" and "cards" or "list"
	return settings.overlayCompact == true and base .. "Compact" or base
end

-- The list's columns, as the plugin window set them.
---@param settings Settings
local function columnsOf(settings)
	return Settings.columns(settings.overlayColumns) or Settings.DEFAULTS.overlayColumns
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
-- layout, and the resize check all use this, so they agree. PrettyUI's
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

-- The overlay width that shows `timers` without wrapping, for the plugin window's
-- "Auto-fit width": cards, every card on one line; a list, its columns as wide as
-- the longest name in full beside its countdown and the buttons (if any) need, and
-- no narrower than a column gets. Too wide for the game window (`screenWidth`): the
-- fewest lines that fit, split as evenly as possible. Frame included, and the
-- scrollbar if the lines and `extra` (what scrolls with them) are taller than
-- `room`, the height the overlay gives them.
---@param settings Settings
local function fitWidth(settings, timers, screenWidth, room, extra)
	local name = layoutOf(settings)
	local spec = LAYOUTS[name]
	local count = #timers
	local columns = columnsOf(settings)
	local frame = 2 * PANEL_BORDER + 2 * PAD
	if spec.fitsNames then
		measureCards(spec, timers)
	end
	local cellW, per = nil, count
	if spec.columns then
		-- Each timer's name in full and the widest countdown it shows.
		-- Centred, the countdown leaves each half the name (or the buttons) and
		-- half of it; at the right (compact), the name, a gap, and the countdown.
		local buttonsW = spec.buttons and 2 * BTN + BTN_GAP + 4 + 6 or 0
		local half, row = buttonsW, 0
		for _, t in ipairs(timers) do
			local display = Timers.displayName(t)
			local nameW = textfit.width(display) or #display * 8
			local timeW = math.max(timeWidth("PAUSED"), timeWidth("DONE"), timeWidth("ALARM"),
				timeWidth(Timers.countdownLabel(t.length or 0)), timeWidth(Timers.countdownLabel(t.remaining or 0)))
			half = math.max(half, math.max(nameW + 10, buttonsW) + timeW / 2)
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
				lo = math.max(lo, measuredWidth(i))
				hi = hi + measuredWidth(i) + (i > 1 and CELL_GAP or 0)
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
	local function fittedWidth(lines)
		local width = widthFor(lines)
		local _, _, allLines = fit(name, width, count, nil, nil, columns)
		if extra + linesHeight(name, allLines) > room then
			width = width + SCROLLBAR
		end
		return width
	end
	-- The fewest lines that fit the screen, scrollbar included.
	local most = spec.columns and 1 or math.max(1, count) -- a list's lines follow its columns
	local lines, width = 1, fittedWidth(1)
	while lines < most and width > screenWidth do
		lines = lines + 1
		width = fittedWidth(lines)
	end
	return clampWidth(width, screenWidth)
end

-- Sizes.
M.DEFAULT_WIDTH = DEFAULT_WIDTH
M.MIN_WIDTH = MIN_WIDTH
M.PAD = PAD
M.HEADER_TOP = HEADER_TOP
M.HEADER_H = HEADER_H
M.ROW_H = ROW_H
M.ROW_GAP = ROW_GAP
M.BTN = BTN
M.BTN_GAP = BTN_GAP
M.CELL_GAP = CELL_GAP
M.PILL_PAD = PILL_PAD
M.SPEAKER = SPEAKER
M.SPEAKER_GAP = SPEAKER_GAP
M.LIST_WIDE_W = LIST_WIDE_W
M.TIME_RIGHT_PAD = TIME_RIGHT_PAD
M.TIME_W_FALLBACK = TIME_W_FALLBACK
M.SCROLLBAR = SCROLLBAR
M.PANEL_BORDER = PANEL_BORDER
-- The layouts, and their arithmetic.
M.LAYOUTS = LAYOUTS
M.layoutOf = layoutOf
M.columnsOf = columnsOf
M.clampWidth = clampWidth
M.timeWidth = timeWidth
M.measureCards = measureCards
M.cardWidth = cardWidth
M.packCards = packCards
M.perLineFor = perLineFor
M.cellWidth = cellWidth
M.linesHeight = linesHeight
M.fit = fit
M.fitWidth = fitWidth

return M
