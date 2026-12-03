-- src/settings_actions.lua — The actions that change the settings (app.settings,
-- src/settings.lua's rules): the plugin window's controls, and the overlay's own
-- (hide, layout, its size, and place). Each saves the settings and brings the overlay,
-- the popup, and the plugin window in line. The timers' actions are in
-- src/timer_actions.lua.

local Timers = require("src/timers") -- cleanColour
local Settings = require("src/settings")
local Colour = require("src/ui/colour")
local store = require("src/store")
local sound = require("src/sound/controller") -- how alarms play (the Audio choice)

local M = {}

-- The plugin window's sliders apply as they move, and are saved once the slider has
-- been still for this many Event.Logic ticks (half a second), not on every step of
-- a drag.
local SLIDER_SAVE_TICKS = 25

-- The default bar colours' settings, and their built-in values (stored as none).
local DEFAULT_COLOURS = { defaultFillColour = Colour.DEFAULT_FILL, defaultDoneColour = Colour.DEFAULT_DONE }

-- Adds the settings' actions to app.actions. `ui`: { overlay, pluginWindow, popup },
-- what they bring in line.
-- app fields used: settings (read at each call), actions, layer() -> the plugin
-- layer (Auto-fit width keeps the overlay on it)
-- Returns { onTick() }: per Event.Logic tick, for a slider's pending save.
function M.create(app, ui)
	local actions = app.actions
	local overlay, pluginWindow, popup = ui.overlay, ui.pluginWindow, ui.popup
	local sliderSaveIn = 0 -- ticks until a slider's change is saved (0: none pending)
	local previewOnSave = false -- the custom volume slider moved: preview it once it's still

	function actions.saveSettings()
		store.saveSettings(app.settings)
	end

	-- Change one overlay setting: save it, rebuild the overlay (or call `apply`, for
	-- what it can change in place), and bring the plugin window's control in line
	-- (for a change made from the overlay). Does nothing if it's unchanged.
	local function setOverlay(key, value, apply)
		if app.settings[key] == value then
			return
		end
		app.settings[key] = value
		actions.saveSettings()
		if apply then
			apply()
		else
			overlay.invalidate()
		end
		pluginWindow.refresh()
	end

	------------------------------------------------------------- overlay ----

	function actions.setOverlayVisible(visible)
		setOverlay("overlayVisible", visible)
	end

	function actions.setOverlayHeader(show)
		setOverlay("overlayHeader", show == true)
	end

	-- The overlay's frame shown, or only while the interface is unlocked or Alt is
	-- held over the overlay.
	function actions.setOverlayBorder(show)
		setOverlay("overlayBorder", show == true, overlay.applyBorder)
	end

	-- "list" or "cards" (src/ui/overlay/layout.lua); rebuilt with it (its header icon
	-- and menu too).
	function actions.setOverlayLayout(layout)
		setOverlay("overlayLayout", layout)
	end

	-- The smaller version of the layout, without buttons (src/ui/overlay/layout.lua).
	function actions.setOverlayCompact(on)
		setOverlay("overlayCompact", on == true)
	end

	-- The overlay's height set by hand (its top and bottom edges), or fitted to its timers.
	function actions.setOverlayManualHeight(on)
		app.settings.overlayManualHeight = on == true
		-- Either way, forget the saved height: switched on, it starts from the height
		-- the overlay has now (fixed at the rebuild), not one left from an earlier time.
		app.settings.overlayHeight = nil
		actions.saveSettings()
		overlay.invalidate()
		pluginWindow.refresh()
	end

	-- The overlay's background opacity, in percent (the plugin window's slider).
	function actions.setOverlayOpacity(percent)
		local opacity = Settings.opacity(percent)
		if not opacity or opacity == app.settings.overlayOpacity then
			return
		end
		app.settings.overlayOpacity = opacity
		overlay.setOpacity()
		sliderSaveIn = SLIDER_SAVE_TICKS
	end

	-- The list's columns (the plugin window's slider).
	function actions.setOverlayColumns(columns)
		local n = Settings.columns(columns)
		if not n or n == app.settings.overlayColumns then
			return
		end
		app.settings.overlayColumns = n
		if app.settings.overlayLayout == "list" then
			overlay.invalidate() -- rebuilt for the new number of columns
		end
		sliderSaveIn = SLIDER_SAVE_TICKS
	end

	-- Size the overlay's width to its timers (the plugin window's "Auto-fit width"),
	-- moved left if it would run off the screen.
	function actions.fitOverlayWidth()
		local width = overlay.fitWidth()
		if not width then
			return
		end
		app.settings.overlayWidth = width
		local layer = app.layer()
		local x = tonumber(app.settings.overlayX)
		if layer and x and x + width > layer.width then
			app.settings.overlayX = math.max(0, math.floor(layer.width - width))
		end
		actions.saveSettings()
		overlay.invalidate()
	end

	function actions.resetOverlayPosition()
		local d = Settings.DEFAULTS
		app.settings.overlayX, app.settings.overlayY = d.overlayX, d.overlayY
		app.settings.overlayWidth = d.overlayWidth
		app.settings.overlayHeight = nil -- by hand, start again from the timers' height
		app.settings.overlayVisible = true
		actions.saveSettings()
		overlay.invalidate()
		pluginWindow.refresh()
	end

	-------------------------------------------------------- popup, audio ----

	-- How long the popup stays, in whole seconds (0 = until closed). Returns false,
	-- changing nothing, for anything else (blank, negative, fractional).
	function actions.setPopupSeconds(value)
		local seconds = Settings.popupSeconds(value)
		if not seconds then
			return false
		end
		app.settings.popupSeconds = seconds
		actions.saveSettings()
		return true
	end

	-- Show a sample finish popup, so it can be dragged into place.
	function actions.showTestPopup()
		popup.show("Test: drag the title bar to move it")
	end

	function actions.resetPopupPosition()
		app.settings.popupX, app.settings.popupY = nil, nil
		actions.saveSettings()
		popup.rebuild() -- a popup that's up moves there, keeping its names
	end

	-- How alarms and previews play: "game", "full", or "custom" (Settings.ALARM_VOLUMES;
	-- src/sound/controller.lua). Previewed, so the level can be heard.
	function actions.setAlarmVolume(mode)
		if Settings.ALARM_VOLUMES[mode] and app.settings.alarmVolume ~= mode then
			app.settings.alarmVolume = mode
			sound.setAudio(app.settings)
			actions.saveSettings()
			previewOnSave = false -- this preview stands for a slider's still to come
			sound.previewAudio()
		end
		pluginWindow.refresh() -- the three choices show it (one picked, the others cleared)
	end

	-- The custom volume, in percent (the plugin window's slider): applied as it moves,
	-- saved and previewed once it stops.
	function actions.setCustomVolume(percent)
		local volume = Settings.customVolume(percent)
		if not volume or volume == app.settings.customVolume then
			return
		end
		app.settings.customVolume = volume
		sound.setAudio(app.settings, true) -- the level saved once it stops (onTick)
		sliderSaveIn = SLIDER_SAVE_TICKS
		previewOnSave = true
	end

	-- How often "Repeat sound until dismissed" plays the alarm again, in seconds (the
	-- plugin window's slider): applied as it moves (from each alarm's next play, or
	-- sooner, src/sound/controller.lua), saved once it stops.
	function actions.setRepeatSoundSeconds(seconds)
		local every = Settings.repeatSoundSeconds(seconds)
		if not every or every == app.settings.repeatSoundSeconds then
			return
		end
		app.settings.repeatSoundSeconds = every
		sliderSaveIn = SLIDER_SAVE_TICKS
	end

	-- The bar colours of timers without their own ("RRGGBB"; nil for the built-in
	-- default), keyed "defaultFillColour" (running) and "defaultDoneColour"
	-- (finished); a key left out is unchanged. One save and one rebuild for both.
	function actions.setDefaultColours(colours)
		local changed = false
		for which, builtIn in pairs(DEFAULT_COLOURS) do
			if colours[which] ~= nil then
				local hex = Timers.cleanColour(colours[which])
				if hex == builtIn then
					hex = nil
				end
				if app.settings[which] ~= hex then
					app.settings[which] = hex
					changed = true
				end
			end
		end
		if changed then
			actions.saveSettings()
			overlay.invalidate() -- the bars' colours (buff bar entries follow at the next sync)
			pluginWindow.refresh()
		end
	end

	------------------------------------------------------------------ dev ----

	-- The plugin window's dev-only "Reset all settings": every setting back to its
	-- default, as on a fresh install (nothing saved until the next change). Timers
	-- are kept.
	function actions.resetSettings()
		-- Saves still pending (a slider's, or the overlay's after a resize) would write
		-- the settings back before anything has changed.
		sliderSaveIn = 0
		previewOnSave = false
		overlay.dropPendingSave()
		store.resetSettings()
		-- Refilled in place, so the overlay and popups keep reading the same table.
		for key in pairs(app.settings) do
			app.settings[key] = nil
		end
		for key, value in pairs(store.loadSettings()) do
			app.settings[key] = value
		end
		sound.setAudio(app.settings)
		overlay.invalidate()
		popup.rebuild() -- a popup that's up moves back to the default spot
		pluginWindow.remount() -- every control shows its default
	end

	return {
		-- Per Event.Logic tick: save a slider's change once it has been still a moment.
		onTick = function()
			if sliderSaveIn > 0 then
				sliderSaveIn = sliderSaveIn - 1
				if sliderSaveIn == 0 then
					actions.saveSettings()
					if previewOnSave then
						previewOnSave = false
						sound.setAudio(app.settings) -- saves the level it stopped at
						sound.previewAudio()
					end
				end
			end
		end,
	}
end

return M
