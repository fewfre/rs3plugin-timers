-- src/ribbon.lua — Content for the client's plugin window (ribbon icon).
--
-- "hasRibbonIcon": true gives the plugin a ribbon icon; clicking it opens the
-- client's Plugins window and fires Event.ContentLayerReady with the layer to
-- fill. Following PrettyUI's ContentLayer pattern, a SimpleView is mounted on
-- event.component (destroying the previous one on each remount). It is the
-- way back to a hidden overlay, and a second place to add timers.

local Overlay = require("src/overlay") -- for the layout choices and their tooltip
local store = require("src/store") -- for the opacity slider's step

local M = {}

-- app fields used:
--   timers, Timers, overlaySettings
--   actions: openEditor(nil), setOverlayVisible(bool), resetOverlayPosition(),
--            setMasterAlarms(bool), ...
function M.create(app)
	local Timers = app.Timers
	local actions = app.actions

	local view ---@type prettyui.SimpleView?
	local summary ---@type ui.Text?
	local overlayToggle ---@type prettyui.CheckboxButton?
	local layoutCombo ---@type prettyui.ComboBox?
	local alarmToggle ---@type prettyui.CheckboxButton?
	local opacityText ---@type ui.Text?
	local opacitySlider ---@type prettyui.Slider?
	local columnText ---@type ui.Text?
	local columnSlider ---@type prettyui.Slider?
	local columnDisabled -- whether columnSlider was last disabled (it only applies to the column list)
	-- Layout choices: key -> combo id, and back.
	local layoutIDs, layoutKeys = {}, {}
	for i, choice in ipairs(Overlay.LAYOUT_CHOICES) do
		layoutKeys[i], layoutIDs[choice.key] = choice.key, i
	end

	local function opacityLabel()
		return "Background opacity: " .. tostring(app.overlaySettings.opacity) .. "%"
	end

	-- The column width slider's value: its last stop stands for one column (0).
	local function columnStop()
		local w = tonumber(app.overlaySettings.columnWidth) or 0
		return w > 0 and w or store.COLUMN_ONE_STOP
	end
	local function columnLabel()
		local w = tonumber(app.overlaySettings.columnWidth) or 0
		return "Column width: " .. (w > 0 and "about " .. tostring(w) .. " px" or "Full (one column)")
	end
	-- Greyed out unless the column list is the layout.
	local function syncColumnSlider()
		local disabled = app.overlaySettings.layout ~= "list"
		if columnSlider and columnDisabled ~= disabled then
			columnSlider:SetDisabled(disabled)
			columnDisabled = disabled
		end
	end

	local function summaryText()
		local running, done = 0, 0
		for _, t in ipairs(app.timers) do
			if Timers.isRunning(t) then
				running = running + 1
			elseif t.remaining <= 0 then
				done = done + 1
			end
		end
		local n = #app.timers
		return string.format("%d timer%s: %d running, %d finished.", n, n == 1 and "" or "s", running, done)
	end

	local function destroy()
		if view then
			view:Destroy()
		end
		view, summary, overlayToggle, layoutCombo, alarmToggle = nil, nil, nil, nil, nil
		opacityText, opacitySlider, columnText, columnSlider, columnDisabled = nil, nil, nil, nil, nil
	end

	-- Event.ContentLayerReady handler.
	local function mount(event)
		destroy()
		local parent = event.component
		-- One column: every control on its own line, so nothing runs past the
		-- window's edge however narrow the client makes it; scrolls if too tall.
		local v = prettyui.SimpleView.new(parent, {
			categoryID = "auto",
			width = parent.width,
			height = parent.height,
			scrollable = true,
		})
		view = v
		v:AddTitle("Persistent Timers")
		summary = v:AddText(summaryText())
		-- Callbacks run as PrettyUI, so they go through app.defer (main.lua).
		v:AddFancyButton("Add timer", app.defer(function()
			actions.openEditor(nil)
		end), { variant = "positive", marginTop = 8 })
		v:AddText("Timers keep counting while you are logged out. Allow chat access for an exact"
			.. " catch-up (one line in chat at login); without it, keep the game clock shown"
			.. " (Settings > Interfaces > Game Clock).")

		v:AddTitle("Overlay")
		overlayToggle = v:AddCheckboxButton({
			{ text = "Show timers overlay", value = "overlay", selected = app.overlaySettings.visible },
			{
				text = "Show overlay header",
				value = "header",
				selected = app.overlaySettings.showHeader ~= false,
				tooltip = "The TIMERS title with the add and hide buttons. Without it, add timers"
					.. " here and show or hide the overlay with the box above.",
			},
			{
				text = "Manual overlay height",
				value = "height",
				selected = app.overlaySettings.manualHeight == true,
				tooltip = "On: Drag the overlay's top or bottom edge to set its height.<br>Off: It fits"
					.. " its timers, up to the game window's height.",
			},
		}, {
			onChange = app.defer(function(_, _, value, selected)
				if value == "header" then
					actions.setOverlayHeader(selected)
				elseif value == "height" then
					actions.setOverlayManualHeight(selected)
				else
					actions.setOverlayVisible(selected)
				end
			end),
		})
		v:AddText("Layout:")
		-- `order` makes PrettyUI use its ordered combo box: the game's own lists
		-- entries alphabetically; these follow LAYOUT_CHOICES.
		local entries = {}
		for i, choice in ipairs(Overlay.LAYOUT_CHOICES) do
			entries[i] = { label = choice.label, id = i, order = i }
		end
		layoutCombo = v:AddComboBox({
			entries = entries,
			selectedID = layoutIDs[app.overlaySettings.layout] or 1,
			tooltip = Overlay.LAYOUT_TIP,
			onChange = app.defer(function(_, entryID)
				if layoutKeys[entryID] then
					actions.setOverlayLayout(layoutKeys[entryID])
				end
			end),
		})
		-- The column list's column width: as many columns as keep each near it.
		-- Applied as the slider moves (the overlay rebuilds), saved once it stops.
		columnText = v:AddText(columnLabel())
		columnSlider = v:AddSlider({
			min = store.COLUMN_MIN,
			max = store.COLUMN_ONE_STOP,
			step = store.COLUMN_STEP,
			value = columnStop(),
			tooltip = "Column list only. The overlay splits its timers into the number of columns"
				.. " that keeps each closest to this width (not under " .. store.COLUMN_MIN .. "), sharing"
				.. " the width evenly. Slide to the end for one column.",
			onChange = app.defer(function(_, value)
				actions.setOverlayColumnWidth(value)
				if columnText then
					columnText.content = columnLabel()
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
				if opacityText then
					opacityText.content = opacityLabel()
				end
			end),
		})
		v:AddText("Unlock the game's interface to move and resize the overlay.")
		v:AddSimpleButton("Reset position and size", app.defer(function()
			actions.resetOverlayPosition()
		end))

		v:AddTitle("Alarms")
		alarmToggle = v:AddCheckboxButton({
			{ text = "Play alarms at master volume", value = "master", selected = app.overlaySettings.masterAlarms },
		}, {
			onChange = app.defer(function(_, _, _, selected)
				actions.setMasterAlarms(selected)
			end),
		})
		v:AddText("When enabled alarms then ignore the game's Sound Effects and Voice Over sliders, and may play"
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
			tooltip = "0 keeps a popup open until you close it.",
			onChange = app.defer(function()
				local ok = actions.setPopupSeconds(secondsField:GetText())
				secondsLabel.content = ok and SECONDS_LABEL or "Enter a whole number, 0 or more:"
				secondsLabel.rgba = ok and labelColour or 0xFF6A5AFF
			end),
		})
		v:AddText("Drag a popup by its title bar to move it (with game UI unlocked).")
		v:AddSimpleButton("Show test popup", app.defer(function()
			actions.showTestPopup()
		end))
		v:AddSimpleButton("Reset popup position", app.defer(function()
			actions.resetPopupPosition()
		end))
	end

	-- True while the client still has the plugin window's interface loaded. Closing
	-- the window unloads it, and its components must not be written to after that
	-- (PrettyUI checks the same way before touching its own).
	local function loaded()
		local interfaceID = summary and summary.interfaceID
		if interfaceID == nil then
			return summary ~= nil
		end
		local ok, iface = pcall(function()
			return ui.Interfaces:GetInterface(interfaceID)
		end)
		return ok and iface ~= nil
	end

	-- Keep the summary and the toggles in step with changes made elsewhere.
	local function refresh()
		if not view then
			return
		end
		if not loaded() then
			-- The window was closed: forget it (nothing left to destroy). The next
			-- ContentLayerReady mounts a fresh one.
			view, summary, overlayToggle, layoutCombo, alarmToggle = nil, nil, nil, nil, nil
			opacityText, opacitySlider, columnText, columnSlider, columnDisabled = nil, nil, nil, nil, nil
			return
		end
		if summary then
			summary.content = summaryText()
		end
		if overlayToggle and overlayToggle:IsSelected("overlay") ~= app.overlaySettings.visible then
			overlayToggle:SetSelected("overlay", app.overlaySettings.visible, false) -- no onChange
		end
		local header = app.overlaySettings.showHeader ~= false
		if overlayToggle and overlayToggle:IsSelected("header") ~= header then
			overlayToggle:SetSelected("header", header, false)
		end
		local manual = app.overlaySettings.manualHeight == true
		if overlayToggle and overlayToggle:IsSelected("height") ~= manual then
			overlayToggle:SetSelected("height", manual, false)
		end
		local master = app.overlaySettings.masterAlarms == true
		if alarmToggle and alarmToggle:IsSelected("master") ~= master then
			alarmToggle:SetSelected("master", master, false)
		end
		if opacityText and opacitySlider and opacitySlider:GetValue() ~= app.overlaySettings.opacity then
			opacitySlider:SetValue(app.overlaySettings.opacity, false) -- no onChange
			opacityText.content = opacityLabel()
		end
		-- The layout, when it was picked from the overlay's header menu.
		local layoutID = layoutIDs[app.overlaySettings.layout] or 1
		if layoutCombo and layoutCombo:GetSelectedID() ~= layoutID then
			layoutCombo:Select(layoutID, false) -- no onChange
		end
		if columnText and columnSlider and columnSlider:GetValue() ~= columnStop() then
			columnSlider:SetValue(columnStop(), false) -- no onChange
			columnText.content = columnLabel()
		end
		syncColumnSlider()
	end

	return { mount = mount, refresh = refresh, destroy = destroy }
end

return M
