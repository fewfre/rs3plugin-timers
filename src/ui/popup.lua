-- src/ui/popup.lua — The "timer finished" popup.
--
-- A small PrettyUI Window on the plugin build layer: drag its title bar to move
-- it (no Alt needed; like the game's own windows, only while the interface is
-- unlocked) and the position is saved; its X closes it. (PrettyUI's
-- own AchievementPopup is fixed at the top centre and ignores the mouse.)
-- Names of timers that finish while it is up collect in the one popup. It
-- closes after overlaySettings.popupSeconds (0 = only when closed), counted only
-- while the pointer isn't over it, so it can't vanish mid-drag. The plugin
-- window sets that and can show a test popup to place it.

local textfit = require("src/ui/textfit")

local M = {}

local WIDTH = 300
local MAX_HOVER_SECONDS = 60 -- if a mouse-leave never arrives, close anyway
local MAX_LINES = 3
local DEFAULT_Y = 20 -- default spot: top centre of the game view
local HOOK_ID = "persistenttimers"
-- PrettyUI 1.3.0 Window and flow layout: title bar 32, bottom border 8, flow
-- start 12, body text rows 24 (text centred in each) with gap 2. The same 12 is
-- left below the last line, so the names sit in the middle.
local TITLE_BAR, BORDER, START_Y, LINE_H, LINE_GAP, PAD_BOTTOM = 32, 8, 12, 24, 2, 12
-- Text width inside the window: its borders (8 each side) and flow padding (14 each side).
local TEXT_W = WIDTH - 2 * 8 - 2 * 14

-- app fields used:
--   overlaySettings ({ popupX?, popupY?, popupSeconds }), layer() -> parent, defer(fn)
--   actions: saveOverlay(), dismissSounds(timers)
function M.create(app)
	local window ---@type PrettyUI.Window?
	local names = {} -- newest first
	local keys = {} -- what each name is for (its timer), by the same index; nil for none
	local remaining = 0 -- seconds until it closes
	local hovered = false
	local hoveredFor = 0

	local function reset()
		names, keys = {}, {}
		hovered, hoveredFor = false, 0
	end

	local function destroy()
		reset()
		if window then
			local w = window
			window = nil
			w:Destroy()
		end
	end

	-- Pause the countdown while the pointer is over `component`. Returns true so
	-- PrettyUI's own listeners (tooltips, dragging) still run.
	local function watchHover(component)
		-- `titleDrag` is a PrettyUI internal: skip it if it's gone or no longer a component.
		if not (component and component.Subscribe) then
			return
		end
		component:Subscribe(ui.Hook.ONMOUSEOVER, HOOK_ID, function()
			hovered = true
			return true
		end)
		component:Subscribe(ui.Hook.ONMOUSELEAVE, HOOK_ID, function()
			hovered, hoveredFor = false, 0
			return true
		end)
	end

	local function build()
		if window then
			local old = window
			window = nil
			old:Destroy()
			-- A destroyed window sends no mouse-leave: start unhovered, or the countdown
			-- would hold for MAX_HOVER_SECONDS. The new window's mouse-over sets it again.
			hovered, hoveredFor = false, 0
		end
		local layer = app.layer()
		if not layer then
			return
		end
		local settings = app.overlaySettings
		local lines = {}
		for i = 1, math.min(#names, MAX_LINES) do
			lines[#lines + 1] = names[i]
		end
		if #names > MAX_LINES then
			lines[#lines + 1] = string.format("and %d more", #names - MAX_LINES)
		end
		local height = TITLE_BAR + START_Y + #lines * LINE_H + (#lines - 1) * LINE_GAP + PAD_BOTTOM + BORDER

		-- On screen: a position saved in a larger game window could be off this one
		-- (PrettyUI doesn't keep a new window on screen). The saved one is kept.
		local layerW, layerH = layer.width or WIDTH, layer.height or height
		local x = math.max(0, math.min(settings.popupX or (layerW - WIDTH) // 2, layerW - WIDTH))
		local y = math.max(0, math.min(settings.popupY or DEFAULT_Y, layerH - height))
		local w = prettyui.Window.new(layer, {
			categoryID = "auto",
			title = #names > 1 and "TIMERS FINISHED" or "TIMER FINISHED",
			x = x,
			y = y,
			width = WIDTH,
			height = height,
			-- PrettyUI windows are at least 140 tall, which left a one-name popup with
			-- 50 px spare under the name; it's exactly as tall as its lines instead.
			minHeight = height,
			scrollable = false,
			destroyOnClose = true,
			respectInterfaceLock = true, -- PrettyUI's default: stays put while the interface is locked
			onClose = function()
				-- Its X (or Close()) destroys it; only clear our state. Closing it is
				-- dismissing it: its timers' alarms stop (deferred: this runs as PrettyUI).
				-- Not on our own Destroy (timing out), which doesn't call onClose.
				-- The X stopping a repeating sound is seen in the client (Nov 2026).
				local closed = keys
				window = nil
				reset()
				app.defer(app.actions.dismissSounds)(closed)
			end,
			onPositionChange = function(_, x, y)
				settings.popupX, settings.popupY = x, y
				app.defer(app.actions.saveOverlay)() -- PersistentDB fails in PrettyUI's context
			end,
		})
		window = w
		-- One line each, cut with "..." if too wide: the height above allows one line
		-- per name, and a wrapped line would be cut off.
		for _, line in ipairs(lines) do
			w:AddText({ text = textfit.fit(line, TEXT_W), height = LINE_H, maxLines = 1 })
		end
		watchHover(w.root)
		watchHover(w.titleDrag) -- covers the whole screen while dragging
		w:Show()
	end

	local function showSeconds()
		return app.overlaySettings.popupSeconds or 5
	end

	-- Show (or add to) the popup: one name, or a list of names that finished together.
	-- `newKeys` (optional): what each name is for, by the same index, for `remove`.
	local function show(newNames, newKeys)
		if type(newNames) ~= "table" then
			newNames = { newNames }
		end
		newKeys = newKeys or {}
		-- One line per timer: a repeating timer's next round doesn't add another,
		-- nor keep the popup up by restarting its countdown.
		local shown = {}
		for _, key in ipairs(keys) do
			if key then
				shown[key] = true
			end
		end
		local added = false
		for i, name in ipairs(newNames) do
			local key = newKeys[i] or false
			if not (key and shown[key]) then
				table.insert(names, 1, name)
				table.insert(keys, 1, key)
				added = true
			end
		end
		if not added then
			return
		end
		remaining = showSeconds()
		build()
		if not window then
			-- Nothing to draw on (no plugin layer, e.g. a loading screen): drop the
			-- name rather than keep it for some later, unrelated popup.
			reset()
		end
	end

	-- Take lines off the popup by their keys (as given to `show`), for timers that
	-- are no longer finished; it closes once none are left. Others keep its
	-- countdown as it is.
	local function remove(goneKeys)
		if not window then
			return
		end
		local changed = false
		for _, key in ipairs(goneKeys) do
			for i = #keys, 1, -1 do
				if keys[i] == key then
					table.remove(names, i)
					table.remove(keys, i)
					changed = true
				end
			end
		end
		if not changed then
			return
		end
		if #names == 0 then
			destroy()
		else
			build()
			if not window then
				reset() -- nothing to draw on: don't keep the names for a later popup
			end
		end
	end

	return {
		show = show,
		remove = remove,
		destroy = destroy,
		-- Per logic tick: count down while up, except while the pointer is over it.
		-- A duration of 0 keeps it up until it is closed.
		onTick = function(dt)
			if not window or showSeconds() == 0 then
				return
			end
			if hovered and hoveredFor < MAX_HOVER_SECONDS then
				hoveredFor = hoveredFor + dt
				remaining = showSeconds()
				return
			end
			remaining = remaining - dt
			if remaining <= 0 then
				destroy()
			end
		end,
		isShown = function()
			return window ~= nil
		end,
		-- Build the shown popup again, with the same names, where the settings now
		-- put it (after its position is reset).
		rebuild = function()
			if window then
				build()
				if not window then
					reset() -- nothing to draw on: don't keep the names for a later popup
				end
			end
		end,
	}
end

return M
