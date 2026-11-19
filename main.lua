-- main.lua — Persistent Timers plugin entry point.
--
-- Boots the always-visible overlay and the management panel, and drives the
-- 50 Hz Event.Logic tick loop that decrements every timer, fires finish events
-- (sound + row flash), and persists state to PersistentDB so that timers
-- survive a client relog or close (on every user action, on shutdown, and
-- every 30 s while a timer is running as a crash fallback).
--
-- Layout:
--   * src/timers.lua           – pure timer model (create/tick/pause/resume/
--                               restart, countdown formatting, load/save).
--   * src/management_panel.lua – add/edit/delete UI, extracted to keep this
--                               file focused on wiring + the tick loop.
--   * src/timer_ui.lua         – always-visible overlay rows, refresh, the done
--                               style and finish-flash decay.
--   * src/sound.lua            – alarm-sound catalog, label/key resolution, and
--                               the audio.Play wrapper; keyed by filename
--                               without extension in the SOUNDS table.
--   * resources/*.ogg          – bundled alarm sounds.
--
-- Model divergence from Alt1Timers (see src/timers.lua header):
--   * Alt1 stored wall-clock epoch ms; the sandbox has no `os` clock, so we
--     store a frozen `remaining` (seconds) and decrement per logic tick.
--   * Alt1's web-only features (OS title-bar text, cursor tooltip) have no RS3
--     equivalent. `notify` becomes a visual flash on the timer row (finished
--     rows also keep a "done" colour); `sound` is an RS3 audio-resource key.
--
-- ponytail: Event.Logic at 50 Hz is good enough for a countdown. If drift
-- over very long timers matters, switch to Event.Draw's timeDeltaSecs.

local Timers = require("src/timers")
local ManagementPanel = require("src/management_panel")
local sound = require("src/sound")
local TimerUi = require("src/timer_ui")

local LOGIC_HZ = 50
local DT = 1 / LOGIC_HZ
local REFRESH_TICKS = 25 -- 500 ms, matching Alt1's update cadence
local PERSIST_TICKS = 30 * LOGIC_HZ -- crash fallback save while a timer runs
local MAX_MINUTES = 1440 -- 24h slider ceiling; a longer timer's edit locks the slider
local FLASH_TICKS = 3 * LOGIC_HZ -- 3 s of finish-flash highlight, decayed per tick

local timers = Timers.load()

-- Shared state. `manageState` is handed to the management-panel module so its
-- closures and main.lua's closures all mutate the same table by reference.
-- `overlay` lives here so buildManagePanel (in the child module) reads the
-- resolved layer without needing a separate call-time parameter.
---@class ManageState
---@field manage ui.Panel?
---@field manageOpen boolean
---@field form table
---@field editing any
---@field overlay ui.ComponentCollection?
---@type ManageState
local manageState = { manage = nil, manageOpen = false, form = {}, editing = nil, overlay = nil }

---@class Timer
---@field name string
---@field length integer
---@field remaining number
---@field paused boolean
---@field notify boolean
---@field sound string

-- persist() and the overlay/panel modules below are interdependent, so they're
-- defined in dependency order rather than forward-declared.
local function persist()
	Timers.save(timers)
end

-- Cross-module late binding: the overlay (src/timer_ui.lua) and the management
-- panel (src/management_panel.lua) are mutually dependent — the overlay's edit
-- button needs the panel's openEditForm, the panel needs the overlay's refreshUI.
-- A shared `callbacks` table breaks the cycle: the overlay reads
-- callbacks.openEditForm at click time, by which point main has wired it.
local callbacks = {}

-- The always-visible overlay (rows, refresh, finish-flash) lives in
-- src/timer_ui.lua. It reads the shared manageState so it sees the layer
-- resolved by build().
local timerUi = TimerUi.create({
	state       = manageState,
	timers      = timers,
	persist     = persist,
	Timers      = Timers,
	FLASH_TICKS = FLASH_TICKS,
	callbacks   = callbacks,
})
local refreshUI = timerUi.refreshUI

--------------------------------------------------------------- finish --------

-- ponytail: the RS3 plugin API exposes no chat-send / OS-notification call
-- (the ChatMessage event is receive-only), so "notify" is a visual row flash.
local function onFinished(timer)
	if timer.notify then
		timerUi.flashFinished(timer)
	end
	sound.playSound(timer)
	persist() -- save the finished state now rather than at the next 30 s save
end

--------------------------------------------------------------- manage panel ---

-- The management panel (add/edit/delete UI) lives in src/management_panel.lua.
-- Pass `manageState` as the shared reference; the module reads
-- `state.overlay` so it sees the layer resolved by build().
local mgmt = ManagementPanel.create({
	timers            = timers,
	persist           = persist,
	refreshUI         = refreshUI,
	SOUND_LABELS      = sound.SOUND_LABELS,
	MAX_MINUTES       = MAX_MINUTES,
	Timers            = Timers,
	DEFAULT_SOUND     = Timers.DEFAULT_SOUND, -- default combo key ("" == None)
	soundKeyForLabel  = sound.soundKeyForLabel,
	soundLabelForKey  = sound.soundLabelForKey,
	defaultComboIndex = sound.defaultComboIndex,
	state             = manageState,
})

-- Wire the cross-module callback (overlay's edit button -> openEditForm), and
-- the panel builders build() depends on.
local buildManagePanel = mgmt.buildManagePanel
local openManagePanel  = mgmt.openManagePanel
callbacks.openEditForm = mgmt.openEditForm

--------------------------------------------------------------- build + tick --

local LOGIC_SUB = "persistenttimers"
local manageBtn ---@type ui.Button?

-- Called by the client when the plugin is disabled or reloaded (`prl`). Defined
-- before build() so a build error can't leave UI behind without a shutdown.
-- Unsubscribe directly (not via pcall: that aborted the client on self-reload,
-- per UberMouse/rsplugins docs/api-concepts.md), save, and destroy everything we
-- put on the shared plugin build layer so a reload doesn't stack duplicates.
function PluginShutdown()
	Event.Logic.Unsubscribe(LOGIC_SUB)
	persist()
	timerUi.destroyAll()
	if manageState.manage then
		manageState.manage:Destroy()
		manageState.manage = nil
	end
	if manageBtn then
		manageBtn:Destroy()
		manageBtn = nil
	end
end

local function build()
	local overlay = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__PLUGIN_BUILD_LAYER_TOP)
	if not overlay then
		return -- layer unavailable in this context; nothing to draw
	end
	-- ponytail: the plugin build layer is a component collection at runtime; cast
	-- so the narrowed type flows into the field and the .new() parent param.
	---@cast overlay ui.ComponentCollection
	manageState.overlay = overlay

	manageBtn = ui.Button.new(overlay)
	manageBtn.clickthrough = false
	manageBtn.stylesheetID = id.StyleSheet.BUTTON_DEFAULT
	manageBtn.label = "+ Manage"
	manageBtn:SetPos(0, 0)
	manageBtn:SetSize(90, 24)
	manageBtn:Subscribe(ui.Hook.ONCLICK, "persistenttimers_toggle", function()
		if manageState.manageOpen then
			manageState.manageOpen = false
			manageState.editing = nil
		else
			openManagePanel()
		end
		refreshUI()
	end)

	-- overlay is now resolved in manageState; the module sees it through state
	buildManagePanel()
	refreshUI()
end

local tickCount = 0
Event.Logic.Subscribe(LOGIC_SUB, function()
	for _, t in ipairs(timers) do
		if Timers.tick(t, DT) then
			onFinished(t)
		end
	end
	tickCount = tickCount + 1
	-- decays finish flashes every tick; redraws on demand or every 500 ms
	timerUi.onTick(tickCount % REFRESH_TICKS == 0)
	-- User actions and PluginShutdown already save; this only bounds what a
	-- crash can lose, and skips the write when nothing is counting down.
	if tickCount % PERSIST_TICKS == 0 and Timers.anyRunning(timers) then
		persist()
	end
end)

build()