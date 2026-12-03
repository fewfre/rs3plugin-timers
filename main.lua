-- main.lua — Persistent Timers plugin entry point.
--
-- Wires the modules together (DEVELOPMENT.md, "Layout"; every change to a timer
-- goes through src/timer_actions.lua, to the settings through
-- src/settings_actions.lua), and runs the 50 Hz Event.Logic loop that counts timers
-- down and fires their finishes (alarm, popup).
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
local TimerActions = require("src/timer_actions")
local sound = require("src/sound/controller")
local Overlay = require("src/ui/overlay/overlay")
local Editor = require("src/ui/editor")
local PluginWindow = require("src/ui/plugin_window")
local Popup = require("src/ui/popup")
local Stopwatch = require("src/ui/stopwatch")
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

-- Event.Logic ticks since load: what the finished-timer pulse (src/ui/colour.lua) and
-- the overlay's countdown beat follow.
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

-- "Repeat sound until dismissed": whether a timer's alarm is repeating (a compact
-- cell's tooltip says so).
app.isSoundRepeating = sound.isRepeating
-- What dismissing takes away: a repeated sound, or a repeating timer's (or alarm's)
-- ALARM, pulse, and buff bar entry (Timers.isAlerting; not while it waits for the
-- time, when it shows WAITING). The overlay's and the plugin window's speaker
-- buttons show while there's something to dismiss.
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
local stopwatches = Stopwatch.create(app) -- opens the saved ones once there's a plugin layer
local buffBar = BuffBar.create(app)
local settingsActions = SettingsActions.create(app, { overlay = overlay, pluginWindow = pluginWindow, popup = popup })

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

-- Place an alarm at its next time (Timers.align), from `wall`: never ahead of the
-- real time, so it errs late, by what owesCatchUp takes off (as for the timers
-- settled from a save); with the time unknown, it waits until it's known.
local function placeAlarm(t)
	Timers.align(t, clock.wall)
	if owesCatchUp and clock.wall then
		owesCatchUp[t] = true
	end
end

------------------------------------------------------------------ actions ----

-- The timers' actions (src/timer_actions.lua).
local timerActions = TimerActions.create(app, {
	overlay = overlay,
	pluginWindow = pluginWindow,
	popup = popup,
	editor = editor,
}, {
	persist = persist,
	placeAlarm = placeAlarm,
	-- A round counted on real ticks (a restart, or Repeat turned on for a finished
	-- one): it owes no catch-up.
	freshRound = function(t)
		if owesCatchUp then
			owesCatchUp[t] = nil
		end
	end,
	restartedSinceLoad = restartedSinceLoad,
	finishedSinceLoad = finishedSinceLoad,
	listenLater = function()
		listenDue = true
	end,
})
local onFinished, dismiss = timerActions.onFinished, timerActions.dismiss
local actions = app.actions

-- The plugin window's "Open stopwatch" button: one more, in its own window, at zero
-- (dev plugins' Dev section passes `startCs`, centiseconds, to start it later).
function actions.openStopwatch(startCs)
	stopwatches.open(startCs)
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
	-- For the log line: written so it can't fail, so nothing stops the saves below.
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
	guard.run("the confirm dialog", timerActions.destroy)
	guard.run("the editor", editor.destroy)
	guard.run("the plugin window", pluginWindow.destroy)
	guard.run("the overlay", overlay.destroy)
	guard.run("the finish popup", popup.destroy)
	guard.run("the stopwatches", stopwatches.destroy)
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
		if Timers.indexOf(timers, t) and not restartedSinceLoad[t] then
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
	guard.run("the stopwatches", stopwatches.onTick, DT)
	guard.run("repeating alarms", sound.repeatDue, tickCount, DT, app.settings.repeatSoundSeconds)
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
