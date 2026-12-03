-- src/ui/overlay/cells.lua — One timer's cell on the overlay: built, placed, and kept
-- up to date.
--
-- Cells are hand-built from native components (like Chore Tracker's rows), because
-- PrettyUI has no progress bar and its flow rows can't layer a fill behind text: a
-- track, the progress fill over it, an outline, the name, and (in most layouts) the
-- countdown. In layouts with buttons, those are PrettyUI SpriteButtons with
-- tooltips, made by the overlay on the panel's content (`host.button`); a compact
-- cell has none, takes the click itself (it opens the action menu), and has a
-- tooltip with the details. src/ui/overlay/overlay.lua builds one per timer
-- (build), places them for the panel's width (place: at build and after a resize),
-- and updates them in place (refresh, every 500 ms; bar, a running timer's fill, and
-- pulse, a finished one's, every couple of ticks).

local Timers = require("src/timers")
local Layout = require("src/ui/overlay/layout")
local Colour = require("src/ui/colour") -- bar colours and the finished-timer pulse
local textfit = require("src/ui/common/textfit")
local Components = require("src/ui/overlay/components")

local M = {}

local native, rect, text = Components.native, Components.rect, Components.text
local TEXT, TEXT_PAUSED, TEXT_DONE = Components.TEXT, Components.TEXT_PAUSED, Components.TEXT_DONE

local BTN = Layout.BTN
local BTN_GAP = Layout.BTN_GAP
local ROW_H = Layout.ROW_H
local PILL_PAD = Layout.PILL_PAD
local SPEAKER = Layout.SPEAKER
local SPEAKER_GAP = Layout.SPEAKER_GAP
local LIST_WIDE_W = Layout.LIST_WIDE_W
local TIME_RIGHT_PAD = Layout.TIME_RIGHT_PAD
local TIME_W_FALLBACK = Layout.TIME_W_FALLBACK
local timeWidth = Layout.timeWidth

local TRACK = 0x00000080
-- Bar colours ("RRGGBB": a timer's own, else the plugin window's defaults, else
-- DEFAULT_FILL / DEFAULT_DONE: src/ui/colour.lua) at FILL_ALPHA;
-- paused stays grey. The built-in finished amber pulses to FILL_DONE_BRIGHT.
local FILL_ALPHA = 0xCC
local FILL_PAUSED = 0x4A4A4ACC
local FILL_DONE_BRIGHT = 0xD9A030CC -- the built-in amber's pulse: from it to this
local BORDER = 0x8A7650C0 -- thin outline around each cell

local function runningFill(t, settings)
	return Colour.rgba(Colour.fillOf(t, settings), FILL_ALPHA)
end

-- A finished timer's colour, and its pulse's dim and bright ends.
local function doneColours(t, settings)
	local hex = Colour.doneOf(t, settings)
	local c = Colour.rgba(hex, FILL_ALPHA)
	if hex == Colour.DEFAULT_DONE then
		return c, c, FILL_DONE_BRIGHT
	end
	return c, Colour.ends(c)
end

-- The fill colour of a finished cell: steady, or pulsing if the timer asks to.
local function doneFill(t, app)
	local steady, dim, bright = doneColours(t, app.settings)
	if not t.pulse then
		return steady
	end
	return Colour.mix(dim, bright, Colour.amount(app.ticks()))
end

-- A cell's countdown text, as Alt1 showed it: PAUSED / DONE / the time left; or
-- WAITING for a timer that waits for the time to be known, and ALARM for a
-- repeating one (or an alarm) that went off, until dismissed.
local function statusOf(t)
	return Timers.isWaiting(t) and "WAITING" or Timers.isPaused(t) and "PAUSED" or t.remaining <= 0 and "DONE"
		or t.wentOff and "ALARM" or Timers.countdownLabel(t.remaining)
end

-- List cells: place the countdown at its text's width, centred or (compact) at the
-- right, and return the name's width, the room left of it.
local function placeTime(cell, status)
	local tw = timeWidth(status)
	local x = cell.timeRight and cell.w - TIME_RIGHT_PAD - tw or cell.w // 2 - tw // 2
	cell.time:SetPos(x, cell.textY)
	cell.time:SetSize(tw, 20)
	cell.timeW = tw
	cell.placedSound = cell.soundShown
	-- A full row's buttons: with a third (wide) or the speaker button showing, the
	-- centred countdown moves left only as far as it must to clear them.
	if cell.stopBtn and not cell.timeRight and (cell.soundShown or cell.wide) then
		local n = cell.wide and 3 or 2
		local left = cell.w - n * BTN - (n - 1) * BTN_GAP - 4
		if cell.soundShown then
			left = left - BTN_GAP - BTN
		end
		x = math.min(x, left - 6 - tw)
		cell.time:SetPos(x, cell.textY)
	end
	-- A compact row's speaker, while shown, between the name and the countdown.
	if cell.speaker and cell.soundShown then
		x = x - SPEAKER - SPEAKER_GAP
		cell.speaker:SetPos(x, ((cell.h or SPEAKER) - SPEAKER) // 2)
	end
	-- Centred, its text is in the middle of the box; at the right, its end, so
	-- the box's spare width is the gap to the name.
	return math.max(20, x - (cell.timeRight and 6 or 10))
end

-- Timer `t`'s cell on the panel's `content`, for `spec` (a Layout.LAYOUTS entry);
-- place() positions it. `host` lends the overlay's own parts:
--   app: settings (the default colours), defer(fn), ticks() (the pulse), now() and
--     endsAt(t) (a compact cell's end time), isSoundRepeating(t), needsDismiss(t), and
--     actions: restart(t), togglePause(t), stopSound(t)
--   button(parent, sprite, tip, action, keepMenu) -> a SpriteButton the overlay keeps
--   delayedTip(target, parent, text) -> a tooltip that shows after a short
--                         delay, destroyed with the panel
--   forwardsWheel(component)  wheel turns over it scroll the cells
--   toggleMenu(t)         open (or close) the timer's action menu under its cell
--   menuOpenFor(t)        whether that menu is open
function M.build(host, content, t, spec)
	local app = host.app
	local actions = app.actions
	local root = native(ui.Layer, content)
	root.clickthrough = true

	local track = rect(root, TRACK)
	local fill = rect(root, runningFill(t, app.settings))
	local border = rect(root, BORDER)
	border.fill = false -- outline, drawn inward
	border.outlineThickness = 1

	local cell = { root = root, spec = spec, track = track, fill = fill, border = border, textY = spec.textY }
	if spec.time == "centre" or spec.time == "right" then
		cell.timeRight = spec.time == "right"
		cell.timeW = TIME_W_FALLBACK -- placed and sized by place()
		cell.name = text(root, 6, spec.textY, 20, 20, TEXT)
		cell.time = text(root, 0, spec.textY, TIME_W_FALLBACK, 20, TEXT,
			cell.timeRight and ui.AlignMode.BOTTOMRIGHT or ui.AlignMode.CENTRE)
	elseif spec.time == "below" then -- the name over the countdown
		cell.name = text(root, 6, 2, 20, 20, TEXT)
		cell.time = text(root, 6, 22, 20, 20, TEXT)
	else -- a pill: just the name
		cell.name = text(root, PILL_PAD, 1, 20, 20, TEXT)
	end
	-- Let clicks on the labels through to the cell or the catcher behind.
	cell.name.clickthrough = true
	if cell.time then
		cell.time.clickthrough = true
	end
	if not spec.buttons then
		-- No buttons: the cell takes the click (opens the menu) and shows the
		-- details in a tooltip, which refresh() keeps up to date. While its alarm
		-- keeps playing, the click also stops it (Restart is then one more click,
		-- as without the alarm).
		root.clickthrough = false
		local openMenu = app.defer(function()
			if app.needsDismiss(t) then
				actions.stopSound(t)
				if host.menuOpenFor(t) then
					return -- already open: stopping it doesn't close it
				end
			end
			host.toggleMenu(t)
		end)
		root:Subscribe(ui.Hook.ONCLICK, Components.HOOK_ID, function()
			openMenu()
			return true
		end)
		host.forwardsWheel(root)
		cell.speaker = native(ui.Sprite, root) -- shown by refresh() while the alarm repeats
		cell.speaker.spriteID = id.Sprite.RS3_AUDIO_OPTION_ICONS_5
		cell.speaker:SetSize(SPEAKER, SPEAKER)
		cell.speaker.clickthrough = true
		cell.speaker.hidden = true
		cell.tip = host.delayedTip(root, content, Timers.displayName(t))
	else
		-- Buttons go on the panel content, not the cell (the overlay's button()).
		-- Pause / resume, or restart once done (refresh() keeps the icon in step).
		cell.mainBtn = host.button(content, "PAUSE", "Pause", function()
			if t.remaining <= 0 then
				if not cell.wide then -- wide, it's greyed out: Restart is its own button
					actions.restart(t)
				end
			else
				actions.togglePause(t)
			end
		end)
		cell.menuBtn = host.button(content, "MENU", "More actions", function()
			host.toggleMenu(t)
		end, true)
		-- While its alarm keeps playing ("Repeat sound until dismissed"), or a
		-- repeating timer shows ALARM: the game's speaker, left of the main button (a
		-- card's: of the menu button, by the countdown). Dismisses it without
		-- restarting, or pausing a repeating timer.
		cell.stopBtn = host.button(content, "AUDIO", "Stop sound", function()
			actions.stopSound(t)
		end)
		cell.stopBtn.root.hidden = true -- refresh() shows it
		-- A wide list row's own Restart (place() shows it), so the main button
		-- can stay Pause / Resume. Not for an alarm (it follows the clock): its
		-- place is left empty, so the buttons line up with the other rows'.
		if spec.time == "centre" and not Timers.isAlarm(t) then
			cell.restartBtn = host.button(content, "REFRESH", "Restart", function()
				actions.restart(t)
			end)
			cell.restartBtn.root.hidden = true
			host.forwardsWheel(cell.restartBtn.root)
		end
		host.forwardsWheel(cell.mainBtn.root)
		host.forwardsWheel(cell.menuBtn.root)
		host.forwardsWheel(cell.stopBtn.root)
	end
	return cell
end

-- Put timer `t`'s cell at x, y in the panel's content, `w` by `h`, and its parts in
-- it: the countdown, the name's width, and the buttons. Sets where its action menu
-- drops from (anchorX, anchorY: the bottom-right of the buttons, else of the cell).
function M.place(cell, t, x, y, w, h)
	local spec = cell.spec
	cell.w, cell.h = w, h
	cell.wide = spec.time == "centre" and w >= LIST_WIDE_W -- refresh() follows it
	cell.root:SetPos(x, y)
	cell.root:SetSize(w, h)
	cell.track:SetSize(w, h)
	cell.border:SetSize(w, h)
	local nameW
	if cell.timeW then
		nameW = placeTime(cell, statusOf(t))
	elseif spec.time == "below" then
		-- Two lines, each with one button on the right: the name beside the
		-- pause / restart button, the countdown beside the menu button.
		nameW = w - 12 - BTN - 4
		-- The countdown line, less the speaker button while it shows (refresh()).
		cell.timeLineW = w - 12 - BTN - 4
		cell.time:SetSize(cell.timeLineW - (cell.soundShown and BTN + BTN_GAP or 0), 20)
	else
		nameW = w - 2 * PILL_PAD
		if cell.speaker then
			cell.speaker:SetPos((w - SPEAKER) // 2, (h - SPEAKER) // 2) -- the pill's middle
		end
	end
	cell.name:SetSize(nameW, 20)
	if cell.mainBtn and spec.time == "below" then
		-- Stacked on the right: pause / restart by the name, the menu below.
		local btnX = x + w - BTN - 4
		cell.mainBtn.root:SetPos(btnX, y + 2)
		cell.menuBtn.root:SetPos(btnX, y + 22)
		cell.stopBtn.root:SetPos(btnX - BTN - BTN_GAP, y + 22) -- by the menu, under the name
		cell.anchorX, cell.anchorY = btnX + BTN, y + 22 + BTN
	elseif cell.mainBtn then
		-- Pause (or the shared Pause / Restart), Restart when wide, the menu.
		local n = cell.wide and 3 or 2
		local btnX = x + w - n * BTN - (n - 1) * BTN_GAP - 4
		local btnY = y + (h - BTN) // 2
		cell.mainBtn.root:SetPos(btnX, btnY)
		if cell.restartBtn then
			cell.restartBtn.root.hidden = not cell.wide
			cell.restartBtn.root:SetPos(btnX + BTN + BTN_GAP, btnY)
		end
		cell.menuBtn.root:SetPos(btnX + (n - 1) * (BTN + BTN_GAP), btnY)
		cell.stopBtn.root:SetPos(btnX - BTN - BTN_GAP, btnY)
		cell.anchorX, cell.anchorY = btnX + n * BTN + (n - 1) * BTN_GAP, btnY + BTN
	else
		cell.anchorX, cell.anchorY = x + w, y + h
	end
	if cell.nameW ~= nameW then
		cell.nameW = nameW
		cell.shownName = nil -- re-fit the name to the new width
	end
end

-- Size the fill to `progress` (0 to 1) of the cell, writing it only when it changed
-- by a whole pixel (bar() asks often).
local function setFill(cell, progress)
	local w, h = math.floor((cell.w or 0) * progress + 0.5), cell.h or ROW_H
	if cell.fillW ~= w or cell.fillH ~= h then
		cell.fill:SetSize(w, h)
		cell.fillW, cell.fillH = w, h
	end
end

-- Update timer `t`'s cell in place: name, countdown, progress fill, colours, the
-- pause/play button, the speaker, and a compact cell's tooltip; with `keepTime`,
-- all but the countdown and the tooltip.
function M.refresh(cell, t, app, keepTime)
	local paused = Timers.isPaused(t)
	local done = t.remaining <= 0
	local alerting = Timers.isAlerting(t) -- DONE or ALARM: its finished colours
	-- With `keepTime`, the countdown stays as last shown, so every timer's seconds
	-- change on the same tick (src/ui/overlay/overlay.lua's TIME_EVERY).
	local status = keepTime and cell.statusShown or statusOf(t)
	cell.statusShown = status
	local soundRepeating = app.isSoundRepeating(t)
	-- Compact: the speaker while there's something to dismiss (its alarm keeps
	-- playing, or ALARM); a pill shows it instead of its name, a row beside the
	-- countdown (placed below). Full: the speaker button, the same way (a list
	-- row's countdown clears it).
	local dismissable = app.needsDismiss(t)
	if cell.stopBtn then
		-- (Dismissing an ALARM stops its sound too.)
		local tipText = alerting and t.wentOff and "Dismiss" or "Stop sound"
		if cell.stopTip ~= tipText then
			cell.stopBtn:SetTooltip(tipText)
			cell.stopTip = tipText
		end
	end
	if (cell.speaker or cell.stopBtn) and cell.soundShown ~= dismissable then
		cell.soundShown = dismissable
		if cell.speaker then
			cell.speaker.hidden = not dismissable
			if not cell.time then
				cell.name.hidden = dismissable
			end
		else
			cell.stopBtn.root.hidden = not dismissable
			-- A card's countdown line makes room for it (the card keeps its width;
			-- a long countdown is cut meanwhile, below).
			if cell.timeLineW then
				cell.time:SetSize(cell.timeLineW - (dismissable and BTN + BTN_GAP or 0), 20)
			end
			-- Hidden under the pointer (just clicked), it gets no mouse-leave, so
			-- its tooltip would stay up: take it down too.
			local tip = cell.stopBtn.tooltip
			if not dismissable and type(tip) == "table" and tip.Hide then
				tip:Hide()
			end
		end
	end
	-- Column rows: a countdown that changed width (format, or PAUSED / DONE)
	-- is re-centred, and the name gets the room it leaves.
	if cell.timeW and cell.w and (timeWidth(status) ~= cell.timeW or cell.placedSound ~= cell.soundShown) then
		local nameW = placeTime(cell, status)
		cell.name:SetSize(nameW, 20)
		if cell.nameW ~= nameW then
			cell.nameW = nameW
			cell.shownName = nil
		end
	end

	local display = Timers.displayName(t)
	if cell.shownName ~= display then -- measuring text isn't free
		cell.name.content = textfit.fit(display, cell.nameW)
		cell.shownName = display
	end

	local colour = alerting and TEXT_DONE or paused and TEXT_PAUSED or TEXT
	cell.name.rgba = colour
	cell.fill.rgba = alerting and doneFill(t, app) or paused and FILL_PAUSED or runningFill(t, app.settings)
	-- (Not placed yet: no fill. build() places every cell before its first refresh.)
	-- ALARM fills the bar, as DONE does, while its next round counts underneath.
	setFill(cell, alerting and 1 or Timers.progress(t))
	if cell.time then
		-- A card's countdown, while the speaker button shortens its line, cut
		-- to fit ("DONE" always does; a repeating timer's time may not).
		cell.time.content = cell.timeLineW and dismissable
			and textfit.fit(status, cell.timeLineW - BTN - BTN_GAP) or status
		cell.time.rgba = colour
	end

	-- Main button: restart once done (its alarm stops with it), else resume /
	-- pause; on a wide row, with its own Restart beside it, only resume / pause,
	-- greyed out once done. Greyed out too while the timer waits for the time
	-- (what's left isn't known, so it can't pause). An alarm never stays done, so
	-- it's always Pause / Resume.
	if cell.mainBtn then
		local restarts = done and not cell.wide
		local mode = restarts and "REFRESH" or paused and "PLAY" or "PAUSE"
		if cell.modeShown ~= mode then
			cell.mainBtn:SetSprite(mode)
			cell.mainBtn:SetTooltip(restarts and "Restart" or paused and "Resume" or "Pause")
			cell.modeShown = mode
		end
		local disabled = Timers.isWaiting(t) or (cell.wide and done) or false
		if cell.disabledShown ~= disabled then
			cell.mainBtn:SetDisabled(disabled)
			cell.disabledShown = disabled
		end
	end

	-- Compact: the full name and the countdown in its tooltip, and while it
	-- runs, when it ends (once the time is known).
	if cell.tip and not keepTime then
		local now = app.now()
		local tipText = app.isSoundRepeating(t) and display .. ": sound playing, click to stop it"
			or alerting and t.wentOff and display .. ": went off, click to dismiss"
			or display .. ": " .. (Timers.isWaiting(t) and "waiting for the time"
			or paused and "paused, " .. Timers.countdownLabel(t.remaining) .. " left"
			or done and "done" or Timers.countdownLabel(t.remaining) .. " left"
			.. (now and ", " .. Timers.endTimeLabel(app.endsAt(t), now) or ""))
		if cell.tipShown ~= tipText then
			cell.tip:SetText(tipText)
			cell.tipShown = tipText
		end
	end
end

-- A running timer's fill, as far as it has got: between refreshes, so a short
-- timer's bar moves a pixel at a time rather than in half-second jumps. A long
-- one's is written only when it moves a whole pixel.
function M.bar(cell, t)
	if not Timers.isAlerting(t) then
		setFill(cell, Timers.progress(t))
	end
end

-- A finished (or ALARM), pulsing timer's fill, a step further through its pulse.
function M.pulse(cell, t, app)
	if Timers.isAlerting(t) and t.pulse then
		cell.fill.rgba = doneFill(t, app)
	end
end

return M
