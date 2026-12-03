-- src/ui/plugin_window.lua — The client's plugin window (opened from the ribbon icon).
--
-- "hasRibbonIcon": true gives the plugin a ribbon icon; clicking it opens the
-- client's Plugins window and fires Event.ContentLayerReady with the layer to
-- fill. Following PrettyUI's ContentLayer pattern, a SimpleView is mounted on
-- event.component (destroying the previous one on each remount). It is the
-- way back to a hidden overlay, and a second place to add timers.

local Timers = require("src/timers")
local Layout = require("src/ui/overlay/layout") -- the layout choices and their tooltips
local Settings = require("src/settings") -- the sliders' ranges and steps, and the default columns
local textfit = require("src/ui/common/textfit") -- to size the columns label
local InfoIcon = require("src/ui/common/info_icon") -- info icons after controls, and their sprite and size
local Colour = require("src/ui/colour") -- the default bar colours, and picker values
local Interface = require("src/ui/common/interface") -- whether the window is still loaded
local dev = require("src/dev") -- the dev-only reset button
local Hint = require("src/ui/common/hint") -- descriptions under the controls

local M = {}

local FANCY_BUTTON_ROW = 27 -- a PrettyUI FancyButton's height
local MORE_BUTTON = 24 -- the square button after "Add timer" (a SimpleButton's height)
local STOP_SIZE = 20 -- the title line's speaker, as the overlay's buttons
local BULK_SIZE = 20 -- the bulk actions' icons, as the overlay's buttons
-- The game's small drop-down caret, 10 x 8 (seen in the client's cache).
local CARET_SPRITE = id.Sprite.AIF_DROP_DOWN_ARROW

-- Point `button`'s caret up when `up` (a PrettyUI SimpleButton made with the caret
-- as its icon): its icon sprite, `content` (PrettyUI 1.3.x and 1.4.0 internals),
-- drawn mirrored. Without it the caret just points down.
-- ponytail: isFlippedVertical on the icon is unverified in the client.
local function flipCaret(button, up)
	local icon = button and button.content
	if icon then
		pcall(function()
			icon.isFlippedVertical = up
		end)
	end
end

-- The Audio section's choices (Settings.ALARM_VOLUMES; src/sound/controller.lua),
-- each on its own row with an info icon saying what it does, pros and cons.
local AUDIO_CHOICES = {
	{ key = "game", label = "Game volume",
		tip = "The default. Alarms play like the game's own sound effects: its Sound Effects volume"
			.. " sets how loud they are, and muting the game silences them." },
	{ key = "full", label = "Full volume",
		tip = "Alarms play at the game's master volume, ignoring its Sound Effects volume and mute:"
			.. " as loud as they get, even with the game muted. No volume control of its own." },
	{ key = "custom", label = "Custom volume",
		tip = "Alarms play at the volume set below, ignoring the game's Sound Effects volume and"
			.. " mute. Even at 100% they're a little quieter than Full volume.<br><br>To do this, the plugin uses"
			.. " the game's login screen music volume while it runs (only the login screen plays that"
			.. " music). Your own setting is put back when you log out, close the game, or pick another"
			.. " choice." },
}

-- app fields used:
--   timers, settings, anyNeedsDismiss(), defer(fn), overlayShown() (Auto-fit
--   width needs the overlay built), layer() -> the plugin layer (the colour
--   pickers' windows)
--   usesSystemTime (the time came from the PC's clock at load), chatOffered
--   (plugin.json offers chat access), devChatAccess, and devPcClock (dev plugins)
--   actions: openEditor(nil), addLogoutTimer(), addXpTimer(), addResetAlarm(kind), openStopwatch(startCs),
--            stopAllSounds(),
--            restartFinished(), confirmDeleteFinished(), pauseAll(), resumeAll(), and the
--            settings' (src/settings_actions.lua): setOverlayVisible, setOverlayHeader,
--            setOverlayBorder, setOverlayManualHeight, setOverlayLayout, setOverlayCompact,
--            setOverlayColumns, setOverlayOpacity, fitOverlayWidth, resetOverlayPosition,
--            setAlarmVolume, setCustomVolume, setRepeatSoundSeconds, setPopupSeconds,
--            showTestPopup, resetPopupPosition, setDefaultColours, resetSettings;
--            setDevChatAccess, setDevPcClock (main.lua)
function M.create(app)
	local actions = app.actions

	local view ---@type PrettyUI.SimpleView?
	local summary ---@type ui.Text?
	local overlayToggle ---@type PrettyUI.CheckboxButton?
	local headerToggle ---@type PrettyUI.CheckboxButton?
	local heightToggle ---@type PrettyUI.CheckboxButton?
	local borderToggle ---@type PrettyUI.CheckboxButton?
	local layoutRadio ---@type PrettyUI.RadioButton?
	local compactToggle ---@type PrettyUI.CheckboxButton?
	local audioRadios = {} ---@type table<string, PrettyUI.RadioButton> the Audio choices, by key
	local customVolumeText ---@type ui.Text?
	local customVolumeSlider ---@type PrettyUI.Slider?
	local customVolumeDisabled -- whether customVolumeSlider was last disabled (it's for "Custom volume")
	local repeatSoundText ---@type ui.Text?
	local repeatSoundSlider ---@type PrettyUI.Slider?
	local opacityText ---@type ui.Text?
	local opacitySlider ---@type PrettyUI.Slider?
	local columnText ---@type ui.Text?
	local columnSlider ---@type PrettyUI.Slider?
	local columnDisabled -- whether columnSlider was last disabled (it only applies to the list)
	local fitButton ---@type PrettyUI.SimpleButton?
	local fitDisabled -- whether fitButton was last disabled (it needs the overlay shown)
	local columnIcon ---@type ui.Sprite? the info icon after columnText's text (goes with the view)
	local columnTip ---@type PrettyUI.Tooltip? on columnIcon; destroyed with the window
	local fitIcon ---@type PrettyUI.Sprite? the info icon after fitButton: what it does, or why it's greyed out
	local colourPickers = {} ---@type PrettyUI.ColourPicker[] the default colours' pickers
	local viewInterfaceID -- the plugin window's interface, read at mount while it was loaded
	local viewParent ---@type ui.Component? the layer it was mounted on, to mount it again
	local remount -- forward: the caret button after "Add timer" rebuilds the window
	local moreOpen = false -- the caret button after "Add timer" has the other timer kinds showing
	local stopBtn ---@type PrettyUI.SpriteButton? the title line's speaker, shown while a sound repeats
	local bulkButtons = {} -- { button, disabled, applies } per bulk action (syncBulk)

	local function opacityLabel()
		return "Background opacity: " .. tostring(app.settings.overlayOpacity) .. "%"
	end

	local function customVolumeLabel()
		return "Custom volume: " .. tostring(app.settings.customVolume) .. "%"
	end

	local function repeatSoundLabel()
		return "Repeat sound every: " .. tostring(app.settings.repeatSoundSeconds) .. " seconds"
	end

	-- The Audio choices: only the picked one selected (each row is its own radio
	-- group, so it can carry its icon); the custom volume slider greyed out unless
	-- it's "Custom volume", and at the setting's value.
	local function syncAudio()
		local mode = app.settings.alarmVolume
		for key, radio in pairs(audioRadios) do
			local want = key == mode and key or nil
			if radio:GetSelectedValue() ~= want then
				radio:SetSelectedValue(want, false) -- no onChange
			end
		end
		if not customVolumeSlider then
			return
		end
		local disabled = mode ~= "custom"
		if customVolumeDisabled ~= disabled then
			customVolumeSlider:SetDisabled(disabled)
			customVolumeDisabled = disabled
		end
		if customVolumeSlider:GetValue() ~= app.settings.customVolume then
			customVolumeSlider:SetValue(app.settings.customVolume, false) -- no onChange
			if customVolumeText then
				customVolumeText.content = customVolumeLabel()
			end
		end
	end

	-- The list's columns as set (the slider's value).
	local function columnsSetting()
		return Settings.columns(app.settings.overlayColumns) or Settings.DEFAULTS.overlayColumns
	end
	local function columnLabel()
		return "Max columns: " .. tostring(columnsSetting())
	end
	-- Greyed out unless the list is the layout.
	local function syncColumnSlider()
		local disabled = app.settings.overlayLayout ~= "list"
		if columnSlider and columnDisabled ~= disabled then
			columnSlider:SetDisabled(disabled)
			columnDisabled = disabled
		end
	end

	-- Descriptions under the controls (src/ui/common/hint.lua).
	local addHint = Hint.add

	local FIT_TIP = "Sizes the overlay's width to its timers.<br>List: one column per timer, up"
		.. " to Max columns, each wide enough for the longest name. If that's wider than the"
		.. " screen, it stops at the edge, and long names may be cut.<br>Cards: all on one"
		.. " line, or over the fewest lines that fit the screen."
	local FIT_TIP_DISABLED = "Disabled while the overlay is hidden: show it with the \"Show timers overlay\" checkbox above."
	-- Greyed out while the overlay isn't shown (it measures the overlay as built). A
	-- disabled button shows no tooltip, so the info icon beside it says why.
	local function syncFitButton()
		local disabled = not app.overlayShown()
		if fitButton and fitDisabled ~= disabled then
			fitButton:SetDisabled(disabled)
			fitDisabled = disabled
			if fitIcon then
				fitIcon:SetTooltip(disabled and FIT_TIP_DISABLED or FIT_TIP)
			end
		end
	end

	-- The bulk actions' buttons, each greyed out while there's nothing for it to do.
	local function anyTimer(test)
		for _, t in ipairs(app.timers) do
			if test(t) then
				return true
			end
		end
		return false
	end
	local function syncBulk()
		for _, b in ipairs(bulkButtons) do
			local disabled = not anyTimer(b.applies)
			if b.disabled ~= disabled then
				b.button:SetDisabled(disabled)
				b.disabled = disabled
			end
		end
	end

	local function summaryText()
		local running, waiting, done = 0, 0, 0
		for _, t in ipairs(app.timers) do
			if Timers.isWaiting(t) then
				waiting = waiting + 1 -- not counting down until the time is known
			elseif Timers.isRunning(t) then
				running = running + 1
			elseif Timers.isFinished(t) then
				done = done + 1
			end
		end
		local n = #app.timers
		return string.format("%d timer%s: %d running, %s%d finished.", n, n == 1 and "" or "s", running,
			waiting > 0 and string.format("%d waiting, ", waiting) or "", done)
	end

	-- The columns icon's tooltip (the other info icons are the view's own, from
	-- src/ui/common/info_icon.lua). Tooltip:Destroy only touches its target while its window
	-- is loaded, so it's safe after the client has closed the window too.
	local function dropTips()
		if columnTip then
			columnTip:Destroy()
		end
		columnIcon, columnTip, fitIcon = nil, nil, nil
	end

	-- The info icon sits just after the columns label's text, which changes
	-- as the slider moves: placed by hand (not by PrettyUI's flow, which places an
	-- inline control once, after the text as it was then). The others follow their
	-- controls in the flow (src/ui/common/info_icon.lua).
	local ICON_SIZE = InfoIcon.SIZE
	local function placeColumnIcon()
		if not (columnIcon and columnText) then
			return
		end
		local text = columnText.content or ""
		local w = textfit.width(text) or #text * 7
		columnIcon:SetPos(math.floor((columnText.x or 0) + w + 6),
			math.floor((columnText.y or 0) + ((columnText.height or 24) - ICON_SIZE) / 2))
	end

	-- Forget the window and its controls (and drop the tooltips we attached). The
	-- colour pickers' windows are on the plugin layer, not in this window: closed, as
	-- a pick accepted there would update the picker's swatch in this window, which
	-- may be gone.
	local function forget()
		dropTips()
		for _, picker in ipairs(colourPickers) do
			pcall(picker.Close, picker)
		end
		colourPickers = {}
		view, summary, overlayToggle, layoutRadio, compactToggle = nil, nil, nil, nil, nil
		audioRadios, customVolumeText, customVolumeSlider, customVolumeDisabled = {}, nil, nil, nil
		repeatSoundText, repeatSoundSlider = nil, nil
		headerToggle, heightToggle, borderToggle = nil, nil, nil
		opacityText, opacitySlider, columnText, columnSlider, columnDisabled = nil, nil, nil, nil, nil
		fitButton, fitDisabled, viewInterfaceID, stopBtn = nil, nil, nil, nil
		bulkButtons = {}
	end

	-- True while the client still has the plugin window's interface loaded. Closing
	-- the window unloads it, and its components must not be touched after that, not
	-- even to read their id (src/ui/common/interface.lua): so the id is read at mount and
	-- checked by number.
	local function loaded()
		return view ~= nil and Interface.loaded(viewInterfaceID)
	end

	local function destroy()
		local v = view
		forget()
		if v then
			v:Destroy()
		end
	end

	-- The sliders' handles placed again, a tick after the window is built. PrettyUI
	-- places a handle from its track's width when the slider is made, before the client
	-- has sized that track (it's a share of the window's width): the max columns
	-- slider's handle, at its default (the max), didn't show. Set to another value and
	-- back (no onChange), as only a change places it again. That shows it (seen in the
	-- client, Nov 2026).
	local relayoutSliders = app.defer(function()
		if not loaded() then
			return
		end
		-- Each to a bound it isn't at (any other value could round to the same).
		local function relayout(slider, low, high)
			if slider then
				local value = slider:GetValue()
				slider:SetValue(value == low and high or low, false)
				slider:SetValue(value, false)
			end
		end
		relayout(columnSlider, 1, Settings.COLUMNS_MAX)
		relayout(opacitySlider, 0, 100)
		relayout(customVolumeSlider, 0, 100)
		relayout(repeatSoundSlider, Settings.REPEAT_SOUND_MIN, Settings.REPEAT_SOUND_MAX)
	end)

	-- Event.ContentLayerReady handler.
	-- `keepMore`: keep the other timer kinds showing (a rebuild); a fresh window
	-- starts with them hidden.
	local function mount(event, keepMore)
		destroy()
		moreOpen = keepMore == true and moreOpen
		local parent = event.component
		viewInterfaceID = parent.interfaceID
		viewParent = parent
		-- One column: every control on its own line, so nothing runs past the
		-- window's edge however narrow the client makes it; scrolls if too tall.
		local v = prettyui.SimpleView.new(parent, {
			categoryID = "auto",
			width = parent.width,
			height = parent.height,
			scrollable = true,
		})
		view = v
		local title = v:AddTitle("Persistent Timers")
		-- While a timer's sound repeats ("Repeat sound until dismissed"), or a
		-- repeating timer shows ALARM: the game's speaker just after the title, a way
		-- to dismiss them with the overlay hidden and no popup. Placed by hand
		-- (absolute: outside the flow), so refresh() can show and hide it without
		-- moving anything; the view still destroys it.
		-- Seen in the client, in place and working (Nov 2026).
		local titleW = 0
		pcall(function()
			titleW = config.Font.CINZEL_13PT_BOLD:GetStringWidth("Persistent Timers", false) -- PrettyUI's title font
		end)
		stopBtn = v:AddSpriteButton("AUDIO", app.defer(function()
			actions.stopAllSounds()
		end), {
			absolute = true,
			x = math.floor((title.x or 0) + (titleW > 0 and titleW or 17 * 10) + 8),
			y = math.floor((title.y or 0) + (28 - STOP_SIZE) / 2), -- a title's row is 28 tall
			size = STOP_SIZE,
			tooltip = { text = "Stop sound and dismiss", placement = "above" },
		})
		stopBtn.root.hidden = not app.anyNeedsDismiss()
		summary = v:AddText(summaryText())
		-- Callbacks run as PrettyUI, so they go through app.defer (main.lua).
		v:AddFancyButton("Add timer", app.defer(function()
			actions.openEditor(nil)
		end), { variant = "positive", marginTop = 8 })
		-- The other kinds of timer, behind a square caret button after it (the caret
		-- points up and the button shows pressed while they show): clicked, the window
		-- is built again with them in a row underneath (or without). PrettyUI has no
		-- dropdown menu outside a combo box; a rebuild keeps this simple. Deferred, so
		-- the rebuild doesn't destroy the button during its own click.
		local more = v:AddSimpleButton(CARET_SPRITE, app.defer(function()
			moreOpen = not moreOpen
			remount()
		end), {
			inline = true, -- on the button's row, centred on it
			offsetY = (FANCY_BUTTON_ROW - MORE_BUTTON) // 2,
			size = MORE_BUTTON,
			iconWidth = 10,
			iconHeight = 8,
			active = moreOpen,
		})
		flipCaret(more, moreOpen)
		if moreOpen then
			-- Alarms (a time of day, daily or weekly), from the game's resets: one row,
			-- "Add alarm:" then a button for each.
			v:AddText({ text = "Add alarm:", columnGap = 4 })
			for _, kind in ipairs({ "daily", "weekly" }) do
				v:AddSimpleButton(kind == "daily" and "Daily" or "Weekly", app.defer(function()
					moreOpen = false
					actions.addResetAlarm(kind)
					remount()
				end), { inline = true, offsetY = (InfoIcon.TEXT_ROW - InfoIcon.BUTTON_ROW) // 2 })
			end
			InfoIcon.add(v, "An alarm goes off at a time of day (UTC, the game's time), every day or once a"
				.. " week. Daily starts at the game's daily reset, 00:00; Weekly at its weekly reset,"
				.. " Wednesday 00:00. The add window can change the time and day.", InfoIcon.BUTTON_ROW)
			v:AddSimpleButton("Add logout timer", app.defer(function()
				moreOpen = false
				actions.addLogoutTimer()
				remount()
			end))
			InfoIcon.add(v, "A timer that starts over whenever you click, press a key, or move the mouse"
				.. " over the game, and finishes a minute before the game logs you out for being idle"
				.. " (its length is read from the game).",
				InfoIcon.BUTTON_ROW)
			v:AddSimpleButton("Add XP timer", app.defer(function()
				moreOpen = false
				actions.addXpTimer()
				remount()
			end))
			InfoIcon.add(v, "A timer that starts over whenever you gain XP (in any skill, or one you pick),"
				.. " and finishes once you've gone its length without any: when AFK skilling stops, say.",
				InfoIcon.BUTTON_ROW)
			-- This row stays open, so several can be opened in turn.
			v:AddSimpleButton("Open stopwatch", app.defer(function()
				actions.openStopwatch()
			end))
			InfoIcon.add(v, "A stopwatch in its own window, with laps. Open as many as you like."
				.. " They're kept when you log out, paused, and open again at your next login; closing one discards it.",
				InfoIcon.BUTTON_ROW)
		end
		-- With the time from the PC's clock (src/time/sync.lua), neither chat access
		-- nor the game clock is needed for it: only the first sentence. Chat access is
		-- suggested only while plugin.json offers it (DORMANT: src/time/chat_clock.lua).
		addHint(v, app.usesSystemTime and "Timers keep counting while you are logged out."
			or app.chatOffered and ("Timers keep counting while you are logged out. Allow chat access"
				.. " for an exact catch-up (one line in chat at login); without it, the game clock must"
				.. " be shown (Settings > Interfaces > Game Clock).")
			or ("Timers keep counting while you are logged out. To catch up after a login, the game"
				.. " clock must be shown (Settings > Interfaces > Game Clock)."))
		-- Every timer at once (src/timer_actions.lua's bulk actions): one row of the
		-- overlay's icons after a label, each with its tooltip (none while greyed out).
		-- The row lines up and fits (seen in the client, Dec 2026).
		v:AddText({ text = "All timers:", columnGap = 4 })
		local function bulk(sprite, tip, action, applies)
			local button = v:AddSpriteButton(sprite, app.defer(action), {
				inline = true,
				size = BULK_SIZE,
				offsetY = (InfoIcon.TEXT_ROW - BULK_SIZE) // 2,
				tooltip = { text = tip, placement = "above" },
			})
			bulkButtons[#bulkButtons + 1] = { button = button, applies = applies }
		end
		bulk("REFRESH", "Restart finished", actions.restartFinished, Timers.isFinished)
		bulk("CROSS", "Delete finished", actions.confirmDeleteFinished, Timers.isFinished)
		bulk("PAUSE", "Pause all", actions.pauseAll, Timers.canPause)
		bulk("PLAY", "Resume all", actions.resumeAll, Timers.isPaused)
		syncBulk()

		v:AddTitle("Overlay")
		-- One checkbox per row, so an info icon can follow a label and carry what it
		-- does (src/ui/common/info_icon.lua). No gap between them, as one group would have.
		local function toggle(text, value, selected, onChange, tip, last)
			return InfoIcon.checkbox(v, { text = text, value = value, selected = selected }, tip, last, {
				onChange = app.defer(function(_, _, _, isSelected)
					onChange(isSelected)
				end),
			})
		end
		overlayToggle = toggle("Show timers overlay", "overlay", app.settings.overlayVisible,
			actions.setOverlayVisible)
		headerToggle = toggle("Show overlay header", "header", app.settings.overlayHeader ~= false,
			actions.setOverlayHeader,
			"The TIMERS title with the add, layout, and hide buttons. Without it, use this"
				.. " window for those; while the game's interface is unlocked, a thin bar along"
				.. " the overlay's top drags it, and its X hides it.<br><br>Locking the interface"
				.. " hides that bar, changing the overlay's height; Alt-drag moves it even while"
				.. " locked, so you can put it back in place.", true)
		-- What each layout is: on an info icon after the label. The layouts side by
		-- side under it, then Compact (either layout, smaller).
		-- A smaller gap before the icon than the flow's 8 (PrettyUI already adds 4
		-- past the text), so it sits as close as the icons after checkbox labels.
		v:AddText({ text = "Layout:", columnGap = 4 })
		InfoIcon.add(v, Layout.LAYOUT_TIP, InfoIcon.TEXT_ROW)
		local choices = {}
		for i, choice in ipairs(Layout.LAYOUT_CHOICES) do
			choices[i] = { text = choice.label, value = choice.key }
		end
		layoutRadio = v:AddRadioButton(choices, {
			inline = true,
			selectedValue = app.settings.overlayLayout,
			marginBottom = 0,
			onChange = app.defer(function(_, value)
				actions.setOverlayLayout(value)
			end),
		})
		compactToggle = toggle("Compact", "compact", app.settings.overlayCompact == true,
			actions.setOverlayCompact, Layout.COMPACT_TIP, true)
		-- The list's columns. Applied as the slider moves (the overlay rebuilds),
		-- saved once it stops.
		local columnHelp = "List only. Timers fill each line left to right, and the columns share the"
			.. " overlay's width (never more columns than timers). If the overlay is too narrow for"
			.. " them all, fewer columns show; widen it for more."
		-- The label, with the game's info icon just after its text: hover the icon for
		-- what the slider does. Not on the slider itself: its tooltip only shows in
		-- the gaps between its parts, which take the hover themselves.
		columnText = v:AddText(columnLabel())
		columnIcon = prettyui.NewComponent(ui.Sprite, v.content)
		columnIcon.spriteID = InfoIcon.SPRITE
		columnIcon:SetSize(ICON_SIZE, ICON_SIZE)
		placeColumnIcon()
		columnTip = prettyui.Tooltip.attach(columnIcon, v.content, columnHelp)
		columnSlider = v:AddSlider({
			min = 1,
			max = Settings.COLUMNS_MAX,
			step = 1,
			value = columnsSetting(),
			onChange = app.defer(function(_, value)
				actions.setOverlayColumns(value)
				-- A tick later: the window may have closed since.
				if columnText and loaded() then
					columnText.content = columnLabel()
					placeColumnIcon()
				end
			end),
		})
		syncColumnSlider()
		-- The background's opacity: applied as the slider moves, saved once it stops.
		opacityText = v:AddText(opacityLabel())
		opacitySlider = v:AddSlider({
			min = 0,
			max = 100,
			step = Settings.OPACITY_STEP,
			value = app.settings.overlayOpacity,
			onChange = app.defer(function(_, value)
				actions.setOverlayOpacity(value)
				if opacityText and loaded() then
					opacityText.content = opacityLabel()
				end
			end),
		})
		-- How it looks, then how it's sized: just above the hint on moving and resizing it.
		borderToggle = toggle("Show overlay border", "border", app.settings.overlayBorder ~= false,
			actions.setOverlayBorder,
			"Off: Hides the overlay's frame. It shows faintly, with the background at least 50%"
				.. " opaque, while the game's interface is unlocked or you hold Alt over the overlay,"
				.. " so you can find its edges to move or resize it.")
		heightToggle = toggle("Manual overlay height", "height", app.settings.overlayManualHeight == true,
			actions.setOverlayManualHeight,
			"On: Drag the overlay's top or bottom edge to set its height.<br>Off: It fits"
				.. " its timers, up to the game window's height.", true)
		addHint(v, "Unlock the game's interface to resize the overlay or drag it by its header"
			.. " (or the thin bar without it). Alt-drag moves it either way.")
		-- What it does on the info icon beside it, not the button: greyed out, the
		-- button shows no tooltip, and the icon then says why.
		fitButton = v:AddSimpleButton("Auto-fit width", app.defer(function()
			actions.fitOverlayWidth()
		end))
		fitIcon = InfoIcon.add(v, FIT_TIP, InfoIcon.BUTTON_ROW)
		fitDisabled = false
		syncFitButton()
		v:AddSimpleButton("Reset position and size", app.defer(function()
			actions.resetOverlayPosition()
		end))

		v:AddTitle("Audio")
		-- How alarms (and previews) play. Picking one previews it; so does the slider
		-- once it stops.
		for i, choice in ipairs(AUDIO_CHOICES) do
			local gap = i < #AUDIO_CHOICES and 0 or nil -- stacked rows, as a group's
			audioRadios[choice.key] = v:AddRadioButton({ { text = choice.label, value = choice.key } }, {
				selectedValue = app.settings.alarmVolume == choice.key and choice.key or nil,
				marginBottom = gap,
				onChange = app.defer(function()
					actions.setAlarmVolume(choice.key)
				end),
			})
			InfoIcon.add(v, choice.tip, InfoIcon.CHECKBOX_ROW, { marginBottom = gap })
		end
		customVolumeText = v:AddText(customVolumeLabel())
		customVolumeSlider = v:AddSlider({
			min = 0,
			max = 100,
			step = Settings.CUSTOM_VOLUME_STEP,
			value = app.settings.customVolume,
			onChange = app.defer(function(_, value)
				actions.setCustomVolume(value)
				if customVolumeText and loaded() then
					customVolumeText.content = customVolumeLabel()
				end
			end),
		})
		syncAudio()
		-- How often a timer with "Repeat sound until dismissed" plays its alarm again.
		repeatSoundText = v:AddText(repeatSoundLabel())
		repeatSoundSlider = v:AddSlider({
			min = Settings.REPEAT_SOUND_MIN,
			max = Settings.REPEAT_SOUND_MAX,
			step = 1,
			value = app.settings.repeatSoundSeconds,
			onChange = app.defer(function(_, value)
				actions.setRepeatSoundSeconds(value)
				if repeatSoundText and loaded() then
					repeatSoundText.content = repeatSoundLabel()
				end
			end),
		})
		addHint(v, "Applies only to timers with \"Repeat sound until dismissed\" turned on.")

		v:AddTitle("Popup alerts")
		-- The label doubles as the error message (in red), rather than a line of its
		-- own under the field, which would sit there empty: PrettyUI's flow keeps a
		-- row's space even when it is blank or hidden.
		local SECONDS_LABEL = "Close popups after (seconds):"
		local secondsLabel = v:AddText(SECONDS_LABEL)
		local labelColour = secondsLabel.rgba or 0xE7D7B0FF -- PrettyUI's body text colour
		local secondsField
		secondsField = v:AddTextField({
			width = 64,
			text = tostring(app.settings.popupSeconds),
			filterMode = ui.InputFieldFilterMode.NUMERIC,
			maxLength = 5,
			onChange = app.defer(function()
				-- A tick later: closing the window can submit the field (focus lost),
				-- and its text can't be read once the window has gone.
				if not loaded() then
					return
				end
				local ok = actions.setPopupSeconds(secondsField:GetText())
				secondsLabel.content = ok and SECONDS_LABEL or "Enter a whole number, 0 or more:"
				secondsLabel.rgba = ok and labelColour or 0xFF6A5AFF
			end),
		})
		InfoIcon.add(v, "0 keeps a popup open until you close it.", InfoIcon.TEXT_FIELD_ROW)
		addHint(v, "Drag a popup by its title bar to move it (with the game's interface unlocked).")
		v:AddSimpleButton("Show test popup", app.defer(function()
			actions.showTestPopup()
		end))
		v:AddSimpleButton("Reset popup position", app.defer(function()
			actions.resetPopupPosition()
		end))

		-- The bar colours of timers without their own; a timer's edit window sets its
		-- own. Applied when a pick is accepted. Each picker's window opens on the
		-- plugin layer, like the edit window's, not inside this window. ponytail: not
		-- yet seen in the client (the window's place, and closing with this one).
		v:AddTitle("Default timer colours")
		local LABEL_W = 64 -- as the edit window's
		local function colourPicker(which, default, windowTitle, inline)
			local picker = v:AddColourPicker({
				inline = inline,
				value = Colour.rgba(default),
				buttonSize = 24,
				windowTitle = windowTitle,
				windowParent = app.layer(),
				onChange = app.defer(function(_, value)
					actions.setDefaultColours({ [which] = Colour.hex(value) })
				end),
			})
			colourPickers[#colourPickers + 1] = picker
			return picker
		end
		local fillPicker = colourPicker("defaultFillColour", Colour.fillOf(nil, app.settings), "Default running colour")
		v:AddText({ text = "Running", inline = true, width = LABEL_W })
		local donePicker = colourPicker("defaultDoneColour", Colour.doneOf(nil, app.settings), "Default finished colour", true)
		v:AddText({ text = "Finished", inline = true, width = LABEL_W })
		v:AddSimpleButton("Reset", app.defer(function()
			actions.setDefaultColours({ defaultFillColour = Colour.DEFAULT_FILL, defaultDoneColour = Colour.DEFAULT_DONE })
			if loaded() then
				fillPicker:SetValue(Colour.rgba(Colour.DEFAULT_FILL), false)
				donePicker:SetValue(Colour.rgba(Colour.DEFAULT_DONE), false)
			end
		end))
		addHint(v, "The bar colours timers use unless they set their own in their edit window. Reset puts back the blue and amber.")

		if dev.isDevPlugin() then
			v:AddTitle("Dev")
			v:AddSimpleButton("Reset all settings", app.defer(function()
				actions.resetSettings()
			end))
			addHint(v, "Dev plugins only. Every setting in this window back to its default, as after a fresh install; timers are kept.")
			v:AddSimpleButton("Stopwatch at 59:50", app.defer(function()
				actions.openStopwatch(3590 * 100)
			end))
			addHint(v, "Dev plugins only. Opens a stopwatch 10 seconds short of an hour: Start it to see the time grow to H:MM:SS.t.")
			v:AddCheckboxButton({
				{ text = "Chat access", value = "chat", selected = app.devChatAccess },
			}, {
				onChange = app.defer(function(_, _, _, selected)
					actions.setDevChatAccess(selected)
				end),
			})
			-- DORMANT with the chat fallback (src/time/chat_clock.lua): its only use is
			-- testing that fallback.
			addHint(v, "Dev plugins only. Grants the chatAccess permission at every load (prl clears it), or revokes it to test without chat. Ticked while timers wait for the time, the chat line goes out then. The chat line is a fallback, used only when the PC's clock can't be.")
			v:AddCheckboxButton({
				{ text = "Use PC clock", value = "pcClock", selected = app.devPcClock },
			}, {
				onChange = app.defer(function(_, _, _, selected)
					actions.setDevPcClock(selected)
				end),
			})
			addHint(v, "Dev plugins only. Unticked, the PC's clock is skipped at load, so the time comes from the fallbacks (the chat line, the game clock), to test them. Takes effect at the next load (prl).")
			v:AddSimpleButton("Crash client", app.defer(function()
				dev.crashClient()
			end))
			addHint(v, "Dev plugins only. Crashes the game client, with no shutdown and no save: to test what a crash leaves behind, such as the login music volume Custom volume holds.")
		end
		relayoutSliders()
	end

	-- Tick or untick a one-choice checkbox to match its setting, changed elsewhere
	-- (the overlay, a reset), without firing its onChange.
	local function syncCheckbox(checkbox, value, selected)
		if checkbox and checkbox:IsSelected(value) ~= selected then
			checkbox:SetSelected(value, selected, false)
		end
	end

	-- Keep the summary and the toggles in step with changes made elsewhere.
	local function refresh()
		if not view then
			return
		end
		if not loaded() then
			-- The window was closed: forget it (nothing left to destroy but the
			-- label's and the icon's tooltips). The next ContentLayerReady mounts a
			-- fresh one.
			forget()
			return
		end
		local hideStop = not app.anyNeedsDismiss()
		if stopBtn and stopBtn.root.hidden ~= hideStop then
			stopBtn.root.hidden = hideStop
			if hideStop and stopBtn.tooltip then
				stopBtn.tooltip:Hide() -- gone from under the pointer: its tooltip too
			end
		end
		if summary then
			summary.content = summaryText()
		end
		syncBulk()
		local settings = app.settings ---@type Settings
		syncCheckbox(overlayToggle, "overlay", settings.overlayVisible)
		syncCheckbox(headerToggle, "header", settings.overlayHeader ~= false)
		syncCheckbox(borderToggle, "border", settings.overlayBorder ~= false)
		syncCheckbox(heightToggle, "height", settings.overlayManualHeight == true)
		syncAudio()
		if opacityText and opacitySlider and opacitySlider:GetValue() ~= app.settings.overlayOpacity then
			opacitySlider:SetValue(app.settings.overlayOpacity, false) -- no onChange
			opacityText.content = opacityLabel()
		end
		-- The layout and Compact, when picked from the overlay's header menu.
		if layoutRadio and layoutRadio:GetSelectedValue() ~= app.settings.overlayLayout then
			layoutRadio:SetSelectedValue(app.settings.overlayLayout, false) -- no onChange
		end
		syncCheckbox(compactToggle, "compact", settings.overlayCompact == true)
		if columnText and columnSlider and columnSlider:GetValue() ~= columnsSetting() then
			columnSlider:SetValue(columnsSetting(), false) -- no onChange
			columnText.content = columnLabel()
		end
		placeColumnIcon() -- also follows the label should the view's flow move it
		syncColumnSlider()
		syncFitButton()
	end

	-- Build the window again where it is (after a reset, so every control shows the
	-- setting's value), if it's still open.
	function remount()
		local parent = viewParent
		if parent and loaded() then
			mount({ component = parent }, true)
		end
	end

	-- Per Event.Logic tick, while a colour picker's window is open: once the client
	-- has closed this window, forget it at once (refresh, twice a second, would too,
	-- but later), so the picker windows close before an Accept there can set a swatch
	-- in the closed window. Whether one is open: `pickerWindow`, a PrettyUI 1.3.x and
	-- 1.4.0 internal (set while its window is up); without it, refresh's check only.
	local function onTick()
		if not view then
			return
		end
		for _, picker in ipairs(colourPickers) do
			if (picker --[[@as table]]).pickerWindow ~= nil then
				if not loaded() then
					forget()
				end
				return
			end
		end
	end

	return { mount = mount, refresh = refresh, destroy = destroy, remount = remount, onTick = onTick }
end

return M
