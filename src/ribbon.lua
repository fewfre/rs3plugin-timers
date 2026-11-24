-- src/ribbon.lua — Content for the client's plugin window (ribbon icon).
--
-- "hasRibbonIcon": true gives the plugin a ribbon icon; clicking it opens the
-- client's Plugins window and fires Event.ContentLayerReady with the layer to
-- fill. Following PrettyUI's ContentLayer pattern, a SimpleView is mounted on
-- event.component (destroying the previous one on each remount). It is the
-- way back to a hidden overlay, and a second place to add timers.

local Overlay = require("src/overlay") -- for the layout choices and their tooltip
local store = require("src/store") -- for the opacity slider's step
local textfit = require("src/textfit") -- to size the column width label

local M = {}

-- app fields used:
--   timers, Timers, overlaySettings
--   actions: openEditor(nil), setOverlayVisible(bool), fitOverlayWidth(), resetOverlayPosition(),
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
	local fitButton ---@type prettyui.SimpleButton?
	local fitDisabled -- whether fitButton was last disabled (it needs the overlay shown)
	local columnIcon ---@type ui.Sprite? the info icon after columnText's text (goes with the view)
	local fitIcon ---@type ui.Sprite? the info icon right of fitButton (goes with the view)
	local fitTip ---@type prettyui.Tooltip? on fitIcon: what Auto-fit does, or why it's greyed out
	local infoTips = {} ---@type prettyui.Tooltip[] on columnText, columnIcon and fitIcon; destroyed with the window
	local viewInterfaceID -- the plugin window's interface, read at mount while it was loaded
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
		-- Kept short: the plugin window is narrow, and the info icon goes after it.
		return "Column width: " .. (w > 0 and tostring(w) .. " px" or "Full")
	end
	-- Greyed out unless the column list is the layout.
	local function syncColumnSlider()
		local disabled = app.overlaySettings.layout ~= "list"
		if columnSlider and columnDisabled ~= disabled then
			columnSlider:SetDisabled(disabled)
			columnDisabled = disabled
		end
	end

	-- Descriptions under the controls, read as secondary to the labels and values:
	-- a muted tan (Menu Entry Swapper's hint colour) in Museo Sans 11, the size
	-- Farming Timer and GE Price Library use for secondary text.
	local HINT_COLOUR = 0x9C9078FF
	local HINT_FONT = id.Font.MUSEO_SANS_11PT_REGULAR
	local function addHint(v, text)
		return v:AddText({ text = text, colour = HINT_COLOUR, font = HINT_FONT })
	end

	local FIT_TIP = "Size the overlay's width to its timers: Row and Row (compact) fit every"
		.. " card on one line, Column list one column per timer at its column width, or,"
		.. " as one column, the longest name in full. If that's wider than the screen,"
		.. " the timers are split evenly over the fewest lines that fit."
	local FIT_TIP_DISABLED = "Disabled while the overlay is hidden: show it with the \"Show timers overlay\" checkbox above."
	-- Greyed out while the overlay isn't shown (it measures the overlay as built). A
	-- disabled button shows no tooltip, so the info icon beside it says why.
	local function syncFitButton()
		local disabled = not app.overlayShown()
		if fitButton and fitDisabled ~= disabled then
			fitButton:SetDisabled(disabled)
			fitDisabled = disabled
			if fitTip then
				fitTip:SetText(disabled and FIT_TIP_DISABLED or FIT_TIP)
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

	-- The tooltips on the column width label and the info icons. Tooltip:Destroy only
	-- touches its target while its window is loaded, so it's safe after the client
	-- has closed the window too.
	local function dropTips()
		for _, tip in ipairs(infoTips) do
			tip:Destroy()
		end
		infoTips = {}
		columnIcon, fitIcon, fitTip = nil, nil, nil
	end

	-- The info icon sits just after the column width label's text, which changes
	-- as the slider moves: placed by hand (not by PrettyUI's flow, which places an
	-- inline control once, after the text as it was then).
	local ICON_SIZE = 17 -- the game's 21 px info icon, a little smaller
	local function placeColumnIcon()
		if not (columnIcon and columnText) then
			return
		end
		local text = columnText.content or ""
		local w = textfit.width(text) or #text * 7
		columnIcon:SetPos(math.floor((columnText.x or 0) + w + 6),
			math.floor((columnText.y or 0) + ((columnText.height or 24) - ICON_SIZE) / 2))
	end
	-- Auto-fit's info icon, just right of the button (placed by hand, like the column one).
	local function placeFitIcon()
		local root = fitButton and fitButton.root
		if not (fitIcon and root) then
			return
		end
		fitIcon:SetPos(math.floor((root.x or 0) + (root.width or 0) + 6),
			math.floor((root.y or 0) + ((root.height or 24) - ICON_SIZE) / 2))
	end
	local function infoIcon(v)
		local icon = prettyui.NewComponent(ui.Sprite, v.content)
		icon.spriteID = id.Sprite.RS3_ICON_INFO_21PX_2
		icon:SetSize(ICON_SIZE, ICON_SIZE)
		return icon
	end

	-- Forget the window and its controls (and drop the tooltips we attached).
	local function forget()
		dropTips()
		view, summary, overlayToggle, layoutCombo, alarmToggle = nil, nil, nil, nil, nil
		opacityText, opacitySlider, columnText, columnSlider, columnDisabled = nil, nil, nil, nil, nil
		fitButton, fitDisabled, viewInterfaceID = nil, nil, nil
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
	local function mount(event)
		destroy()
		local parent = event.component
		viewInterfaceID = parent.interfaceID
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
		addHint(v, "Timers keep counting while you are logged out. Allow chat access for an exact"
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
					.. " here and show or hide the overlay with the checkbox above.",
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
		local columnHelp = "Column list only. The overlay splits its timers into the number of columns"
			.. " that keeps each closest to this width (not under " .. store.COLUMN_MIN .. "), sharing"
			.. " the width evenly, so they come out near it rather than exactly at it. Slide to"
			.. " the end (Full) for one column."
		-- The label, with the game's info icon just after its text: hover either for
		-- what the slider does. Not on the slider itself: its tooltip only shows in
		-- the gaps between its parts, which take the hover themselves.
		columnText = v:AddText(columnLabel())
		columnIcon = infoIcon(v)
		placeColumnIcon()
		infoTips = {
			prettyui.Tooltip.attach(columnText, v.content, columnHelp),
			prettyui.Tooltip.attach(columnIcon, v.content, columnHelp),
		}
		columnSlider = v:AddSlider({
			min = store.COLUMN_MIN,
			max = store.COLUMN_ONE_STOP,
			step = store.COLUMN_STEP,
			value = columnStop(),
			onChange = app.defer(function(_, value)
				actions.setOverlayColumnWidth(value)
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
		addHint(v, "Unlock the game's interface to resize the overlay or drag it by its header. Alt-drag moves it either way.")
		-- What it does on the info icon beside it, not the button: greyed out, the
		-- button shows no tooltip, and the icon then says why.
		fitButton = v:AddSimpleButton("Auto-fit width", app.defer(function()
			actions.fitOverlayWidth()
		end))
		fitIcon = infoIcon(v)
		placeFitIcon()
		fitTip = prettyui.Tooltip.attach(fitIcon, v.content, FIT_TIP)
		infoTips[#infoTips + 1] = fitTip
		fitDisabled = false
		syncFitButton()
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
			tooltip = "0 keeps a popup open until you close it.",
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
		addHint(v, "Drag a popup by its title bar to move it (with game UI unlocked).")
		v:AddSimpleButton("Show test popup", app.defer(function()
			actions.showTestPopup()
		end))
		v:AddSimpleButton("Reset popup position", app.defer(function()
			actions.resetPopupPosition()
		end))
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
		placeColumnIcon() -- also follows the label should the view's flow move it
		placeFitIcon()
		syncColumnSlider()
		syncFitButton()
	end

	return { mount = mount, refresh = refresh, destroy = destroy }
end

return M
