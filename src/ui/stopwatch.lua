-- src/ui/stopwatch.lua — Stopwatches, each in its own small window.
--
-- The plugin window opens one; any number can be open at once. Each shows its
-- time to the tenth of a second in seven-segment digits (src/ui/common/
-- seven_segment.lua: the game's fonts would shift as the digits change), with
-- two buttons: Start / Stop, and Lap while running or Reset while stopped. Laps
-- list under them in a small table, newest first, and the window grows to fit
-- the last few.
--
-- The open ones are saved (src/store.lua): their times, laps, and windows'
-- positions, at every button press, move, open, and close, and at shutdown. The
-- next load opens them again, stopped: they don't count while the plugin isn't
-- running, so logging out pauses them. Closing one discards it.
--
-- They count on the logic tick (main.lua passes each tick's length), which keeps
-- real time (AGENTS.md, Client API), so they don't need the clock. Should the
-- plugin layer's interface unload, their windows go with it: they're left
-- untouched, but kept (and saved), to open again at the next load.

local textfit = require("src/ui/common/textfit")
local Interface = require("src/ui/common/interface")
local SevenSegment = require("src/ui/common/seven_segment")
local store = require("src/store")

local M = {}

local MAX_LAPS = 5 -- laps listed; older ones drop off the bottom
-- Laps kept: those listed, and the one before them, for the oldest one's time.
-- Older ones are only counted, for the laps' numbers.
local KEPT_LAPS = MAX_LAPS + 1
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
	-- The saved ones, until there's a plugin layer to open them on (onTick).
	local pending = store.loadStopwatches() ---@type StoredStopwatch[]?
	if #pending == 0 then
		pending = nil
	end

	-- Save the open ones (and any saved ones not yet opened again). Not from
	-- PrettyUI's callbacks, where PersistentDB writes fail: defer it there.
	local function save()
		local list = {}
		for _, s in ipairs(pending or {}) do
			list[#list + 1] = s
		end
		for _, sw in ipairs(open) do
			list[#list + 1] = { cs = sw.cs, laps = sw.laps, dropped = sw.dropped, x = sw.x, y = sw.y }
		end
		store.saveStopwatches(list)
	end

	local function forget(sw)
		for i, other in ipairs(open) do
			if other == sw then
				table.remove(open, i)
				return
			end
		end
	end

	-- A stopwatch, stopped: a new one, or a saved one (`saved`: its time, laps,
	-- and position; any left out start at zero, with none, cascaded).
	---@param saved { cs: integer?, laps: integer[]?, dropped: integer?, x: integer?, y: integer? }
	local function new(saved)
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
		if saved.x and saved.y then -- where it was, but kept on screen
			x = math.max(0, math.min(saved.x, (layer.width or saved.x + width) - width))
			y = math.max(0, math.min(saved.y, (layer.height or saved.y + TITLE_BAR) - TITLE_BAR))
		end

		local laps, dropped = {}, saved.dropped or 0
		for _, at in ipairs(saved.laps or {}) do
			laps[#laps + 1] = at
			if #laps > KEPT_LAPS then
				table.remove(laps, 1)
				dropped = dropped + 1
			end
		end
		local sw = {
			cs = saved.cs or 0, -- the time, in centiseconds
			running = false,
			laps = laps, -- the time at each lap kept (centiseconds), oldest first
			dropped = dropped, -- laps before those, no longer kept
			shown = nil, -- the time text as last set
			x = x, -- its window's position, as last moved
			y = y,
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
			-- Its X destroys it: forget it, and save the rest (direct: this touches
			-- only locals; the save is deferred).
			onClose = function()
				sw.window = nil
				forget(sw)
				app.defer(save)()
			end,
			onPositionChange = function(_, movedX, movedY)
				sw.x, sw.y = movedX, movedY
				app.defer(save)()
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
					texts = { tostring(sw.dropped + n), M.format(at - (sw.laps[n - 1] or 0)), M.format(at) }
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
			save()
		end), { variant = "positive", width = buttonW, marginTop = 4 })
		lapBtn = w:AddFancyButton("Reset", app.defer(function()
			if gone() then
				return
			end
			if sw.running then
				sw.laps[#sw.laps + 1] = sw.cs
				if #sw.laps > KEPT_LAPS then
					table.remove(sw.laps, 1)
					sw.dropped = sw.dropped + 1
				end
			else
				sw.cs, sw.laps, sw.dropped = 0, {}, 0
				sw.shown = nil -- shows 0 at the next tick
			end
			showLaps()
			showButtons()
			save()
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

	-- Close every stopwatch, and save them (PluginShutdown). Each is saved from its
	-- own fields, not its window, so either can go first: closing does, so a save
	-- that fails can't leave windows behind for a reload to stack on, and a window
	-- that won't close can't stop the save. A window whose interface has unloaded
	-- (logging out unloads it before PluginShutdown) went with it: left untouched.
	local function destroy()
		local ok, err = pcall(function()
			for _, sw in ipairs(open) do
				local w = sw.window
				sw.window = nil
				if w and Interface.loaded(sw.interfaceID) then
					w:Destroy()
				end
			end
		end)
		save()
		open, pending = {}, nil
		if not ok then
			error(err, 0)
		end
	end

	return {
		-- A new one, at `startCs` (centiseconds; 0 if nil; dev plugins start one
		-- later).
		open = function(startCs)
			new({ cs = startCs })
			save()
		end,
		destroy = destroy,
		-- Per logic tick (`dt` seconds): open the saved ones once there's a plugin
		-- layer, count the running ones, and show each one's time when its tenth
		-- changes. One whose interface (the plugin layer's) has unloaded lost its
		-- window with it: it's left untouched from then on, but still counts and is
		-- saved (src/ui/common/interface.lua).
		onTick = function(dt)
			-- One at a time, each taken off `pending` first: should one fail to open,
			-- the error is logged, and the rest open on the next ticks, rather than
			-- being lost from the next save.
			while pending and app.layer() do
				local saved = table.remove(pending, 1)
				if #pending == 0 then
					pending = nil
				end
				if saved then
					new(saved)
				end
			end
			local step = math.floor(dt * 100 + 0.5)
			for _, sw in ipairs(open) do
				if sw.window and not Interface.loaded(sw.interfaceID) then
					sw.window = nil
				end
				if sw.running then
					sw.cs = sw.cs + step
				end
				local text = M.format(sw.cs)
				-- (no show: its build failed)
				if sw.window and sw.show and text ~= sw.shown then
					sw.shown = text
					sw.show(text)
				end
			end
		end,
	}
end

return M
