-- main.lua — Persistent Timers plugin entry point.
--
-- Wires the modules together, owns the app's actions (every state change goes
-- through them), and drives the 50 Hz Event.Logic loop that counts timers down
-- and fires finish events (alarm sound + optional popup).
--
-- Layout (pure core vs. client-facing shell, as in Chore Tracker):
--   * src/timers.lua  – pure timer model: tick/pause/restart, edit rules,
--                       formatting, input parsing. Tested by spec/timers_spec.lua.
--   * src/clock.lua   – pure wall-clock tracking: time away, missed ticks.
--                       Tested by spec/clock_spec.lua.
--   * src/store.lua   – PersistentDB: timer list (+ save time) and overlay settings.
--   * src/sound.lua   – alarm-sound lookup and audio.Play (the lists: src/sound_list.lua).
--   * src/overlay.lua – always-visible, Alt-draggable PrettyUI panel of timers.
--   * src/editor.lua  – PrettyUI add/edit window.
--   * src/ribbon.lua  – the ribbon icon's plugin window (Event.ContentLayerReady).
--   * src/popup.lua   – the movable "timer finished" popup.
--   * src/monitors/system_clock.lua – the time at load from the PC's clock (the main source).
--   * src/monitors/chat_clock.lua – the exact time at load from a chat line (chatAccess;
--                       DORMANT: plugin.json doesn't offer it).
--   * src/textfit.lua – cut labels to a pixel width.
--
-- Requires PrettyUI (mod.io 6398181), declared in plugin.json's
-- requiredDependencies; the client loads it first as the global `prettyui`.
--
-- Persistence: on every change, when a timer finishes, and on shutdown (logging
-- out too), in one write; a running timer by its end time, which doesn't change
-- while it runs, so nothing needs saving in between.
--
-- Time away: timers count down by Event.Logic ticks while logged in, and are saved
-- with their end times. At load, the time comes from the PC's clock
-- (src/monitors/system_clock.lua, readSystemTime), if it can be trusted. Otherwise
-- running timers wait (overlay: WAITING, and a notice) until it's known: from the
-- game's minute clock (CLOCK_TIME_DATE_MINUTES, which only updates while the game
-- clock is shown), or the exact time from a chat line's timestamp with the
-- chatAccess permission (src/monitors/chat_clock.lua; DORMANT). Then what's left of
-- each is its end less now (src/clock.lua). Errs late, never early.

local Timers = require("src/timers")
local Clock = require("src/clock")
local store = require("src/store")
local sound = require("src/sound")
local Overlay = require("src/overlay")
local Editor = require("src/editor")
local Ribbon = require("src/ribbon")
local Popup = require("src/popup")
local BuffBar = require("src/buff_bar")
local ChatClock = require("src/monitors/chat_clock")
local dev = require("src/dev")
local activity = require("src/monitors/activity")
local xp = require("src/monitors/xp")
local systemClock = require("src/monitors/system_clock")
-- What restarts timers, by Timers.RESTART_ON key; each listens only while some
-- timer restarts on it (setActive), and take() says whether it happened this tick.
local restartSources = { activity = activity, xp = xp }
-- One per trigger: a timer whose trigger had none would load but never restart.
for trigger in pairs(Timers.RESTART_ON) do
	assert(restartSources[trigger], "no restart source for trigger " .. trigger)
end

local LOGIC_SUB = "persistenttimers"
local LAYER_SUB = "persistenttimers"
local LOGIC_HZ = 50
local DT = 1 / LOGIC_HZ
local REFRESH_TICKS = 25 -- 500 ms, matching Alt1's update cadence
local FAST_CLOCK_TICKS = LOGIC_HZ -- read the clock every tick for this long, until it answers
-- The game clock changes every minute while it is shown; this long without a change
-- means it is hidden (its variable only updates then): at the next login, running
-- timers would wait until it's shown.
local CLOCK_STALE_TICKS = 75 * LOGIC_HZ
-- How long running timers wait for the chat line's time before the overlay says the
-- time is unknown (it normally comes back a tick after it's posted).
local CHAT_WAIT_TICKS = 5 * LOGIC_HZ
-- How long a game clock reading in the save's own minute waits for the minute to
-- change (src/clock.lua `confirming`) before the overlay says the time is unknown.
local CONFIRM_TICKS = 65 * LOGIC_HZ
local tickCount = 0 -- Event.Logic ticks since load

---@class Timer
---@field name string "" shows the duration instead (Timers.displayName)
---@field length number seconds
---@field remaining number seconds (while waiting: the full length, standing in)
---@field endsAt number? wall seconds it ends: set while it waits for the time (Timers.isWaiting)
---@field paused boolean
---@field notify boolean popup when finished
---@field pulse boolean pulse the row while finished
---@field sound string resource key, "" for none
---@field fillColour string? bar colour while running, "RRGGBB" (nil: the default)
---@field doneColour string? bar colour once finished, "RRGGBB" (nil: the default)
---@field buffBar "buff"|"debuff"|nil the game bar it shows in once finished (src/buff_bar.lua)
---@field restartOn "activity"|"xp"|nil what restarts it (Timers.RESTART_ON: src/monitors/activity.lua, src/monitors/xp.lua)
---@field repeats boolean starts its next round as soon as it finishes (never with restartOn)
---@field repeatSound boolean its alarm plays again every Timers.SOUND_EVERY s once finished, until dismissed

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

-- The game's wall clock, in minutes since the Unix epoch; nil if not available yet.
local function clockMinute()
	local ok, value = pcall(function()
		return var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value
	end)
	return ok and value or nil
end

local app = {
	Timers = Timers,
	sound = sound,
	timers = timers,
	overlaySettings = store.loadOverlay(),
	actions = {},
	clockStale = false, -- the game clock looks hidden (overlay shows a warning)
	devChatAccess = store.devChatAccess(), -- dev plugins: chat access granted at load (plugin window)
	devPcClock = store.devPcClock(), -- dev plugins: the PC's clock used at load (plugin window)
	-- The time came from the PC's clock at load (readSystemTime): then the game
	-- clock's "hidden" warning, the plugin window's advice on chat access and the
	-- game clock, and the chat line are moot.
	usesSystemTime = false,
	-- Whether plugin.json offers chat access (src/monitors/chat_clock.lua OFFERED;
	-- DORMANT while false): the plugin window suggests allowing it only then.
	chatOffered = ChatClock.OFFERED,
	timeStatus = nil, -- nil, or while timers wait for the time: "checking" or "unknown" (overlay notice)
}
sound.masterBus = app.overlaySettings.masterAlarms

-- Event.Logic ticks since load: what the finished-timer pulse follows (src/pulse.lua).
function app.ticks()
	return tickCount
end

-- Now in Unix seconds, nil while the time isn't known (src/clock.lua; from the game
-- clock, up to a minute behind until its next minute change).
function app.now()
	return clock.wall
end

-- The plugin build layer every plugin draws on; nil outside the game view.
function app.layer()
	return ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
end

-- Callbacks PrettyUI fires (clicks, onChange, onConfirm, drags) run as the PrettyUI
-- plugin, not as us: there `prettyui` is nil and PersistentDB fails with "missing
-- local plugin information" (seen in the client). So every callback we hand to
-- PrettyUI goes through app.defer, which queues it to run at the start of our
-- next Event.Logic tick (~20 ms), in our own context.
local deferred = {}

function app.defer(fn)
	return function(...)
		deferred[#deferred + 1] = { fn = fn, n = select("#", ...), ... }
	end
end

local function runDeferred()
	-- One at a time, so an error leaves the rest queued for the next tick.
	while #deferred > 0 do
		local job = table.remove(deferred, 1)
		job.fn(table.unpack(job, 1, job.n))
	end
end

local chatClock -- forward: made once countDown exists (below)
-- Whether chat access is granted: read at load, with the refresh and when the dev
-- checkbox changes it (not every tick).
-- DORMANT (Nov 2026): plugin.json doesn't list `chatAccess` (optionalPermissions),
-- so a published plugin is never granted it and this never runs there; see
-- src/monitors/chat_clock.lua. Kept for when the PC's clock can't be used in
-- production (a Lua 5.5 client, a changed sandbox, moderation refusing it).
local chatAllowed = false
local chatLogged = false -- whether its value went to the console yet
-- Read it again; dev plugins log it at load and whenever it changes (the dev
-- "Chat access" checkbox reports nothing else while the PC's clock gives the time).
local function updateChatAllowed()
	local now = chatClock.available()
	if now ~= chatAllowed or not chatLogged then
		dev.log("chat access: " .. (now and "granted" or "not granted"))
		chatLogged = true
	end
	chatAllowed = now
end
local onFinished -- forward: defined with the countdown (below); saveTimer uses it

-- "Repeat sound until dismissed" (a timer's repeatSound): finished timers whose alarm
-- plays again every SOUND_EVERY seconds, by the seconds until it next does. Not
-- saved, so it stops at logout. Dismissed (stopSound) by restarting, pausing,
-- editing or deleting the timer, its speaker button (a click, compact), the finish
-- popup's X, and for a logout or XP timer, what restarts it.
local SOUND_EVERY = Timers.SOUND_EVERY
local soundRepeating = {}
-- The tick each alarm (by sound number) last played: one sound plays at most once a
-- tick, whether for a finish or a repeat.
local playedOnTick = {}
local function playOnce(soundID)
	if playedOnTick[soundID] ~= tickCount then
		playedOnTick[soundID] = tickCount
		sound.playID(soundID)
	end
end

local function stopSound(timer)
	soundRepeating[timer] = nil
end

-- Timers whose time left came from their saved end time (settle()), while the time
-- isn't exact. Settled from a game clock reading, the start of its minute, that's
-- up to a minute too much (from a chat line, whole seconds, up to a second): the
-- first catch-up (the next minute change, or the chat line) takes it off them. Only them: the others counted real ticks, and it
-- would end them early (a timer started or restarted in that minute, or while the
-- time was unknown). A repeating one stays in it through its rounds (each carries
-- the excess on); a restart leaves it. nil when nothing is owed: once the first
-- catch-up is done (later ones, ticks missed mid-session, count for every timer),
-- or once the minute changes with nothing missed. Weak keys: a deleted timer just drops out.
local owesCatchUp ---@type table<Timer, true>?

-- The overlay shows its speaker button (compact: marker) while this is true.
function app.isSoundRepeating(timer)
	return soundRepeating[timer] ~= nil
end
-- The plugin window shows "Stop sound" while this is true.
function app.isAnySoundRepeating()
	return next(soundRepeating) ~= nil
end
local overlay = Overlay.create(app)
local editor = Editor.create(app)
-- Whether the overlay is on screen (built): the plugin window's "Auto-fit width"
-- measures it as built, so it waits until it is.
function app.overlayShown()
	return overlay.isBuilt()
end

local ribbon = Ribbon.create(app)
local popup = Popup.create(app)
local buffBar = BuffBar.create(app)
local confirmDialog ---@type PrettyUI.Dialog?

-- Save the timers: running ones by their end time, with the time of the save.
-- A timer's `now` for its end time: the latest the time can be (src/clock.lua),
-- so one that counted real ticks errs late while the clock isn't exact; `wall` for
-- one that owes the catch-up, whose time left already has the excess.
local function endNow(t)
	if owesCatchUp and owesCatchUp[t] then
		return clock.wall
	end
	return Clock.latest(clock)
end

-- When a running timer ends (wall seconds), nil while the time isn't known (the
-- compact tooltip's end time).
function app.endsAt(t)
	return clock.wall and endNow(t) + t.remaining
end

local function persist()
	store.saveTimers(timers, clock.wall, Clock.saveValue(clock), endNow)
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

-- Listen for whatever some timer restarts on (restartSources), and only that.
local function listenForRestarts()
	for trigger, source in pairs(restartSources) do
		source.setActive(Timers.anyRestartOn(timers, trigger))
	end
end

function actions.saveTimer(timer, fields)
	local finished = false
	if timer and indexOf(timer) then
		-- Editing it is seeing it: its sound stops and its popup line goes (the
		-- popup too, if that was its only line).
		stopSound(timer)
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
		t.notify = fields.notify == true
		t.pulse = fields.pulse == true
		t.sound = fields.sound or Timers.DEFAULT_SOUND
		t.fillColour = Timers.cleanColour(fields.fillColour)
		t.doneColour = Timers.cleanColour(fields.doneColour)
		t.buffBar = Timers.BUFF_BARS[fields.buffBar] and fields.buffBar or nil
		-- A preset (actions.openEditor's `adding`) keeps its kind.
		t.restartOn = timer and timer.restartOn or nil
		t.repeats = fields.repeats == true and not t.restartOn
		t.repeatSound = fields.repeatSound == true
		timers[#timers + 1] = t
	end
	if finished then
		onFinished({ timer }) -- alarm and popup as at any finish; saves
	else
		persist()
	end
	listenForRestarts()
	overlay.invalidate() -- a row may have been added; rebuild on the next tick
	ribbon.refresh()
end

function actions.togglePause(timer)
	stopSound(timer)
	if Timers.isPaused(timer) then
		Timers.resume(timer)
	else
		Timers.pause(timer)
	end
	persist()
	overlay.refresh()
	ribbon.refresh()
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
	t.restartOn = "activity" -- how it notifies (alarm, popup, ...) is the player's pick, in the window
	actions.openEditor(t, true)
end

-- The plugin window's "Add XP timer": a timer that restarts on every XP gain, so
-- it finishes once you've gone its length without any (say, AFK skilling that
-- stopped). Two minutes to start with; the add window changes it.
function actions.addXpTimer()
	local t = Timers.new("No XP", 2 * 60)
	t.restartOn = "xp"
	actions.openEditor(t, true)
end

function actions.restart(timer)
	stopSound(timer)
	popup.remove({ timer }) -- no longer finished
	if owesCatchUp then
		owesCatchUp[timer] = nil -- starts over on real ticks
	end
	restartedSinceLoad[timer] = true
	Timers.restart(timer)
	persist()
	overlay.refresh()
	ribbon.refresh()
end

function actions.deleteTimer(timer)
	local i = indexOf(timer)
	if not i then
		return
	end
	table.remove(timers, i)
	stopSound(timer)
	popup.remove({ timer })
	if editor.isEditing(timer) then
		editor.destroy() -- its Save would otherwise write into a deleted timer
	end
	persist()
	overlay.invalidate()
	ribbon.refresh()
end

function actions.confirmDelete(timer)
	local layer = app.layer()
	if not layer then
		return -- nothing to draw on (e.g. a loading screen); the user can retry
	end
	if confirmDialog then
		confirmDialog:Destroy()
	end
	confirmDialog = prettyui.Confirm.new(layer, {
		categoryID = "auto",
		title = "DELETE TIMER",
		body = 'Delete "' .. Timers.displayName(timer) .. '"?',
		confirmLabel = "DELETE",
		confirmVariant = "negative",
		-- Runs as PrettyUI (see app.defer); returning nil lets the dialog close itself.
		onConfirm = function()
			confirmDialog = nil
			app.defer(actions.deleteTimer)(timer)
		end,
		onCancel = function()
			confirmDialog = nil
		end,
	})
end

function actions.saveOverlay()
	store.saveOverlay(app.overlaySettings)
end

function actions.setOverlayVisible(visible)
	if app.overlaySettings.visible == visible then
		return
	end
	app.overlaySettings.visible = visible
	actions.saveOverlay()
	overlay.invalidate()
	ribbon.refresh()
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

-- How long the popup stays, in whole seconds (0 = until closed). Returns false,
-- changing nothing, for anything else (blank, negative, fractional).
function actions.setPopupSeconds(value)
	local seconds = store.popupSeconds(value)
	if not seconds then
		return false
	end
	app.overlaySettings.popupSeconds = seconds
	actions.saveOverlay()
	return true
end

-- Alarms (and previews) at master volume, past the game's sound sliders.
function actions.setMasterAlarms(on)
	app.overlaySettings.masterAlarms = on == true
	sound.masterBus = on == true
	actions.saveOverlay()
end

-- The bar colours of timers without their own ("RRGGBB"; nil for the built-in
-- default), keyed "fillColour" (running) and "doneColour" (finished); a key left
-- out is unchanged. One save and one rebuild for both.
local DEFAULT_COLOURS = { fillColour = Timers.DEFAULT_FILL, doneColour = Timers.DEFAULT_DONE }
function actions.setDefaultColours(colours)
	local changed = false
	for which, builtIn in pairs(DEFAULT_COLOURS) do
		if colours[which] ~= nil then
			local hex = Timers.cleanColour(colours[which])
			if hex == builtIn then
				hex = nil
			end
			if app.overlaySettings[which] ~= hex then
				app.overlaySettings[which] = hex
				changed = true
			end
		end
	end
	if changed then
		actions.saveOverlay()
		overlay.invalidate() -- the bars' colours (buff bar entries follow at the next sync)
		ribbon.refresh()
	end
end

-- The plugin window's sliders apply as they move, and are saved once the slider has
-- been still for a moment (this many ticks), not on every step of a drag.
local sliderSaveIn = 0

-- The overlay's background opacity, in percent (the plugin window's slider).
function actions.setOverlayOpacity(percent)
	local opacity = store.opacity(percent)
	if not opacity or opacity == app.overlaySettings.opacity then
		return
	end
	app.overlaySettings.opacity = opacity
	overlay.setOpacity()
	sliderSaveIn = 25
end

-- The list's columns (the plugin window's slider).
function actions.setOverlayColumns(columns)
	local n = store.columns(columns)
	if not n or n == app.overlaySettings.columns then
		return
	end
	app.overlaySettings.columns = n
	if app.overlaySettings.layout == "list" then
		overlay.invalidate() -- rebuilt for the new number of columns
	end
	sliderSaveIn = 25
end

-- Show a sample finish popup, so it can be dragged into place.
function actions.showTestPopup()
	popup.show("Test: drag the title bar to move it")
end

function actions.resetPopupPosition()
	app.overlaySettings.popupX, app.overlaySettings.popupY = nil, nil
	actions.saveOverlay()
	popup.rebuild() -- a popup that's up moves there, keeping its names
end

-- The overlay's height set by hand (its top and bottom edges), or fitted to its timers.
function actions.setOverlayManualHeight(on)
	app.overlaySettings.manualHeight = on == true
	-- Either way, forget the saved height: switched on, it starts from the height
	-- the overlay has now (fixed at the rebuild), not one left from an earlier time.
	app.overlaySettings.height = nil
	actions.saveOverlay()
	overlay.invalidate()
	ribbon.refresh()
end

function actions.setOverlayHeader(show)
	app.overlaySettings.showHeader = show == true
	actions.saveOverlay()
	overlay.invalidate()
	ribbon.refresh()
end

-- The overlay's frame shown, or only while the interface is unlocked or Alt is
-- held over the overlay.
function actions.setOverlayBorder(show)
	app.overlaySettings.showBorder = show == true
	actions.saveOverlay()
	overlay.applyBorder()
	ribbon.refresh()
end

-- "list" or "cards" (src/overlay.lua).
function actions.setOverlayLayout(layout)
	if app.overlaySettings.layout == layout then
		return
	end
	app.overlaySettings.layout = layout
	actions.saveOverlay()
	overlay.invalidate() -- rebuilt with the new layout (its header icon and menu too)
	ribbon.refresh() -- the plugin window's choice, when picked from the overlay
end

-- The smaller version of the layout, without buttons (src/overlay.lua).
function actions.setOverlayCompact(on)
	on = on == true
	if app.overlaySettings.compact == on then
		return
	end
	app.overlaySettings.compact = on
	actions.saveOverlay()
	overlay.invalidate()
	ribbon.refresh() -- the plugin window's checkbox, when set from the overlay
end

-- Size the overlay's width to its timers (the plugin window's "Auto-fit width"),
-- moved left if it would run off the screen.
function actions.fitOverlayWidth()
	local width = overlay.fitWidth()
	if not width then
		return
	end
	local settings = app.overlaySettings
	settings.width = width
	local layer = app.layer()
	local x = tonumber(settings.x)
	if layer and x and x + width > layer.width then
		settings.x = math.max(0, math.floor(layer.width - width))
	end
	actions.saveOverlay()
	overlay.invalidate()
end

-- The plugin window's dev-only "Reset all settings": every setting back to its
-- default, as a fresh install has them (nothing saved until the next change), to
-- test the defaults. Timers are kept. The settings table is refilled in place, so
-- the overlay and popups keep reading the same one.
function actions.resetSettings()
	-- Saves still pending (a slider's, or the overlay's after a resize) would write
	-- the settings back before anything has changed.
	sliderSaveIn = 0
	overlay.dropPendingSave()
	store.resetOverlay()
	local settings = app.overlaySettings
	for key in pairs(settings) do
		settings[key] = nil
	end
	for key, value in pairs(store.loadOverlay()) do
		settings[key] = value
	end
	overlay.invalidate()
	popup.rebuild() -- a popup that's up moves back to the default spot
	ribbon.remount() -- every control shows its default
end

-- Dev plugins: the plugin window's "Use PC clock" checkbox. From the next load (prl):
-- the time is read once, at load.
function actions.setDevPcClock(on)
	app.devPcClock = on == true
	store.setDevPcClock(app.devPcClock)
end

-- Dev plugins: the plugin window's "Chat access" checkbox. Granted while timers
-- wait for the time, the chat line goes out at the next refresh.
-- DORMANT (Nov 2026): plugin.json doesn't list `chatAccess` (optionalPermissions),
-- so a published plugin is never granted it and this never runs there; see
-- src/monitors/chat_clock.lua. Kept for when the PC's clock can't be used in
-- production (a Lua 5.5 client, a changed sandbox, moderation refusing it).
function actions.setDevChatAccess(on)
	app.devChatAccess = on == true
	store.setDevChatAccess(app.devChatAccess)
	chatClock.devSetAccess(app.devChatAccess)
	updateChatAllowed()
end

function actions.resetOverlayPosition()
	local d = store.OVERLAY_DEFAULTS
	app.overlaySettings.x, app.overlaySettings.y = d.x, d.y
	app.overlaySettings.width = d.width
	app.overlaySettings.height = nil -- by hand, start again from the timers' height
	app.overlaySettings.visible = true
	actions.saveOverlay()
	overlay.invalidate()
	ribbon.refresh()
end

------------------------------------------------------------------- finish ----

-- Timers that finished in the same tick (several at once is likely in the login
-- catch-up). Each distinct alarm plays once rather than stacking, and the popup is
-- built once with all their names.
function onFinished(list)
	-- By sound number, so several missing alarms' fallback plays once.
	local names, shown = {}, {}
	for _, timer in ipairs(list) do
		finishedSinceLoad[timer] = true
		local soundID = sound.alarmID(timer.sound) -- the fallback for a missing sound
		if soundID then
			playOnce(soundID)
		end
		if timer.repeatSound and soundID then
			soundRepeating[timer] = SOUND_EVERY
		end
		if timer.notify then
			-- Alt1 showed an OS notification; our popup is the in-game equivalent.
			names[#names + 1] = Timers.displayName(timer)
			shown[#shown + 1] = timer -- so a restart can take its line off
		end
	end
	-- The popup itself is silent, on purpose: unlike Alt1's OS notification, it
	-- doesn't play a sound. A timer that should make one has its own alarm; don't
	-- add a popup sound back.
	if #names > 0 then
		popup.show(names, shown)
	end
	persist()
	overlay.refresh()
	ribbon.refresh()
end

-- "Stop sound": a full cell's speaker button, or a click on a compact one, while
-- the alarm keeps playing.
function actions.stopSound(timer)
	stopSound(timer)
	overlay.refresh() -- the main button is restart or pause again
	ribbon.refresh()
end

-- The plugin window's "Stop sound": every timer's.
function actions.stopAllSounds()
	soundRepeating = {}
	overlay.refresh()
	ribbon.refresh()
end

-- The finish popup closed with its X: its timers' alarms stop.
function actions.dismissSounds(list)
	for _, timer in ipairs(list) do
		if timer then -- false for a line that isn't a timer's (the test popup)
			stopSound(timer)
		end
	end
	overlay.refresh()
	ribbon.refresh()
end

-- Per tick: play each alarm that's due again (5 s give or take a tick). A sound
-- already played this tick (for another timer, or a finish) isn't played again.
local function repeatSounds()
	for timer, left in pairs(soundRepeating) do
		left = left - DT
		if left <= 0 then
			left = SOUND_EVERY
			local soundID = sound.alarmID(timer.sound)
			if soundID then
				playOnce(soundID)
			end
		end
		soundRepeating[timer] = left -- an existing key: allowed while traversing
	end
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
	ribbon.refresh()
end

------------------------------------------------------------ lifecycle ----

-- Called by the client on disable or reload (`prl`). Defined before any UI is
-- built. Unsubscribes directly (not via pcall: that aborted the client on
-- self-reload, per UberMouse/rsplugins docs/api-concepts.md), saves, and
-- destroys everything this plugin created.
-- The client calls it on `prl` and when logging out, and it runs to the end (seen
-- in the client with the start and end lines dev plugins log, src/dev.lua).
function PluginShutdown()
	Event.Logic.Unsubscribe(LOGIC_SUB)
	Event.ContentLayerReady.Unsubscribe(LAYER_SUB)
	activity.stop() -- their own unsubscribes
	xp.stop()
	-- After the unsubscribes, and written so it can't fail: nothing may stop them.
	local running = 0
	for _, t in ipairs(timers) do
		if (tonumber(t.remaining) or 0) > 0 and t.paused ~= true then -- as Timers.isPaused
			running = running + 1
		end
	end
	dev.log(string.format("shutdown: start, %d timers (%d running), %.1f s since load", #timers, running,
		tickCount / LOGIC_HZ))
	if chatClock then -- nil if the load stopped with an error before it was made
		chatClock.shutdown()
	end
	persist()
	actions.saveOverlay()
	if confirmDialog then
		confirmDialog:Destroy()
		confirmDialog = nil
	end
	editor.destroy()
	ribbon.destroy()
	overlay.destroy()
	popup.destroy()
	buffBar.destroy()
	dev.log("shutdown: done (timers and the time saved)")
end

Event.ContentLayerReady.Subscribe(LAYER_SUB, ribbon.mount)


-- Count every timer down by `seconds`, firing finishes (together). `catchUp`: time
-- the clock says was missed, not ticked here (once the minute changes after a game
-- clock reading, or the chat line's exact time, or ticks missed later): the first
-- one only for the timers that owe it (owesCatchUp), and never for one that
-- restarts on something (`restartOn`), which counts from login (for activity, the
-- game's idle timer starts there), so it would only end it early. The callers
-- clear owesCatchUp once the time is exact (a minute change, or the chat line):
-- a game clock's first reading at load can catch up without being that.
local function countDown(seconds, catchUp)
	local finished = {}
	local owed = catchUp and owesCatchUp
	for _, t in ipairs(timers) do
		local counts = not catchUp or (not t.restartOn and (not owed or owed[t]))
		if counts and Timers.tick(t, seconds) then
			finished[#finished + 1] = t
		end
	end
	if #finished > 0 then
		onFinished(finished)
	end
end

-- Read the game clock and count down whatever it says we missed: the time away
-- on the first reading, missed ticks after that.
local lastMinute -- the last clock value read, to notice it changing
local lastRealMinute -- the same, leaving out failed reads (nil or 0)
local ticksSinceChange = 0 -- logic ticks since it last changed (or since load)

local function syncClock()
	local minute = clockMinute()
	if minute ~= lastMinute then
		lastMinute = minute
		ticksSinceChange = 0
	end
	-- A new minute, compared with the last real reading: a failed read (nil, or 0
	-- before it's sent) and the same minute back again aren't one, and nor is the
	-- first reading this load (with the time already known from the PC's clock, it
	-- only says now is somewhere in that minute: src/clock.lua observe).
	local real = (tonumber(minute) or 0) > 0
	local newMinute = real and lastRealMinute ~= nil and minute ~= lastRealMinute
	if real then
		lastRealMinute = minute
	end
	local behind, known = Clock.observe(clock, minute)
	if known then
		settle()
		return
	end
	if behind > 0 then
		countDown(behind, true)
	end
	if newMinute then
		-- The minute changed: now is its start (what was missed is counted down), so
		-- the time is as exact as it gets, and nothing more is owed.
		owesCatchUp = nil
	end
end

-- The exact time from the chat line (src/monitors/chat_clock.lua): catch up to it, and
-- return the line's text, a summary of what happened while away.
-- DORMANT (Nov 2026): plugin.json doesn't list `chatAccess` (optionalPermissions),
-- so a published plugin is never granted it and this never runs there; see
-- src/monitors/chat_clock.lua. Kept for when the PC's clock can't be used in
-- production (a Lua 5.5 client, a changed sandbox, moderation refusing it).
local function onChatTime(seconds)
	local behind, known = Clock.observeSeconds(clock, seconds)
	if known then
		settle()
	else
		if behind > 0 then
			countDown(behind, true)
		end
		owesCatchUp = nil -- the exact time: nothing more is owed
		persist()
		overlay.refresh()
	end
	-- Away: from the save to the load (the line may come later, once chat access
	-- is allowed). The timers that were running then and still are in the list, not
	-- restarted since.
	local away = clock.saved and math.max(0, seconds - tickCount * DT - clock.saved) or 0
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

chatClock = ChatClock.create(onChatTime)

-- The time at load from the PC's clock (src/monitors/system_clock.lua: Lua's
-- os.time() if the sandbox has it, else math.randomseed()), if it can be trusted (Clock.plausibleNow): then the timers
-- settle at once, to the second, without the game clock or chat access. Read once
-- (each read reseeds math.random). Otherwise, the game clock and the chat line as
-- before.
-- The game clock's reading is what can tell a PC clock that's wrong (Clock.plausibleNow),
-- so while it isn't sent yet (nil or 0) the read waits for it, up to
-- FAST_CLOCK_TICKS (the Logic handler calls this again while `pcPending`), and
-- then goes ahead unchecked against it.
-- Seen in the client (a dev plugin with temporary logging, Nov 2026): loaded at
-- client start, the game clock was already sent and nothing waited. The wait
-- stays as a guard: it costs nothing when the clock is there.
-- ponytail: a load where the game clock isn't sent yet isn't seen in the client.
local pcPending = false
-- The PC's time was refused for being before the last save: the save may be the
-- one that's ahead (a PC clock that was ahead, since corrected), so a game clock
-- reading before the save may be live, not hidden (updateTimeStatus).
local pcBeforeSave = false
local function readSystemTime()
	if dev.isDevPlugin() and not app.devPcClock then
		dev.log("PC clock not used: \"Use PC clock\" is off (plugin window, Dev)")
		return
	end
	local minute = clockMinute()
	pcPending = (tonumber(minute) or 0) <= 0 and tickCount < FAST_CLOCK_TICKS
	if pcPending then
		return
	end
	local seconds, why = systemClock.read()
	local ok, note = Clock.plausibleNow(seconds, clock.saved, minute)
	if not seconds or not ok then
		dev.log("PC clock not used: " .. tostring(why or note))
		-- Plausible but for the save (checked without it), and before it.
		pcBeforeSave = Clock.plausibleNow(seconds, nil, minute) and clock.saved ~= nil
			and seconds < clock.saved - Clock.PC_TOLERANCE
		return
	end
	app.usesSystemTime = true
	local _, known = Clock.observeSeconds(clock, seconds)
	if known then
		settle()
	end
end

-- Once a load, and only when something was running and there's a saved time: at
-- load, or later while timers still wait for the time, as soon as chat access is
-- granted (checked with the refresh). Not once the time is known: the summary is
-- about the time away. Never when the PC's clock gave the time (readSystemTime):
-- then the line would be only the summary, not worth a line in chat.
-- Seen in the client (Nov 2026) with the dev plugin's "Chat access" checkbox: the
-- line goes out and the timers settle. ponytail: granting it in the Plugin Hub
-- (a published plugin) mid-session, without a reload, isn't seen yet.
-- DORMANT (Nov 2026): plugin.json doesn't list `chatAccess` (optionalPermissions),
-- so a published plugin is never granted it and this never runs there; see
-- src/monitors/chat_clock.lua. Kept for when the PC's clock can't be used in
-- production (a Lua 5.5 client, a changed sandbox, moderation refusing it).
local chatAskedAt = 0 -- the tick the chat line was posted
local function requestChatTime()
	if #runningAtLoad > 0 and clock.saved and not app.usesSystemTime and not pcPending and chatClock.request() then
		chatAskedAt = tickCount
	end
end

-- The overlay's notice while any timer waits for the time (not once all that waited
-- were restarted or deleted): "checking" for the first
-- second (the game clock is read every tick), or while the chat line is on its way
-- (a few seconds at most); then "unknown" ("noChat" while chat access isn't
-- granted, to suggest it), until the game clock or a chat line gives it.
-- Seen in the client: settled at login from the game clock alone and from chat
-- alone; "unknown" with neither, settling as soon as the clock is shown.
-- With the PC's time refused for being before the save (pcBeforeSave), a game
-- clock reading before the save may be live (the save ahead): "checking" until its
-- minute could have changed, as for the save's own minute, not "show the clock".
local function updateTimeStatus()
	local status
	if not Clock.known(clock) and Timers.anyWaiting(timers) then
		local checking = (tickCount <= FAST_CLOCK_TICKS and not clock.hidden)
			or ((clock.confirming or pcBeforeSave) and tickCount <= CONFIRM_TICKS)
			or (chatClock.pending() and tickCount <= chatAskedAt + CHAT_WAIT_TICKS)
		-- "noChat" suggests allowing chat: only while plugin.json offers it (DORMANT).
		status = checking and "checking" or (chatAllowed or not ChatClock.OFFERED) and "unknown" or "noChat"
	end
	if status ~= app.timeStatus then
		app.timeStatus = status
		overlay.invalidate()
	end
end

Event.Logic.Subscribe(LOGIC_SUB, function()
	-- First: everything this handler does is one tick (playOnce counts on it).
	tickCount = tickCount + 1
	runDeferred()
	Clock.advance(clock, DT)
	countDown(DT)
	ticksSinceChange = ticksSinceChange + 1
	local refreshDue = tickCount % REFRESH_TICKS == 0
	-- Every tick until the first reading lands (so stale times never show), for at
	-- most a second; then, and after it lands, with the refresh.
	if refreshDue then
		updateChatAllowed()
	end
	if refreshDue or (not clock.wall and tickCount <= FAST_CLOCK_TICKS) then
		if pcPending then
			readSystemTime() -- before the game clock's first reading: checked against it
		end
		syncClock()
		-- Warn while the game clock looks hidden, unless the PC's clock or chat gives
		-- the time at login instead; clear as soon as it changes again.
		local stale = ticksSinceChange > CLOCK_STALE_TICKS and not app.usesSystemTime and not chatAllowed
		if stale ~= app.clockStale then
			app.clockStale = stale
			overlay.invalidate()
		end
	end
	updateTimeStatus()
	-- The layer may not exist yet at load (e.g. still in the lobby): build once it does.
	if app.overlaySettings.visible and not overlay.isBuilt() and refreshDue and app.layer() then
		overlay.invalidate()
	end
	if sliderSaveIn > 0 then
		sliderSaveIn = sliderSaveIn - 1
		if sliderSaveIn == 0 then
			actions.saveOverlay()
		end
	end
	overlay.onTick(refreshDue)
	ribbon.onTick()
	popup.onTick(DT)
	repeatSounds()
	buffBar.onTick(tickCount)
	-- Activity (or an XP gain) restarts the timers that restart on it; one that had
	-- finished shows at once (and leaves the popup), the others at the next
	-- refresh. Not saved: they start over at load.
	for trigger, source in pairs(restartSources) do
		if source.take() then
			local wereDone = Timers.restartAllOn(timers, trigger)
			if #wereDone > 0 then
				for _, t in ipairs(wereDone) do
					stopSound(t)
				end
				popup.remove(wereDone)
				overlay.refresh()
				ribbon.refresh()
			end
		end
	end
	if refreshDue then
		ribbon.refresh()
		buffBar.sync()
		listenForRestarts()
		if not Clock.known(clock) and Timers.anyWaiting(timers) then
			requestChatTime() -- chat access may have been granted since (once a load)
		end
	end
	-- No saves on a timer here: a running timer is saved by its end time, which
	-- doesn't change while it runs. Every change (and PluginShutdown) saves.
end)

readSystemTime() -- the primary source: the time at once, before the overlay first draws
syncClock() -- and the game clock (the time from it, if the PC's clock couldn't be used)
chatClock.devSetAccess(app.devChatAccess)
updateChatAllowed()
requestChatTime()
updateTimeStatus()
overlay.build()
dev.log(string.format("loaded: %d timers", #timers))
listenForRestarts()
