-- src/timer_actions.lua — The actions that change the timers: every change to a
-- timer goes through one (the settings' are in src/settings_actions.lua). The editor,
-- the overlay, the plugin window, and the finish popup call them (deferred: app.defer);
-- each saves the timers and brings the UI in line. A timer finishing is here too
-- (onFinished: its alarm and popup line), and dismissing one.
--
-- main.lua keeps what the timers do with the time (counting down, settling the timers
-- that waited for it, and the catch-up they may owe), and what restarts them.

local Timers = require("src/timers")
local sound = require("src/sound/controller") -- alarms, and their repeats
local activity = require("src/triggers/activity") -- the game's idle logout, for a logout timer
local guard = require("src/guard") -- the UI after a finish fails alone

local M = {}

-- A logout timer finishes this many seconds before the game's idle logout.
local LOGOUT_WARN = 60

-- Adds the timers' actions to app.actions. `ui`: { overlay, pluginWindow, popup,
-- editor }, what they bring in line. `host` lends main.lua's own:
--   persist(): save the timers
--   placeAlarm(t): place an alarm at its next time (Timers.align), from the clock
--   freshRound(t): `t` starts a round counted on real ticks: it owes no catch-up
--   restartedSinceLoad, finishedSinceLoad: sets of timers, for the time-away summary
--   listenLater(): listen for what the timers restart on, from the next tick
-- app fields used: timers, settings (repeatSoundSeconds), actions, layer(), defer(fn),
-- ticks()
-- Returns { onFinished(list), dismiss(timer), destroy() }: a tick's finishes, a
-- timer's dismissal (no save or redraw), and the confirm dialog's end at shutdown.
function M.create(app, ui, host)
	local timers = app.timers
	local actions = app.actions
	local overlay, pluginWindow, popup, editor = ui.overlay, ui.pluginWindow, ui.popup, ui.editor
	local persist, placeAlarm = host.persist, host.placeAlarm
	local confirmDialog ---@type PrettyUI.Dialog?
	local onFinished -- forward: saveTimer finishes a timer shortened below its time run

	-- `adding`: `timer` isn't in the list yet (a preset, such as a logout timer's):
	-- the window adds it on "Add timer", and Cancel leaves nothing behind.
	function actions.openEditor(timer, adding)
		editor.open(timer, adding)
	end

	-- Dismiss `timer` (no save or redraw: the caller's): its repeated sound stops, and
	-- a repeating one (or an alarm) that went off stops showing so (app.needsDismiss).
	local function dismiss(timer)
		sound.stopRepeating(timer)
		timer.wentOff = nil
	end

	function actions.saveTimer(timer, fields)
		local finished = false
		local saved = timer
		if timer and Timers.indexOf(timers, timer) then
			-- Editing it is seeing it: its sound stops and its popup line goes (the
			-- popup too, if that was its only line).
			dismiss(timer)
			popup.remove({ timer })
			local wasDone = timer.remaining <= 0
			-- Shortened below the time already run: it finishes now.
			finished = Timers.applyEdit(timer, fields)
			if wasDone then
				host.freshRound(timer) -- Repeat turned on for it: a fresh round
			end
		else
			local t = Timers.new(fields.name, fields.length)
			-- A preset (actions.openEditor's `adding`) keeps its kind (an alarm's time
			-- and day come with the fields).
			t.kind = timer and timer.kind or nil
			Timers.applyEdit(t, fields) -- the other fields, by the same rules as an edit
			timers[#timers + 1] = t
			saved = t
		end
		if saved and Timers.isAlarm(saved) then
			placeAlarm(saved) -- at its (maybe new) time
		end
		if finished then
			onFinished({ timer }) -- alarm and popup as at any finish; saves
		else
			persist()
		end
		host.listenLater() -- its trigger may have changed
		overlay.invalidate() -- a row may have been added; rebuild on the next tick
		pluginWindow.refresh()
	end

	-- Resume `timer` (no save or redraw: the caller's). An alarm counts down to its
	-- next time from now, not from where it was paused: it follows the clock.
	local function resumeOne(timer)
		Timers.resume(timer)
		if Timers.isAlarm(timer) then
			placeAlarm(timer)
		end
	end

	function actions.togglePause(timer)
		dismiss(timer)
		if Timers.isPaused(timer) then
			resumeOne(timer)
		else
			Timers.pause(timer)
		end
		persist()
		overlay.refresh()
		pluginWindow.refresh()
	end

	-- The plugin window's "Add logout timer": a timer that restarts on any activity
	-- and finishes LOGOUT_WARN seconds before the game's idle logout (its length from
	-- the game, else the shortest, 5 minutes: early rather than late). It opens in the
	-- add window, to pick how it tells you; added on "Add timer", not on Cancel.
	function actions.addLogoutTimer()
		local minutes = activity.logoutMinutes() or 5
		-- At least a minute, should the game ever give a 1-minute logout.
		local t = Timers.new("AFK logout", math.max(60, minutes * 60 - LOGOUT_WARN))
		t.kind = "logout" -- how it notifies (alarm, popup, ...) is the player's pick, in the window
		actions.openEditor(t, true)
	end

	-- The plugin window's "Add XP timer": a timer that restarts on every XP gain, so
	-- it finishes once you've gone its length without any (say, AFK skilling that
	-- stopped). 30 seconds to start with; the add window changes it.
	function actions.addXpTimer()
		local t = Timers.new("No XP", 30)
		t.kind = "xp"
		actions.openEditor(t, true)
	end

	-- The plugin window's "Add alarm:" Daily and Weekly (`kind`, a Timers.RESETS key):
	-- an alarm at the game's reset, opening in the add window, where its time and day
	-- can change (any time of day, daily or weekly). Its name starts blank, so it
	-- shows the reset's name, or its time once that's changed (Timers.alarmLabel).
	function actions.addResetAlarm(kind)
		local preset = Timers.RESETS[kind]
		actions.openEditor(Timers.newAlarm("", preset.atMinute, preset.atDay), true)
	end

	-- Start `timer` over (no save or redraw: the caller's). Nothing offers it for an
	-- alarm, which follows the clock and never stays finished; should something, it's
	-- placed at its next time, unpaused, as a restart unpauses any timer.
	local function restartOne(timer)
		dismiss(timer)
		if Timers.isAlarm(timer) then
			resumeOne(timer)
			return
		end
		host.freshRound(timer)
		host.restartedSinceLoad[timer] = true
		Timers.restart(timer)
	end

	function actions.restart(timer)
		restartOne(timer)
		popup.remove({ timer }) -- no longer finished
		persist()
		overlay.refresh()
		pluginWindow.refresh()
	end

	-- Take `timer` out of the list, if it's there (no save or redraw: the caller's).
	local function deleteOne(timer)
		local i = Timers.indexOf(timers, timer)
		if not i then
			return false
		end
		table.remove(timers, i)
		dismiss(timer)
		if editor.isEditing(timer) then
			editor.destroy() -- its Save would otherwise write into a deleted timer
		end
		return true
	end

	function actions.deleteTimer(timer)
		if not deleteOne(timer) then
			return
		end
		popup.remove({ timer })
		persist()
		overlay.invalidate()
		pluginWindow.refresh()
	end

	-- Ask before deleting: `onConfirm` runs (deferred) on the dialog's DELETE.
	local function confirm(title, body, onConfirm)
		local layer = app.layer()
		if not layer then
			return -- nothing to draw on (e.g. a loading screen); the user can retry
		end
		if confirmDialog then
			confirmDialog:Destroy()
		end
		confirmDialog = prettyui.Confirm.new(layer, {
			categoryID = "auto",
			title = title,
			body = body,
			confirmLabel = "DELETE",
			confirmVariant = "negative",
			-- Runs as PrettyUI (see app.defer); returning nil lets the dialog close itself.
			onConfirm = function()
				confirmDialog = nil
				app.defer(onConfirm)()
			end,
			onCancel = function()
				confirmDialog = nil
			end,
		})
	end

	function actions.confirmDelete(timer)
		confirm("DELETE TIMER", 'Delete "' .. Timers.displayName(timer) .. '"?', function()
			actions.deleteTimer(timer)
		end)
	end

	----------------------------------------------------------- bulk actions ----
	-- The plugin window's buttons for every timer at once.

	-- The timers that have run out and stay so (a repeating one never does; a waiting
	-- one isn't known to have yet).
	local function finishedTimers()
		local list = {}
		for _, t in ipairs(timers) do
			if Timers.isFinished(t) then
				list[#list + 1] = t
			end
		end
		return list
	end

	-- "Restart finished": each starts over from its full length.
	function actions.restartFinished()
		local list = finishedTimers()
		if #list == 0 then
			return
		end
		for _, t in ipairs(list) do
			restartOne(t)
		end
		popup.remove(list)
		persist()
		overlay.refresh()
		pluginWindow.refresh()
	end

	-- "Delete finished": asks first, then deletes those still finished then (one
	-- restarted meanwhile stays; one finishing meanwhile wasn't asked about).
	function actions.confirmDeleteFinished()
		local list = finishedTimers()
		if #list == 0 then
			return
		end
		local body = #list == 1 and ('Delete "' .. Timers.displayName(list[1]) .. '"?')
			or string.format("Delete the %d finished timers?", #list)
		confirm(#list == 1 and "DELETE TIMER" or "DELETE TIMERS", body, function()
			local gone = {}
			for _, t in ipairs(list) do
				if Timers.isFinished(t) and deleteOne(t) then
					gone[#gone + 1] = t
				end
			end
			if #gone == 0 then
				return
			end
			popup.remove(gone)
			persist()
			overlay.invalidate()
			pluginWindow.refresh()
		end)
	end

	-- "Pause all" (the running timers) and "Resume all" (the paused ones).
	function actions.pauseAll()
		local any = false
		for _, t in ipairs(timers) do
			if Timers.canPause(t) then
				dismiss(t) -- as a pause from its own button
				Timers.pause(t)
				any = true
			end
		end
		if any then
			persist()
			overlay.refresh()
			pluginWindow.refresh()
		end
	end

	function actions.resumeAll()
		local any = false
		for _, t in ipairs(timers) do
			if Timers.isPaused(t) then
				resumeOne(t)
				any = true
			end
		end
		if any then
			persist()
			overlay.refresh()
			pluginWindow.refresh()
		end
	end

	-- Move a timer one place up (-1) or down (+1) in the list. Returns true if it moved.
	function actions.moveTimer(timer, delta)
		if not Timers.move(timers, timer, delta) then
			return false
		end
		persist()
		overlay.invalidate()
		return true
	end

	---------------------------------------------------------------- finish ----

	-- Timers that finished in the same tick (several at once is likely in the login
	-- catch-up). Each distinct alarm plays once rather than stacking, and the popup is
	-- built once with all their names.
	onFinished = function(list)
		-- Each sound once a tick, so several missing alarms' fallback plays once.
		local names, shown = {}, {}
		for _, timer in ipairs(list) do
			host.finishedSinceLoad[timer] = true
			-- The fallback for a missing sound; with repeatSound, again every few seconds.
			sound.playFinished(timer, app.ticks(), app.settings.repeatSoundSeconds)
			if timer.notify then
				-- Alt1 showed an OS notification; our popup is the in-game equivalent.
				names[#names + 1] = Timers.displayName(timer)
				shown[#shown + 1] = timer -- so a restart can take its line off
			end
		end
		-- The popup itself is silent, on purpose: unlike Alt1's OS notification, it
		-- doesn't play a sound. A timer that should make one has its own alarm; don't
		-- add a popup sound back.
		persist() -- first: saved, whatever the UI below does
		if #names > 0 then
			guard.run("the finish popup", popup.show, names, shown)
		end
		guard.run("the overlay", overlay.refresh)
		guard.run("the plugin window", pluginWindow.refresh)
	end

	-- "Stop sound" / "Dismiss": a full cell's speaker button, or a click on a compact
	-- one, while there's something to dismiss (app.needsDismiss).
	function actions.stopSound(timer)
		dismiss(timer)
		persist() -- `wentOff` is saved
		overlay.refresh() -- the main button is restart or pause again
		pluginWindow.refresh()
	end

	-- The plugin window's speaker: every timer's.
	function actions.stopAllSounds()
		sound.stopAllRepeating()
		for _, t in ipairs(timers) do
			t.wentOff = nil
		end
		persist()
		overlay.refresh()
		pluginWindow.refresh()
	end

	-- The finish popup closed with its X: its timers are dismissed.
	function actions.dismissSounds(list)
		for _, timer in ipairs(list) do
			if timer then -- false for a line that isn't a timer's (the test popup)
				dismiss(timer)
			end
		end
		persist()
		overlay.refresh()
		pluginWindow.refresh()
	end

	return {
		onFinished = onFinished,
		dismiss = dismiss,
		-- Close the confirm dialog, if open (PluginShutdown).
		destroy = function()
			local dialog = confirmDialog
			confirmDialog = nil
			if dialog then
				dialog:Destroy()
			end
		end,
	}
end

return M
