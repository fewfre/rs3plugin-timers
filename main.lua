-- main.lua — Persistent Timers plugin entry point.
--
-- Wires the modules together (DEVELOPMENT.md, "Layout"), owns the timers' actions (every
-- change to a timer goes through one; the settings' are in src/settings_actions.lua),
-- and runs the 50 Hz Event.Logic loop that counts timers down and fires their
-- finishes (alarm, popup).
--
-- Requires PrettyUI (mod.io 6398181): plugin.json lists it in requiredDependencies,
-- so the client loads it first, as the global `prettyui`.
--
-- Saving: on every change, when a timer finishes, and at shutdown (logging out
-- too), in one write. A running timer is saved by its end time, which doesn't
-- change while it runs, so nothing needs saving in between.
--
-- Time away: at load, src/time/sync.lua finds the time, and what's left of each
-- running timer is its end less now (src/time/clock.lua). Timers err late, never
-- early.

local Timers = require("src/timers")
local Clock = require("src/time/clock")
local store = require("src/store")
local SettingsActions = require("src/settings_actions")
local sound = require("src/sound/controller")
local Overlay = require("src/ui/overlay/overlay")
local Editor = require("src/ui/editor")
local PluginWindow = require("src/ui/plugin_window")
local Popup = require("src/ui/popup")
local BuffBar = require("src/ui/buff_bar")
local ChatClock = require("src/time/chat_clock")
local TimeSync = require("src/time/sync")
local dev = require("src/dev")
local guard = require("src/guard") -- one failing part doesn't stop the rest
guard.reset() -- this load's failures are logged afresh
local activity = require("src/triggers/activity")
local xp = require("src/triggers/xp")
-- What restarts timers, by trigger (Timers.TRIGGERS' values); each listens only while some
-- timer restarts on it (setActive), and take() says whether it happened this tick
-- (truthy). A source with matches(t, taken) restarts only the timers it accepts
-- (an XP timer's skill).
local restartSources = { activity = activity, xp = xp }
-- One per trigger: a timer whose trigger had none would load but never restart.
for _, trigger in pairs(Timers.TRIGGERS) do
	assert(restartSources[trigger], "no restart source for trigger " .. trigger)
end

local LOGIC_SUB = "persistenttimers"
local LAYER_SUB = "persistenttimers"
local LOGIC_HZ = 50
local DT = 1 / LOGIC_HZ
local REFRESH_TICKS = 25 -- 500 ms, matching Alt1's update cadence
local tickCount = 0 -- Event.Logic ticks since load

if not prettyui then
	print("[Persistent Timers] PrettyUI (mod.io 6398181) is not loaded; install it and reload this plugin.")
	return
end

local timers, savedAt = store.loadTimers() ---@type Timer[], number?
local clock = Clock.new(savedAt)

-- Timers running at load, waiting for the time: what the chat line reports on.
local runningAtLoad = {}
-- Timers that have finished since load (a repeating one never shows as finished).
local finishedSinceLoad = {}
-- Timers restarted since load: they no longer count the time away.
local restartedSinceLoad = {}
for _, t in ipairs(timers) do
	if Timers.isWaiting(t) then
		runningAtLoad[#runningAtLoad + 1] = t
	end
end

local app = {
	timers = timers,
	settings = store.loadSettings(),
	actions = {},
	clockStale = false, -- the game clock looks hidden (the overlay's notice line)
	devChatAccess = store.devChatAccess(), -- dev plugins: chat access granted at load (plugin window)
	devPcClock = store.devPcClock(), -- dev plugins: the PC's clock used at load (plugin window)
	-- The time came from the PC's clock at load (src/time/sync.lua): then the game
	-- clock's "hidden" notice, the plugin window's advice about the time, and the
	-- chat line don't apply.
	usesSystemTime = false,
	-- Whether plugin.json offers chat access (src/time/chat_clock.lua OFFERED;
	-- DORMANT while false): the plugin window suggests allowing it only then.
	chatOffered = ChatClock.OFFERED,
	timeStatus = nil, -- nil, or while timers wait for the time: "checking" or "unknown" (overlay notice)
}
sound.reset()

-- Event.Logic ticks since load: what the finished-timer pulse follows (src/ui/colour.lua).
function app.ticks()
	return tickCount
end

-- Now in Unix seconds, nil while the time isn't known (src/time/clock.lua; from the game
-- clock, up to a minute behind until its next minute change).
function app.now()
	return clock.wall
end

-- The plugin build layer every plugin draws on; nil outside the game view.
function app.layer()
	return ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
end

-- Callbacks PrettyUI fires (clicks, onChange, onConfirm, drags) run as the PrettyUI
-- plugin, where `prettyui` is nil and PersistentDB writes fail (seen in the client).
-- So every callback handed to PrettyUI goes through app.defer, which queues it to
-- run as us, at the start of our next Event.Logic tick (~20 ms).
local deferred = {}

function app.defer(fn)
	return function(...)
		deferred[#deferred + 1] = { fn = fn, n = select("#", ...), ... }
	end
end

local function runDeferred()
	-- One at a time; one that fails is noted (src/guard.lua), and the rest still run.
	while #deferred > 0 do
		local job = table.remove(deferred, 1)
		guard.run("a deferred action", job.fn, table.unpack(job, 1, job.n))
	end
end

local sync -- forward: made once the countdown exists (below)
local onFinished -- forward: defined with the countdown (below); saveTimer uses it

-- The timers whose time left came from their saved end time (settle()) while the
-- time isn't exact. A game clock reading gives the start of its minute, so they got
-- up to a minute too much (a chat line's whole seconds: up to a second); the first
-- catch-up (the next minute change, or the chat line) takes it off them. Only them:
-- the others counted real ticks, so it would end them early. A repeating timer
-- stays in it through its rounds (each carries the excess on); a restart takes it
-- out. nil when nothing is owed: after that first catch-up (later ones, for ticks
-- missed mid-session, count for every timer), or once the minute changes with
-- nothing missed. Weak keys, so a deleted timer drops out.
local owesCatchUp ---@type table<Timer, true>?

-- "Repeat sound until dismissed": the overlay shows its speaker button (compact:
-- marker) while a timer's alarm repeats, the plugin window "Stop sound" while any does.
app.isSoundRepeating = sound.isRepeating
app.isAnySoundRepeating = sound.anyRepeating
-- What dismissing takes away: a repeated sound, or a repeating timer's (or alarm's)
-- ALARM, pulse, and buff bar entry (Timers.isAlerting; not while it waits for the
-- time, when it shows WAITING). The overlay's speaker button (compact: a click) and
-- the plugin window's shows while it's there.
local function showsAlarm(t)
	return t.wentOff == true and Timers.isAlerting(t)
end
function app.needsDismiss(t)
	return sound.isRepeating(t) or showsAlarm(t)
end
function app.anyNeedsDismiss()
	if sound.anyRepeating() then
		return true
	end
	for _, t in ipairs(app.timers) do
		if showsAlarm(t) then
			return true
		end
	end
	return false
end
local overlay = Overlay.create(app)
local editor = Editor.create(app)
-- Whether the overlay is on screen (built): the plugin window's "Auto-fit width"
-- measures it as built, so it waits until it is.
function app.overlayShown()
	return overlay.isBuilt()
end

local pluginWindow = PluginWindow.create(app)
local popup = Popup.create(app)
local buffBar = BuffBar.create(app)
local settingsActions = SettingsActions.create(app, { overlay = overlay, pluginWindow = pluginWindow, popup = popup })
local confirmDialog ---@type PrettyUI.Dialog?

-- A timer's `now` for its end time: the latest the time can be (src/time/clock.lua),
-- so one that counted real ticks errs late while the clock isn't exact; `wall` for
-- one that owes the catch-up, whose time left already has the excess.
local function nowFor(t)
	if owesCatchUp and owesCatchUp[t] then
		return clock.wall
	end
	return Clock.latest(clock)
end

-- When a running timer ends (wall seconds), nil while the time isn't known (the
-- compact tooltip's end time).
function app.endsAt(t)
	return clock.wall and nowFor(t) + t.remaining
end

-- Save the timers: running ones by their end time, with the time of the save.
local function persist()
	store.saveTimers(timers, clock.wall, Clock.saveValue(clock), nowFor)
end

local function indexOf(timer)
	for i, t in ipairs(timers) do
		if t == timer then
			return i
		end
	end
end

------------------------------------------------------------------ actions ----

local actions = app.actions

-- `adding`: `timer` isn't in the list yet (a preset, such as a logout timer's):
-- the window adds it on "Add timer", and Cancel leaves nothing behind.
function actions.openEditor(timer, adding)
	editor.open(timer, adding)
end

-- Listen for whatever some timer restarts on (restartSources), and only that. It
-- subscribes and unsubscribes, which stay outside pcall (AGENTS.md), so it runs only
-- at load and from the tick, unguarded; an action, which runs guarded (runDeferred),
-- sets `listenDue` instead, for the next tick.
local listenDue = false
local function listenForRestarts()
	for trigger, source in pairs(restartSources) do
		source.setActive(Timers.anyRestartOn(timers, trigger))
	end
end

-- Dismiss `timer` (no save or redraw: the caller's): its repeated sound stops, and
-- a repeating one (or an alarm) that went off stops showing so (app.needsDismiss).
local function dismiss(timer)
	sound.stopRepeating(timer)
	timer.wentOff = nil
end

-- Place an alarm at its next time (Timers.align), from `wall`: never ahead of the
-- real time, so it errs late, by what owesCatchUp takes off (as for the timers
-- settled from a save); with the time unknown, it waits until it's known.
local function placeAlarm(t)
	Timers.align(t, clock.wall)
	if owesCatchUp and clock.wall then
		owesCatchUp[t] = true
	end
end

function actions.saveTimer(timer, fields)
	local finished = false
	local saved = timer
	if timer and indexOf(timer) then
		-- Editing it is seeing it: its sound stops and its popup line goes (the
		-- popup too, if that was its only line).
		dismiss(timer)
		popup.remove({ timer })
		local wasDone = timer.remaining <= 0
		-- Shortened below the time already run: it finishes now.
		finished = Timers.applyEdit(timer, fields)
		if wasDone and owesCatchUp then
			-- Repeat turned on for it: a fresh round, counted on real ticks.
			owesCatchUp[timer] = nil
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
	listenDue = true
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
local LOGOUT_WARN = 60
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
	if owesCatchUp then
		owesCatchUp[timer] = nil -- starts over on real ticks
	end
	restartedSinceLoad[timer] = true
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
	local i = indexOf(timer)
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

-------------------------------------------------------------- bulk actions ----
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

-- Dev plugins: the plugin window's "Use PC clock" checkbox. It applies from the next
-- load (prl), when the time is read.
function actions.setDevPcClock(on)
	app.devPcClock = on == true
	store.setDevPcClock(app.devPcClock)
end

-- Dev plugins: the plugin window's "Chat access" checkbox. Granted while timers
-- wait for the time, the chat line goes out at the next refresh.
-- DORMANT, as is all chat access (src/time/chat_clock.lua's header).
function actions.setDevChatAccess(on)
	app.devChatAccess = on == true
	store.setDevChatAccess(app.devChatAccess)
	sync.setDevChatAccess(app.devChatAccess)
end

------------------------------------------------------------------- finish ----

-- Timers that finished in the same tick (several at once is likely in the login
-- catch-up). Each distinct alarm plays once rather than stacking, and the popup is
-- built once with all their names.
function onFinished(list)
	-- Each sound once a tick, so several missing alarms' fallback plays once.
	local names, shown = {}, {}
	for _, timer in ipairs(list) do
		finishedSinceLoad[timer] = true
		sound.playFinished(timer, tickCount) -- the fallback for a missing sound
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

-- The time just became known: what's left of the timers that waited for it is
-- their end less now. Those that ran out while away finish now, together; save.
local function settle()
	owesCatchUp = nil
	if clock.slack > 0 then -- up to a minute behind (game clock), or a second (chat)
		owesCatchUp = setmetatable({}, { __mode = "k" })
		for _, t in ipairs(timers) do
			if Timers.isWaiting(t) then
				owesCatchUp[t] = true
			end
		end
	end
	local finished = Timers.settle(timers, clock.wall)
	if #finished > 0 then
		onFinished(finished) -- saves
	else
		persist()
	end
	overlay.invalidate() -- the notice goes, and the rows show their times
	pluginWindow.refresh()
end

------------------------------------------------------------ lifecycle ----

-- Called by the client on `prl`, on disable, and when logging out; it runs to the
-- end (seen in the client, by the lines dev plugins log). Defined before any UI is
-- built. Unsubscribes directly (not via pcall, which aborted the client on
-- self-reload: UberMouse/rsplugins docs/api-concepts.md), saves, and destroys
-- everything this plugin created. Past the unsubscribes, each part is guarded
-- (src/guard.lua), so one failing doesn't leave the others on the shared layer.
function PluginShutdown()
	Event.Logic.Unsubscribe(LOGIC_SUB)
	Event.ContentLayerReady.Unsubscribe(LAYER_SUB)
	activity.stop() -- their own unsubscribes
	xp.stop()
	sound.restoreLoginVolume() -- the player's own, if "Custom volume" held it
	-- After the unsubscribes, and written so it can't fail: nothing may stop them.
	local running = 0
	for _, t in ipairs(timers) do
		if (tonumber(t.remaining) or 0) > 0 and t.paused ~= true then -- as Timers.isPaused
			running = running + 1
		end
	end
	dev.log(string.format("shutdown: start, %d timers (%d running), %.1f s since load", #timers, running,
		tickCount / LOGIC_HZ))
	guard.run("saving the timers", persist)
	guard.run("saving the settings", actions.saveSettings)
	if confirmDialog then
		local dialog = confirmDialog
		confirmDialog = nil
		guard.run("the confirm dialog", dialog.Destroy, dialog)
	end
	guard.run("the editor", editor.destroy)
	guard.run("the plugin window", pluginWindow.destroy)
	guard.run("the overlay", overlay.destroy)
	guard.run("the finish popup", popup.destroy)
	guard.run("the buff bar", buffBar.destroy)
	guard.flush()
	-- The chat clock's unsubscribe: directly too, but last, so should it fail, the
	-- saves and destroys above are done.
	if sync then -- nil if the load stopped with an error before it was made
		sync.shutdown()
	end
	dev.log("shutdown: done (timers and the time saved)")
end

Event.ContentLayerReady.Subscribe(LAYER_SUB, function(...)
	guard.run("the plugin window", pluginWindow.mount, ...)
	guard.flush()
end)

-- Count every timer down by `seconds`, firing finishes together. With `catchUp`,
-- the seconds are time the clock says was missed rather than ticked: a minute
-- change after a game clock reading, the chat line's exact time, or ticks missed
-- later. The first catch-up counts only for the timers that owe it (owesCatchUp),
-- and none counts for a timer that restarts on something (Timers.restartOn): that one
-- counts from login (the game's idle timer starts there), so it would only end it
-- early. The callers clear owesCatchUp once the time is exact (a minute change, or
-- the chat line), as a game clock's first reading at load can catch up without
-- being exact.
local function countDown(seconds, catchUp)
	local finished = {}
	local owed = catchUp and owesCatchUp
	for _, t in ipairs(timers) do
		local counts = not catchUp or (not Timers.restartOn(t) and (not owed or owed[t]))
		if counts and Timers.tick(t, seconds) then
			finished[#finished + 1] = t
		end
	end
	if #finished > 0 then
		onFinished(finished)
	end
end

-- The time-away summary in the chat line (DORMANT: src/time/chat_clock.lua): the
-- timers that were running at load and still are in the list, not restarted since.
local function awaySummary(away)
	local n, finished = 0, 0
	for _, t in ipairs(runningAtLoad) do
		if indexOf(t) and not restartedSinceLoad[t] then
			n = n + 1
			if finishedSinceLoad[t] then
				finished = finished + 1
			end
		end
	end
	return string.format("[Persistent Timers] Away %s: %d timer%s counted down%s.",
		Timers.initialLabel(away), n, n == 1 and "" or "s",
		finished > 0 and string.format(", %d finished", finished) or "")
end

-- Where the time comes from (src/time/sync.lua); what the timers do with it, here.
sync = TimeSync.create(app, clock, {
	hz = LOGIC_HZ,
	ticks = app.ticks,
	ranAtLoad = #runningAtLoad > 0,
	settle = settle,
	-- Time the clock says was missed: counted down (only for the timers that owe it).
	catchUp = function(seconds)
		countDown(seconds, true)
	end,
	-- The time is exact (a minute change, or the chat line): nothing more is owed.
	exact = function()
		owesCatchUp = nil
	end,
	changed = function()
		persist()
		overlay.refresh()
	end,
	anyWaiting = function()
		return Timers.anyWaiting(timers)
	end,
	summary = awaySummary,
	invalidate = function()
		overlay.invalidate()
	end,
})

-- Activity (or an XP gain) restarts the timers that restart on it (`trigger`, from
-- `source`); one that had finished shows at once (and leaves the popup), the others
-- at the next refresh. Not saved: they start over at load.
local function restartFrom(trigger, source)
	local taken = source.take()
	if taken then
		local accepts = source.matches and function(t)
			return source.matches(t, taken)
		end
		local wereDone = Timers.restartAllOn(timers, trigger, accepts)
		if #wereDone > 0 then
			for _, t in ipairs(wereDone) do
				dismiss(t)
			end
			guard.run("the finish popup", popup.remove, wereDone)
			guard.run("the overlay", overlay.refresh)
			guard.run("the plugin window", pluginWindow.refresh)
		end
	end
end

-- Each tick, the timers count down first; then each part takes its turn, guarded
-- (src/guard.lua): one that fails (a PrettyUI internal changed, say) is noted once
-- and skipped, and the timers still count, finish, save, and play their alarms.
Event.Logic.Subscribe(LOGIC_SUB, function()
	-- First: everything this handler does is one tick (sound.playFinished counts on it).
	tickCount = tickCount + 1
	runDeferred()
	Clock.advance(clock, DT)
	guard.run("counting down", countDown, DT)
	local refreshDue = tickCount % REFRESH_TICKS == 0
	-- the time's sources, the time notice, and the clock warning
	guard.run("the time sources", sync.onTick, refreshDue)
	guard.run("the settings", settingsActions.onTick) -- a slider's save, once it's still
	guard.run("the overlay", function()
		-- The layer may not exist yet at load (e.g. still in the lobby): build once it does.
		if app.settings.overlayVisible and not overlay.isBuilt() and refreshDue and app.layer() then
			overlay.invalidate()
		end
		overlay.onTick(refreshDue)
	end)
	guard.run("the plugin window", pluginWindow.onTick)
	guard.run("the finish popup", popup.onTick, DT)
	guard.run("repeating alarms", sound.repeatDue, tickCount, DT)
	guard.run("the buff bar", buffBar.onTick, tickCount)
	for trigger, source in pairs(restartSources) do
		guard.run("restarts on " .. tostring(trigger), restartFrom, trigger, source)
	end
	if refreshDue then
		guard.run("the plugin window", pluginWindow.refresh)
		guard.run("the buff bar", buffBar.sync)
		if not Clock.known(clock) and Timers.anyWaiting(timers) then
			-- chat access may have been granted since (once a load)
			guard.run("the time sources", sync.requestChatTime)
		end
	end
	guard.flush() -- log what failed this tick
	-- Last, unguarded (it subscribes and unsubscribes): should it fail, the rest of
	-- the tick has run.
	if refreshDue or listenDue then
		listenDue = false
		listenForRestarts()
	end
	-- No saves on a timer here: a running timer is saved by its end time, which
	-- doesn't change while it runs. Every change (and PluginShutdown) saves.
end)

-- The Audio choice: before sync.start, as timers that ran out while away finish
-- there and play their alarms; and after PluginShutdown is defined, which puts back
-- the login music volume "Custom volume" changes.
sound.setAudio(app.settings)
-- The time at once from the PC's clock, before the overlay first draws.
guard.run("the time sources", sync.start)
guard.run("the overlay", overlay.build)
dev.log(string.format("loaded: %d timers", #timers))
listenForRestarts()
