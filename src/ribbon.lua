-- src/ribbon.lua — Content for the client's plugin window (ribbon icon).
--
-- "hasRibbonIcon": true gives the plugin a ribbon icon; clicking it opens the
-- client's Plugins window and fires Event.ContentLayerReady with the layer to
-- fill. Following PrettyUI's ContentLayer pattern, a SimpleView is mounted on
-- event.component (destroying the previous one on each remount). It is the
-- way back to a hidden overlay, and a second place to add timers.

local Overlay = require("src/overlay") -- for the layout choices and their tooltip
local store = require("src/store") -- the sliders' ranges and steps, and the default columns
local textfit = require("src/textfit") -- to size the columns label
local InfoIcon = require("src/info_icon") -- info icons after controls, and their sprite and size
local dev = require("src/dev") -- the dev-only reset button

local M = {}

local FANCY_BUTTON_ROW = 27 -- a PrettyUI FancyButton's height
local MORE_BUTTON = 24 -- the square button after "Add timer" (a SimpleButton's height)
local STOP_SIZE = 20 -- the title line's speaker, as the overlay's buttons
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

-- app fields used:
--   timers, Timers, overlaySettings, isAnySoundRepeating(), devChatAccess and devPcClock
--   (dev plugins),
--   usesSystemTime (the time came from the PC's clock at load), chatOffered (plugin.json
--   offers chat access)
--   actions: openEditor(nil), setOverlayVisible(bool), fitOverlayWidth(), resetOverlayPosition(),
--            setMasterAlarms(bool), setDefaultColours({ fillColour?, doneColour? }),
--            addLogoutTimer(), addXpTimer(), stopAllSounds(), setDevChatAccess(bool), setDevPcClock(bool), ...
--   layer() -> the plugin layer (the colour pickers' windows)
function M.create(app)
	local Timers = app.Timers
	local actions = app.actions

	local view ---@type PrettyUI.SimpleView?
	local summary ---@type ui.Text?
	local overlayToggle ---@type PrettyUI.CheckboxButton?
	local headerToggle ---@type PrettyUI.CheckboxButton?
	local heightToggle ---@type PrettyUI.CheckboxButton?
	local borderToggle ---@type PrettyUI.CheckboxButton?
	local layoutRadio ---@type PrettyUI.RadioButton?
	local compactToggle ---@type PrettyUI.CheckboxButton?
	local alarmToggle ---@type PrettyUI.CheckboxButton?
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

	local function opacityLabel()
		return "Background opacity: " .. tostring(app.overlaySettings.opacity) .. "%"
	end

	local function columnStop()
		return store.columns(app.overlaySettings.columns) or store.OVERLAY_DEFAULTS.columns
	end
	local function columnLabel()
		return "Max columns: " .. tostring(columnStop())
	end
	-- Greyed out unless the list is the layout.
	local function syncColumnSlider()
		local disabled = app.overlaySettings.layout ~= "list"
		if columnSlider and columnDisabled ~= disabled then
			columnSlider:SetDisabled(disabled)
			columnDisabled = disabled
		end
	end

	-- Descriptions under the controls, read as secondary to the labels and values:
	-- the grey of the game's own secondary text (its news panel's category and date
	-- lines, under F0BE79 titles and E3D7CF body text; sampled from a screenshot,
	-- Nov 2026), a size smaller than the labels.
	local HINT_COLOUR = 0x8E8E8EFF
	local HINT_FONT = id.Font.MUSEO_SANS_11PT_REGULAR
	local function addHint(v, text)
		return v:AddText({ text = text, colour = HINT_COLOUR, font = HINT_FONT })
	end

	local FIT_TIP = "Size the overlay's width to its timers.<br>List: one column per timer, up"
		.. " to Max columns, each wide enough for the longest name in full. Wider than the"
		.. " screen, it stops at the screen's edge, and long names may be cut.<br>Cards: all on"
		.. " one line, or, if that's wider than the screen, over the fewest lines that fit."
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

	local function summaryText()
		local running, waiting, done = 0, 0, 0
		for _, t in ipairs(app.timers) do
			if Timers.isWaiting(t) then
				waiting = waiting + 1 -- not counting down until the time is known
			elseif Timers.isRunning(t) then
				running = running + 1
			elseif t.remaining <= 0 then
				done = done + 1
			end
		end
		local n = #app.timers
		return string.format("%d timer%s: %d running, %s%d finished.", n, n == 1 and "" or "s", running,
			waiting > 0 and string.format("%d waiting, ", waiting) or "", done)
	end

	-- The columns icon's tooltip (the other info icons are the view's own, from
	-- src/info_icon.lua). Tooltip:Destroy only touches its target while its window is
	-- loaded, so it's safe after the client has closed the window too.
	local function dropTips()
		if columnTip then
			columnTip:Destroy()
		end
		columnIcon, columnTip, fitIcon = nil, nil, nil
	end

	-- The info icon sits just after the columns label's text, which changes
	-- as the slider moves: placed by hand (not by PrettyUI's flow, which places an
	-- inline control once, after the text as it was then). The others follow their
	-- controls in the flow (src/info_icon.lua).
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
		view, summary, overlayToggle, layoutRadio, compactToggle, alarmToggle = nil, nil, nil, nil, nil, nil
		headerToggle, heightToggle, borderToggle = nil, nil, nil
		opacityText, opacitySlider, columnText, columnSlider, columnDisabled = nil, nil, nil, nil, nil
		fitButton, fitDisabled, viewInterfaceID, stopBtn = nil, nil, nil, nil
	end

	-- True while the client still has the plugin window's interface loaded. Closing
	-- the window unloads it, and its components must not be touched after that, not
	-- even to read their id (PrettyUI's rule): so the id is read at mount and
	-- checked by number.
	local function loaded()
		if not view then
			return false
		end
		if viewInterfaceID == nil then
			return true
		end
		local ok, iface = pcall(function()
			return ui.Interfaces:GetInterface(viewInterfaceID)
		end)
		return ok and iface ~= nil
	end

	local function destroy()
		local v = view
		forget()
		if v then
			v:Destroy()
		end
	end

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
		-- While a timer's sound repeats ("Repeat sound until dismissed"): the game's
		-- speaker just after the title, a way to stop it with the overlay hidden and no
		-- popup. Placed by hand (absolute: outside the flow), so refresh() can show and
		-- hide it without moving anything; the view still destroys it.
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
			tooltip = { text = "Stop sound", placement = "above" },
		})
		stopBtn.root.hidden = not app.isAnySoundRepeating()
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
			InfoIcon.add(v, "A timer that starts over whenever you gain XP in any skill, and finishes once you"
				.. " have gone its length without any, say when AFK skilling stops.",
				InfoIcon.BUTTON_ROW)
		end
		-- With the time from the PC's clock (main.lua), chat access and the game clock
		-- aren't needed for it: only the first sentence. Chat access is suggested only
		-- while plugin.json offers it (DORMANT: src/monitors/chat_clock.lua).
		addHint(v, app.usesSystemTime and "Timers keep counting while you are logged out."
			or app.chatOffered and ("Timers keep counting while you are logged out. Allow chat access"
				.. " for an exact catch-up (one line in chat at login); without it, the game clock must"
				.. " be shown (Settings > Interfaces > Game Clock).")
			or ("Timers keep counting while you are logged out. To catch up after a login, the game"
				.. " clock must be shown (Settings > Interfaces > Game Clock)."))

		v:AddTitle("Overlay")
		-- One checkbox per row, so an info icon can follow a label and carry what it
		-- does (src/info_icon.lua). No gap between them, as one group would have.
		local function toggle(text, value, selected, onChange, tip, last)
			return InfoIcon.checkbox(v, { text = text, value = value, selected = selected }, tip, last, {
				onChange = app.defer(function(_, _, _, isSelected)
					onChange(isSelected)
				end),
			})
		end
		overlayToggle = toggle("Show timers overlay", "overlay", app.overlaySettings.visible,
			actions.setOverlayVisible)
		headerToggle = toggle("Show overlay header", "header", app.overlaySettings.showHeader ~= false,
			actions.setOverlayHeader,
			"The TIMERS title with the add, layout, and hide buttons. Without it, use this"
				.. " window for those; while the game's interface is unlocked, a thin bar along"
				.. " the overlay's top drags it, and its X hides it.<br><br>Alt-drag moves the"
				.. " overlay even while the game's interface is locked, so you can place it again"
				.. " after its height changes.")
		borderToggle = toggle("Show overlay border", "border", app.overlaySettings.showBorder ~= false,
			actions.setOverlayBorder,
			"Off: The overlay's frame is hidden. It shows faintly while the game's interface is"
				.. " unlocked, or while you hold Alt over the overlay, with the background at least"
				.. " 50% opaque, so you can see its edges to move or resize it.")
		heightToggle = toggle("Manual overlay height", "height", app.overlaySettings.manualHeight == true,
			actions.setOverlayManualHeight,
			"On: Drag the overlay's top or bottom edge to set its height.<br>Off: It fits"
				.. " its timers, up to the game window's height.", true)
		-- What each layout is: on an info icon after the label. The layouts side by
		-- side under it, then Compact (either layout, smaller).
		-- A smaller gap before the icon than the flow's 8 (PrettyUI already adds 4
		-- past the text), so it sits as close as the icons after checkbox labels.
		v:AddText({ text = "Layout:", columnGap = 4 })
		InfoIcon.add(v, Overlay.LAYOUT_TIP, InfoIcon.TEXT_ROW)
		local choices = {}
		for i, choice in ipairs(Overlay.LAYOUT_CHOICES) do
			choices[i] = { text = choice.label, value = choice.key }
		end
		layoutRadio = v:AddRadioButton(choices, {
			inline = true,
			selectedValue = app.overlaySettings.layout,
			marginBottom = 0,
			onChange = app.defer(function(_, value)
				actions.setOverlayLayout(value)
			end),
		})
		compactToggle = toggle("Compact", "compact", app.overlaySettings.compact == true,
			actions.setOverlayCompact, Overlay.COMPACT_TIP, true)
		-- The list's columns. Applied as the slider moves (the overlay rebuilds),
		-- saved once it stops.
		local columnHelp = "List only. Timers fill each line left to right, then the next, and the columns share"
			.. " the overlay's width, never more of them than timers. While it's too narrow for"
			.. " them all, fewer show; widen it"
			.. " to see the rest."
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
			max = store.COLUMNS_MAX,
			step = 1,
			value = columnStop(),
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
			step = store.OPACITY_STEP,
			value = app.overlaySettings.opacity,
			onChange = app.defer(function(_, value)
				actions.setOverlayOpacity(value)
				if opacityText and loaded() then
					opacityText.content = opacityLabel()
				end
			end),
		})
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

		v:AddTitle("Alarms")
		alarmToggle = v:AddCheckboxButton({
			{ text = "Use master volume", value = "master", selected = app.overlaySettings.masterAlarms },
		}, {
			onChange = app.defer(function(_, _, _, selected)
				actions.setMasterAlarms(selected)
			end),
		})
		addHint(v, "When enabled, alarms ignore the game's Sound Effects and Voice Over sliders, and may play"
			.. " louder than those channels do, even when they are at 100%.")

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
			text = tostring(app.overlaySettings.popupSeconds),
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
		local function colourPicker(which, default, title, inline)
			local picker = v:AddColourPicker({
				inline = inline,
				value = (tonumber(default, 16) or 0) << 8 | 0xFF,
				buttonSize = 24,
				windowTitle = title,
				windowParent = app.layer(),
				onChange = app.defer(function(_, value)
					actions.setDefaultColours({ [which] = string.format("%06X", (math.tointeger(value) or 0) >> 8 & 0xFFFFFF) })
				end),
			})
			colourPickers[#colourPickers + 1] = picker
			return picker
		end
		local fillPicker = colourPicker("fillColour", Timers.fillOf(nil, app.overlaySettings), "Default running colour")
		v:AddText({ text = "Running", inline = true, width = LABEL_W })
		local donePicker = colourPicker("doneColour", Timers.doneOf(nil, app.overlaySettings), "Default finished colour", true)
		v:AddText({ text = "Finished", inline = true, width = LABEL_W })
		v:AddSimpleButton("Reset", app.defer(function()
			actions.setDefaultColours({ fillColour = Timers.DEFAULT_FILL, doneColour = Timers.DEFAULT_DONE })
			if loaded() then
				fillPicker:SetValue((tonumber(Timers.DEFAULT_FILL, 16) or 0) << 8 | 0xFF, false)
				donePicker:SetValue((tonumber(Timers.DEFAULT_DONE, 16) or 0) << 8 | 0xFF, false)
			end
		end))
		addHint(v, "The bar colours timers use, unless overwritten in a timer's edit window. Reset puts back the blue and amber.")

		if dev.isDevPlugin() then
			v:AddTitle("Dev")
			v:AddSimpleButton("Reset all settings", app.defer(function()
				actions.resetSettings()
			end))
			addHint(v, "Dev plugins only. Every setting in this window back to its default, as after a fresh install; timers are kept.")
			v:AddCheckboxButton({
				{ text = "Chat access", value = "chat", selected = app.devChatAccess },
			}, {
				onChange = app.defer(function(_, _, _, selected)
					actions.setDevChatAccess(selected)
				end),
			})
			-- DORMANT with the chat fallback (src/monitors/chat_clock.lua): its only use is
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
		local hideStop = not app.isAnySoundRepeating()
		if stopBtn and stopBtn.root.hidden ~= hideStop then
			stopBtn.root.hidden = hideStop
			if hideStop and stopBtn.tooltip then
				stopBtn.tooltip:Hide() -- gone from under the pointer: its tooltip too
			end
		end
		if summary then
			summary.content = summaryText()
		end
		if overlayToggle and overlayToggle:IsSelected("overlay") ~= app.overlaySettings.visible then
			overlayToggle:SetSelected("overlay", app.overlaySettings.visible, false) -- no onChange
		end
		local header = app.overlaySettings.showHeader ~= false
		if headerToggle and headerToggle:IsSelected("header") ~= header then
			headerToggle:SetSelected("header", header, false)
		end
		local border = app.overlaySettings.showBorder ~= false
		if borderToggle and borderToggle:IsSelected("border") ~= border then
			borderToggle:SetSelected("border", border, false)
		end
		local manual = app.overlaySettings.manualHeight == true
		if heightToggle and heightToggle:IsSelected("height") ~= manual then
			heightToggle:SetSelected("height", manual, false)
		end
		local master = app.overlaySettings.masterAlarms == true
		if alarmToggle and alarmToggle:IsSelected("master") ~= master then
			alarmToggle:SetSelected("master", master, false)
		end
		if opacityText and opacitySlider and opacitySlider:GetValue() ~= app.overlaySettings.opacity then
			opacitySlider:SetValue(app.overlaySettings.opacity, false) -- no onChange
			opacityText.content = opacityLabel()
		end
		-- The layout and Compact, when picked from the overlay's header menu.
		if layoutRadio and layoutRadio:GetSelectedValue() ~= app.overlaySettings.layout then
			layoutRadio:SetSelectedValue(app.overlaySettings.layout, false) -- no onChange
		end
		local compact = app.overlaySettings.compact == true
		if compactToggle and compactToggle:IsSelected("compact") ~= compact then
			compactToggle:SetSelected("compact", compact, false)
		end
		if columnText and columnSlider and columnSlider:GetValue() ~= columnStop() then
			columnSlider:SetValue(columnStop(), false) -- no onChange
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
