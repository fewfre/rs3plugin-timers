-- src/ui/stopwatch.lua — Stopwatches, each in its own small window.
--
-- The plugin window opens one; any number can be open at once. Each shows its
-- time to the tenth of a second in seven-segment digits (src/ui/common/
-- seven_segment.lua: the game's fonts would shift as the digits change), with
-- two buttons: Start / Stop, and Lap while
-- running or Reset while stopped. Laps list under them in a small table,
-- newest first, and the window grows to fit the last few. Nothing is saved: closing a stopwatch
-- discards it, as does a reload or logging out.
--
-- They count on the logic tick (main.lua passes each tick's length), which keeps
-- real time (AGENTS.md, Client API), so they don't need the clock. Should the
-- plugin layer's interface unload, its windows go with it: the stopwatches are
-- forgotten then, untouched.

local textfit = require("src/ui/common/textfit")
local Interface = require("src/ui/common/interface")
local SevenSegment = require("src/ui/common/seven_segment")

local M = {}

local MAX_LAPS = 5 -- laps listed; older ones drop off the bottom
local CASCADE = 24 -- each new window this far right of and below the last
-- PrettyUI 1.3.0 Window: title bar 32, bottom border 8; window border 8 and flow
-- padding 14 on each side.
local TITLE_BAR, BOTTOM_BORDER, SIDES = 32, 8, 2 * 8 + 2 * 14
local BUTTON_GAP = 8
local BORDER = 8 -- the window's, each side of its content
local MIN_WIDTH = 220 -- PrettyUI 1.3.0 Window's narrowest
-- The time's digits: a whole one's size and bar thickness, a tenth's (smaller,
-- so the seconds stand out), the gap between characters, and the colours (lit:
-- PrettyUI's body text colour; unlit: the same, faint).
local DIGITS = {
	digit = { w = 26, h = 48, t = 5 },
	small = { w = 17, h = 31, t = 4 },
	gap = 6,
	lit = 0xE7D7B0FF,
	unlit = 0xE7D7B00D,
}
local TIME_PAD = 6 -- above and below the time
-- The lap table: a row's height, and PrettyUI's gap between body text rows
-- (src/text.lua); the lap number's column (the two times share the rest), and
-- the flow's gap between columns; the header's colour (PrettyUI's title colour);
-- and the stripe under every other lap, a little wider than the row, as
-- PrettyUI's own row backgrounds are.
local LAP_H, LAP_GAP = 20, 2
local LAP_NO_W, COL_GAP = 36, 8
local HEADER_COLOUR, HEADER_MARGIN = 0xF2C66DFF, 4 -- its colour, and the space above it
local STRIPE, STRIPE_PAD = 0xFFFFFF0A, 4
-- Where a stopwatch first goes: centred across, a third of the way down.
local TOP_SHARE = 3

-- A time in centiseconds as "MM:SS.t", or "H:MM:SS.t" from an hour.
function M.format(cs)
	local tenths = cs // 10
	local s = tenths // 10
	if s >= 3600 then
		return string.format("%d:%02d:%02d.%d", s // 3600, s // 60 % 60, s % 60, tenths % 10)
	end
	return string.format("%02d:%02d.%d", s // 60, s % 60, tenths % 10)
end

-- app fields used: layer() -> parent, defer(fn)
function M.create(app)
	local open = {} -- the open stopwatches, oldest first
	local opened = 0 -- stopwatches opened this load, for where the next one goes

	local function forget(sw)
		for i, other in ipairs(open) do
			if other == sw then
				table.remove(open, i)
				return
			end
		end
	end

	-- A new stopwatch, at `startCs` (centiseconds; 0 if nil), stopped.
	local function new(startCs)
		local layer = app.layer()
		if not layer then
			return
		end
		local buttonW = math.max(textfit.fancyButtonWidth("Start"), textfit.fancyButtonWidth("Stop"),
			textfit.fancyButtonWidth("Lap"), textfit.fancyButtonWidth("Reset"))
		-- Wide enough for the buttons, and for the time with ten hours or more, with
		-- the buttons' margins.
		local width = math.max(MIN_WIDTH, 2 * buttonW + BUTTON_GAP + SIDES,
			SevenSegment.measure("00:00:00.0", DIGITS) + SIDES)
		-- Placed by the top-left corner (no anchors), so growing for laps grows down.
		-- Each one opened steps on from the last, not from how many are open: after
		-- one is closed, the next would land right over another.
		local step = (opened % 8) * CASCADE
		opened = opened + 1
		local x = math.max(0, ((layer.width or width) - width) // 2 + step)
		local y = math.max(0, (layer.height or 0) // TOP_SHARE + step)

		local sw = {
			cs = startCs or 0, -- the time, in centiseconds
			running = false,
			laps = {}, -- the time at each lap (centiseconds), oldest first
			shown = nil, -- the time text as last set
		}
		local w = prettyui.Window.new(layer, {
			categoryID = "auto",
			title = "STOPWATCH",
			x = x,
			y = y,
			width = width,
			height = 200, -- fitted below, once its content is added
			minHeight = 1,
			scrollable = false,
			destroyOnClose = true,
			-- Its X destroys it: only forget it (direct: this touches only locals).
			onClose = function()
				sw.window = nil
				forget(sw)
			end,
		})
		sw.window = w
		sw.interfaceID = layer.interfaceID -- read while it's loaded
		-- Listed at once, so should the rest of its build fail (a PrettyUI internal
		-- that changed), shutdown still closes it, as its X does.
		open[#open + 1] = sw

		-- The time: an empty row holds its place in the window's flow, and the digits
		-- go over it, centred across the window (again when an hour widens them).
		local row = w:AddText({ text = "", height = DIGITS.digit.h + 2 * TIME_PAD })
		local display = SevenSegment.new(w.content, DIGITS)
		function sw.show(text)
			if display.set(text) then
				display.layer:SetPos((width - 2 * BORDER - display.width) // 2, (row.y or 0) + TIME_PAD)
			end
		end
		sw.shown = M.format(sw.cs)
		sw.show(sw.shown)

		local startBtn, lapBtn ---@type PrettyUI.FancyButton, PrettyUI.FancyButton
		local header ---@type ui.Text[] "Lap", "Time", "Total"
		local rows = {} ---@type { cells: ui.Text[], stripe: ui.Rectangle? }[]

		-- The window's height for the laps it lists: the content as added (the
		-- header and every row) less the rows not in use, the header too with no laps.
		local fullHeight
		local function fit()
			local unused = MAX_LAPS - math.min(#sw.laps, MAX_LAPS)
			local spare = unused * (LAP_H + LAP_GAP)
			if #sw.laps == 0 then
				spare = spare + LAP_H + LAP_GAP + HEADER_MARGIN
			end
			w:SetSize(width, fullHeight - spare)
		end

		local function showLaps()
			local any = #sw.laps > 0
			for k, label in ipairs({ "Lap", "Time", "Total" }) do
				header[k].content = any and label or ""
			end
			for i, row in ipairs(rows) do
				local n = #sw.laps - i + 1 -- newest first
				local at = sw.laps[n]
				local texts = { "", "", "" }
				if at then
					texts = { tostring(n), M.format(at - (sw.laps[n - 1] or 0)), M.format(at) }
				end
				for k, cell in ipairs(row.cells) do
					cell.content = texts[k]
				end
				if row.stripe then
					row.stripe.hidden = at == nil
				end
			end
			fit()
		end

		-- The buttons for running or stopped: Stop and Lap, or Start and Reset
		-- (greyed out at zero).
		local function showButtons()
			startBtn:SetText(sw.running and "Stop" or "Start")
			startBtn:SetVariant(sw.running and "negative" or "positive")
			lapBtn:SetText(sw.running and "Lap" or "Reset")
			lapBtn:SetDisabled(not sw.running and sw.cs == 0)
		end

		-- Callbacks run as PrettyUI, so they go through app.defer (main.lua). By then
		-- the window may be closed, or its interface unloaded: then they do nothing.
		local function gone()
			return not sw.window or not Interface.loaded(sw.interfaceID)
		end
		startBtn = w:AddFancyButton("Start", app.defer(function()
			if gone() then
				return
			end
			sw.running = not sw.running
			showButtons()
		end), { variant = "positive", width = buttonW, marginTop = 4 })
		lapBtn = w:AddFancyButton("Reset", app.defer(function()
			if gone() then
				return
			end
			if sw.running then
				sw.laps[#sw.laps + 1] = sw.cs
			else
				sw.cs, sw.laps = 0, {}
				sw.shown = nil -- shows 0 at the next tick
			end
			showLaps()
			showButtons()
		end), { inline = true, width = buttonW })

		-- The lap table. Its stripes are made first, so they're under the text (the
		-- client draws later siblings over earlier ones), and placed once the rows are.
		for i = 1, MAX_LAPS do
			local stripe
			if i % 2 == 0 then
				stripe = prettyui.NewComponent(ui.Rectangle, w.content)
				stripe.fill = true
				stripe.rgba = STRIPE
				stripe.clickthrough = true
				stripe.hidden = true
			end
			rows[i] = { stripe = stripe }
		end
		-- A row: the lap's number, then its time and the total, right-aligned.
		local timeW = (width - SIDES - LAP_NO_W - 2 * COL_GAP) // 2
		local function addRow(colour, marginTop)
			local cells = { w:AddText({ text = "", width = LAP_NO_W, height = LAP_H, maxLines = 1, colour = colour,
				marginTop = marginTop }) }
			for _ = 1, 2 do
				cells[#cells + 1] = w:AddText({ text = "", inline = true, width = timeW, height = LAP_H, maxLines = 1,
					colour = colour, alignHorizontal = ui.AlignMode.BOTTOMRIGHT })
			end
			return cells
		end
		header = addRow(HEADER_COLOUR, HEADER_MARGIN)
		for _, row in ipairs(rows) do
			row.cells = addRow()
			local first = row.cells[1]
			if row.stripe then
				row.stripe:SetPos((first.x or 0) - STRIPE_PAD, (first.y or 0) - LAP_GAP // 2)
				row.stripe:SetSize(width - SIDES + 2 * STRIPE_PAD, LAP_H + LAP_GAP)
			end
		end

		-- PrettyUI keeps contentHeight up to date as things are added.
		fullHeight = (w.contentHeight or 200) + TITLE_BAR + BOTTOM_BORDER
		showLaps()
		showButtons()
		w:Show()
	end

	-- Close every stopwatch (PluginShutdown).
	local function destroy()
		local all = open
		open = {}
		for _, sw in ipairs(all) do
			local w = sw.window
			sw.window = nil
			if w then
				w:Destroy()
			end
		end
	end

	return {
		open = new,
		destroy = destroy,
		-- Per logic tick (`dt` seconds): count the running ones, and show each one's
		-- time when its tenth changes. One whose interface (the plugin layer's) has
		-- unloaded went with it: it's forgotten, untouched, as it may never come back
		-- (src/ui/common/interface.lua).
		onTick = function(dt)
			local step = math.floor(dt * 100 + 0.5)
			for i = #open, 1, -1 do
				local sw = open[i]
				if not Interface.loaded(sw.interfaceID) then
					sw.window = nil
					table.remove(open, i)
				else
					if sw.running then
						sw.cs = sw.cs + step
					end
					local text = M.format(sw.cs)
					if text ~= sw.shown and sw.show then -- (no show: its build failed)
						sw.shown = text
						sw.show(text)
					end
				end
			end
		end,
	}
end

return M
