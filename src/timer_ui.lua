-- src/timer_ui.lua — The always-visible overlay for active timers.
--
-- Extracted from main.lua so the entry point stays on wiring + the tick loop.
-- Owns the per-timer row registry and the overlay behaviours: building a row
-- (name + countdown text, pause/restart/edit/delete buttons), laying the rows
-- out and refreshing their text, the persistent "done" style, and the
-- finish-flash (notify) decay.
--
-- Mirrors the create(ctx) factory of management_panel.lua / sound.lua. The
-- overlay UI is RS3-API-only and deliberately kept out of timers.lua, whose
-- purity is what lets spec/timers_spec.lua run the model on plain Lua 5.4.
--
-- ctx fields:
--   state       – shared ManageState: { overlay, manage, manageOpen, form, editing }
--   timers      – table of active timer objects
--   persist     – function() to save state
--   Timers      – the Timers module (from require "src/timers")
--   FLASH_TICKS – number, finish-flash duration in logic ticks (50 == 1 s)
--   callbacks   – late-bound cross-module table; { openEditForm } wired by main
--                 after the management panel exists (breaks the mutual dep)

local M = {}

-- Row layout (px). Name and countdown are separate Texts because ui.Text can't
-- clip: the name is measured and truncated so it never runs into the buttons.
local ROW_W, ROW_H, ROW_GAP = 306, 34, 4
local NAME_X, NAME_W = 4, 90
local TIME_X, TIME_W = 98, 66
local BTN_X, BTN_W, BTN_STEP = 168, 32, 34
local FONT = "MUSEO_SANS_13PT_BOLD"

-- 0xRRGGBBAA
local COLOUR_NORMAL = 0xFFFFFFFF
local COLOUR_DONE   = 0xFFC04DFF -- amber: finished, stays until restart/delete
local COLOUR_FLASH  = 0xFF5555FF -- red: notify flash right after finishing

-- Truncate `text` with ASCII "..." so it fits `maxWidth` px in FONT. Uses the
-- client's font metrics (config.Font.<name>:GetStringWidth, as PrettyUI does);
-- falls back to a character cap if that lookup fails.
-- ponytail: GetStringWidth on config.Font.MUSEO_SANS_13PT_BOLD is unverified in client.
local function fitText(text, maxWidth)
	local ok, font = pcall(function() return config.Font[FONT] end)
	local function width(s)
		local okW, w = pcall(font.GetStringWidth, font, s, false)
		return okW and w or nil
	end
	if not ok or not font or not width(text) then
		return #text > 11 and text:sub(1, 9) .. "..." or text
	end
	if width(text) <= maxWidth then
		return text
	end
	for n = #text - 1, 1, -1 do
		local cut = text:sub(1, n) .. "..."
		if width(cut) <= maxWidth then
			return cut
		end
	end
	return "..."
end

local function newButton(panel, x, label)
	local btn = ui.Button.new(panel)
	btn.clickthrough = false
	btn.stylesheetID = id.StyleSheet.BUTTON_DEFAULT
	btn:SetPos(x, 4)
	btn:SetSize(BTN_W, 26)
	btn.label = label
	return btn
end

local function newText(panel, x, w)
	local text = ui.Text.new(panel)
	text.clickthrough = true
	text.font = id.Font[FONT]
	text:SetPos(x, 4)
	text:SetSize(w, 26)
	return text
end

function M.create(ctx)
	local state = ctx.state
	local timers = ctx.timers
	local persist = ctx.persist
	local Timers = ctx.Timers
	local FLASH_TICKS = ctx.FLASH_TICKS
	-- Late binding: ensureRow's edit button calls the management panel's
	-- openEditForm, but that panel needs this module's refreshUI, so the two
	-- factories can't be built in a single order. main populates
	-- callbacks.openEditForm after both exist; the click reads it at call time.
	local callbacks = ctx.callbacks

	---@class Row
	---@field panel ui.Panel
	---@field name ui.Text
	---@field time ui.Text
	---@field pauseBtn ui.Button
	---@field shownName string?
	---@field flash integer?
	local rows = {} -- per-timer UI row registry, built lazily by ensureRow

	-- Set when the overlay must be redrawn on the next logic tick rather than
	-- now (e.g. a delete must not destroy the row from inside its own button's
	-- click hook).
	local dirty = false

	-- Forward-declare refreshUI so ensureRow's button closures (defined first)
	-- resolve it to this local, not a nil global.
	local refreshUI

	-- Build (or return) the row for a timer.
	---@param timer Timer
	---@return Row?
	local function ensureRow(timer)
		local row = rows[timer]
		if row then
			return row
		end
		local overlay = state.overlay
		if not overlay then
			return
		end
		local panel = ui.Panel.new(overlay)
		panel.clickthrough = false
		panel:SetSize(ROW_W, ROW_H)

		local name = newText(panel, NAME_X, NAME_W)
		local time = newText(panel, TIME_X, TIME_W)

		local pauseBtn = newButton(panel, BTN_X, "||")
		pauseBtn:Subscribe(ui.Hook.ONCLICK, "persistenttimers_pause", function()
			if Timers.isPaused(timer) then
				Timers.resume(timer)
			else
				Timers.pause(timer)
			end
			persist()
			refreshUI()
		end)

		local restartBtn = newButton(panel, BTN_X + BTN_STEP, "R")
		restartBtn:Subscribe(ui.Hook.ONCLICK, "persistenttimers_restart", function()
			Timers.restart(timer)
			if rows[timer] then
				rows[timer].flash = nil
			end
			persist()
			refreshUI()
		end)

		local editBtn = newButton(panel, BTN_X + 2 * BTN_STEP, "E")
		editBtn:Subscribe(ui.Hook.ONCLICK, "persistenttimers_edit", function()
			-- late-bound: see the callbacks comment above
			callbacks.openEditForm(timer)
			refreshUI()
		end)

		local delBtn = newButton(panel, BTN_X + 3 * BTN_STEP, "X")
		delBtn:Subscribe(ui.Hook.ONCLICK, "persistenttimers_delete", function()
			for i, t in ipairs(timers) do
				if t == timer then
					table.remove(timers, i)
					break
				end
			end
			-- An open edit of this timer would otherwise save into a timer that
			-- no longer exists; close the form instead.
			if state.editing == timer then
				state.editing = nil
				state.manageOpen = false
			end
			persist()
			-- Hide now; refreshUI destroys the row on the next tick, outside this
			-- button's own click dispatch.
			panel.hidden = true
			dirty = true
		end)

		row = { panel = panel, name = name, time = time, pauseBtn = pauseBtn }
		rows[timer] = row
		return row
	end

	-- Position rows stacked below the header and update each timer's text.
	refreshUI = function()
		dirty = false
		if not state.overlay then
			return
		end

		-- drop rows whose timer was deleted
		local live = {}
		for _, t in ipairs(timers) do
			live[t] = true
		end
		for t, row in pairs(rows) do
			if not live[t] then
				row.panel:Destroy()
				rows[t] = nil
			end
		end

		local y = state.manageOpen and 162 or 30
		for _, t in ipairs(timers) do
			local row = ensureRow(t)
			if not row then
				break
			end
			row.panel:SetPos(0, y)
			y = y + ROW_H + ROW_GAP

			local name = t.name or "Timer"
			if row.shownName ~= name then -- measuring text is not free; only on change
				row.name.content = fitText(name, NAME_W)
				row.shownName = name
			end

			local done = t.remaining <= 0
			-- Same countdown cell text as Alt1: PAUSED / DONE / countdown.
			if Timers.isPaused(t) then
				row.time.content = "PAUSED"
			elseif done then
				row.time.content = "DONE"
			else
				row.time.content = Timers.countdownLabel(t.remaining)
			end
			row.pauseBtn.label = Timers.isPaused(t) and ">" or "||"

			local colour = COLOUR_NORMAL
			if row.flash and row.flash > 0 then
				colour = COLOUR_FLASH
			elseif done then
				colour = COLOUR_DONE
			end
			row.name.rgba = colour
			row.time.rgba = colour
		end

		if state.manage then
			state.manage.hidden = not state.manageOpen
		end
	end

	-- Start the finish flash on a timer's row (notify) and show it immediately.
	local function flashFinished(timer)
		local row = ensureRow(timer)
		if not row then
			return
		end
		row.flash = FLASH_TICKS
		refreshUI()
	end

	-- Per logic tick: decay flashes (redrawing when one ends), then redraw if
	-- something asked for it or the regular refresh is due.
	local function onTick(refreshDue)
		for _, row in pairs(rows) do
			if row.flash and row.flash > 0 then
				row.flash = row.flash - 1
				if row.flash == 0 then
					row.flash = nil
					dirty = true
				end
			end
		end
		if dirty or refreshDue then
			refreshUI()
		end
	end

	-- Destroy every row (PluginShutdown): the plugin build layer is shared, so
	-- anything left on it survives a reload and gets duplicated by the next build.
	local function destroyAll()
		for t, row in pairs(rows) do
			row.panel:Destroy()
			rows[t] = nil
		end
	end

	return {
		destroyAll    = destroyAll,
		refreshUI     = refreshUI,
		onTick        = onTick,
		flashFinished = flashFinished,
	}
end

return M
