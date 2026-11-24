-- src/editor.lua — The add/edit timer window (PrettyUI Window).
--
-- A titled, draggable PrettyUI Window centred on the plugin build layer. Mirrors
-- Alt1's TimerEditForm: name, hours + minutes, notify, alarm sound (previewed
-- when picked), Save / Cancel. PrettyUI has no way to clear a window's content,
-- so each open builds a fresh window and closing destroys it.

local InfoIcon = require("src/info_icon")

local M = {}

local MIN_WIDTH = 340
-- Built this tall (so no scrollbar shows while the form is laid out), then
-- shrunk to fit its content.
local BUILD_HEIGHT = 700
-- PrettyUI 1.3.0 Window: title bar 32, bottom border 8.
local TITLE_BAR, BOTTOM_BORDER = 32, 8
local ERROR_COLOUR = 0xFF6A5AFF
local WARN_COLOUR = 0xE0A040FF -- the missing-alarm note
local NAME_MAX = 24
-- PrettyUI 1.3.0 layout: window border 8 and flow padding 14 on each side. (No
-- scrollbar: the window fits its content.)
local SIDES = 2 * 8 + 2 * 14
local BUTTON_GAP = 8
local FLOW_GAP = 8 -- PrettyUI's gap between items on a flow row
local LABEL_W = 64 -- "Hours" / "Minutes" labels
local HOOK_ID = "persistenttimers-editor"

-- A FancyButton's width, as PrettyUI computes it (Cinzel text + 25 px segments +
-- end caps); a rough estimate if getSize isn't there.
local function fancyWidth(label)
	local getSize = prettyui.FancyButton and prettyui.FancyButton.getSize
	if getSize then
		local ok, width = pcall(getSize, label)
		if ok and type(width) == "number" then
			return width
		end
	end
	return 50 + math.ceil((#label * 9 + 24) / 25) * 25
end

-- app fields used:
--   Timers, sound, layer() -> parent
--   actions: saveTimer(timer?, fields)  fields = { name, length, notify, pulse, sound? }
function M.create(app)
	local Timers = app.Timers
	local sound = app.sound

	local window ---@type prettyui.Window?
	local editing = nil -- the timer being edited, nil when adding

	local function destroy()
		sound.stopPreview()
		if window then
			local w = window
			window = nil
			editing = nil
			w:Destroy()
		end
	end

	-- Open the editor: `timer` to edit it, nil to add a new one.
	local function open(timer)
		destroy()
		local layer = app.layer()
		if not layer then
			return
		end
		editing = timer

		-- Wide enough for the two buttons side by side ("Add timer" + "Cancel"
		-- overflow 340). Sized for the longer label in both modes, so adding and
		-- editing open the same window.
		local saveLabel = timer and "Save" or "Add timer"
		local widest = math.max(fancyWidth("Save"), fancyWidth("Add timer"))
		local width = math.max(MIN_WIDTH, widest + BUTTON_GAP + fancyWidth("Cancel") + SIDES)

		local w = prettyui.Window.new(layer, {
			categoryID = "auto",
			title = timer and "EDIT TIMER" or "ADD TIMER",
			x = -width // 2,
			y = -BUILD_HEIGHT // 2,
			xAnchor = 0.5,
			yAnchor = 0.5,
			width = width,
			height = BUILD_HEIGHT,
			scrollable = true,
			destroyOnClose = true,
			onClose = function()
				-- The close button (or Close()) destroys the window itself.
				-- Runs as PrettyUI: clear our state here, and stop the preview (a
				-- client call) from our own next tick.
				window = nil
				editing = nil
				app.defer(sound.stopPreview)()
			end,
		})
		window = w

		-- 0 shows as a placeholder (greyed, gone once typing starts), not as text to
		-- delete; a blank field counts as 0 (Timers.parseDuration).
		local hours, minutes = 0, 0
		if timer then
			hours, minutes = Timers.splitHM(timer.length)
		end

		w:AddText("Name")
		local nameField = w:AddTextField({
			text = timer and timer.name or "",
			placeholder = "Optional - shows the duration if blank",
			maxLength = NAME_MAX,
		})

		-- Hours in the left half, minutes in the right: each half is a label and a
		-- field, laid out in one flow row with PrettyUI's 8 px gaps between items.
		local inner = width - SIDES
		local half = (inner - FLOW_GAP) // 2
		local fieldW = half - LABEL_W - FLOW_GAP
		w:AddText({ text = "Hours", width = LABEL_W, marginTop = 8 })
		local hoursField = w:AddTextField({
			inline = true,
			width = fieldW,
			text = hours > 0 and tostring(hours) or "",
			placeholder = "0",
			filterMode = ui.InputFieldFilterMode.NUMERIC,
			maxLength = 4,
		})
		w:AddText({ text = "Minutes", inline = true, width = LABEL_W })
		local minutesField = w:AddTextField({
			inline = true,
			width = fieldW,
			text = minutes > 0 and tostring(minutes) or "",
			placeholder = "0",
			filterMode = ui.InputFieldFilterMode.NUMERIC,
			maxLength = 4,
		})
		local errorText = w:AddText({ text = "", colour = ERROR_COLOUR, maxLines = 1 })

		-- One checkbox per row, each with the game's info icon just after its label
		-- carrying what it does (not on the checkbox: hovering to toggle it would show
		-- the tooltip in the way). The window owns the icons and their tooltips.
		-- src/popup.lua: movable, position saved.
		local notify = InfoIcon.checkbox(w,
			{ text = "Popup when finished", value = "notify", selected = timer ~= nil and timer.notify },
			"Shows a popup with the timer's name when it finishes. Drag the popup by its title"
				.. " bar to move it, or place it with 'Show test popup' in the plugin window.")
		local pulse = InfoIcon.checkbox(w,
			{ text = "Pulse when finished", value = "pulse", selected = timer ~= nil and timer.pulse },
			"The timer's bar slowly brightens and dims (once every 2 seconds) until you restart it.",
			true)

		w:AddText({ text = "Alarm sound", marginTop = 8 })
		local currentKey = timer and timer.sound or Timers.DEFAULT_SOUND
		local soundCombo = w:AddComboBox({
			entries = sound.comboEntries(currentKey),
			selectedID = sound.indexForKey(currentKey),
			maxVisibleEntries = 14, -- PrettyUI's ordered dropdown shows 8 rows by default
			onChange = app.defer(function(_, entryID)
				-- As Alt1 does; replaces the last preview. The "Missing: ..." entry
				-- previews the fallback, which is what it plays.
				sound.preview(sound.keyForIndex(entryID) or currentKey)
			end),
		})
		if sound.isMissing(currentKey) then
			-- Shown until the timer is saved with another sound.
			local fallback = sound.fallbackLabel()
			w:AddText({
				text = fallback
						and ("This alarm is no longer available. Until you pick another, it plays " .. fallback .. ".")
					or "This alarm is no longer available, so it plays nothing. Pick another.",
				colour = WARN_COLOUR,
			})
		end
		-- Two changes to PrettyUI 1.3.0's ordered combo box, through its internals
		-- (each skipped if they aren't there):
		--   * keep the list open after a pick, so sounds can be previewed one after another;
		--   * filter it with a single rebuild (below).
		local comboInternals = soundCombo --[[@as table]]
		local list = comboInternals.dropdown
		-- Opening the list re-runs its type-to-filter, which in PrettyUI 1.3.0 shows
		-- or hides entries one at a time, and every change rebuilds all the rows: with
		-- this many sounds that's thousands of components per open, which froze the
		-- game and hit the client's 1-second limit. Same filter, one rebuild, and none
		-- when nothing changed (a plain open). Runs as PrettyUI: standard library only.
		if type(list) == "table" and list.entriesByID and list._RebuildRows and comboInternals._Filter then
			comboInternals._Filter = function(self, value)
				local query = string.lower(tostring(value or ""))
				local changed = false
				for _, entry in ipairs(self.entries) do
					local visible = query == "" or string.find(string.lower(entry.label), query, 1, true) ~= nil
					entry.visible = visible
					local row = list.entriesByID[entry.id]
					if row and row.visible ~= visible then
						row.visible = visible
						if not visible then
							row.selected = false
						end
						changed = true
					end
				end
				if changed then
					list:_RebuildRows()
				end
				local selected = self.selectedID and self.entriesByID[self.selectedID]
				if selected and selected.visible then
					list:SetSelected(self.selectedID, true, false)
				end
				list:SetScrollPosition(0)
				self:_LayoutDropdown()
			end
		end
		-- Keep it open: PrettyUI closes the list from the handler it gives it for entry
		-- clicks (select, then close); swap in one that only selects. It closes with its
		-- arrow button, Escape, or a click elsewhere (below).
		if type(list) == "table" and list._onEntryClick and comboInternals.Select then
			-- Runs as PrettyUI: only upvalues. Select fires onChange (deferred above)
			-- with its default event type, SELECTED, as the original did.
			list._onEntryClick = function(_, entryID)
				comboInternals:Select(entryID, true)
			end
		end
		-- Close on a click elsewhere in this window. The client has no global click
		-- event, only clicks on components, and PrettyUI only closes the list when its
		-- text field loses focus (which a pick from the list already did). So while the
		-- list is open, a transparent layer covers the window (a child of it, so it can't
		-- cover anything else, other plugins included, and goes with the window); the
		-- list, on the layer above the window, stays clickable. A click on the layer
		-- closes the list and does nothing else. Made here, in our own context; shown
		-- and hidden from PrettyUI's _Open/_Close, which run as PrettyUI (upvalues and
		-- method calls only).
		if type(list) == "table" and list.root and comboInternals._Open and comboInternals._Close then
			local catcher = prettyui.NewComponent(ui.Layer, w.root)
			catcher:SetPos(0, 0)
			catcher:SetSize(0, 0, 1.0, 1.0) -- all of the window
			catcher.clickthrough = false
			catcher.hidden = true
			catcher:Subscribe(ui.Hook.ONCLICK, HOOK_ID, function()
				comboInternals:_Close()
				return true
			end)
			local openList, closeList = comboInternals._Open, comboInternals._Close
			comboInternals._Open = function(self, clearInput)
				openList(self, clearInput)
				if self.open then
					catcher.hidden = false
					catcher:MoveToFront()
					list.root:MoveToFront() -- the list (on the layer, over the window) stays on top
				end
			end
			comboInternals._Close = function(self)
				closeList(self)
				catcher.hidden = true
			end
			-- PrettyUI can also hide the list without _Close: the window re-syncs its
			-- overlays (on show, move, scroll) and hides the list while its field is
			-- out of view. Follow the list's own visibility there too, so the catcher
			-- is never up without the list (it would eat a click for nothing).
			local overlays = (w --[[@as table]]).overlays
			local entry = type(overlays) == "table" and overlays[list.root]
			if type(entry) == "table" and type(entry.isVisible) == "function" then
				local listVisible = entry.isVisible
				entry.isVisible = function()
					local visible = listVisible()
					catcher.hidden = not visible
					return visible
				end
			end
		end

		-- Save and Cancel run a tick after the click (app.defer). By then this window
		-- may be gone (closed, or destroyed because its timer was deleted), and a stale
		-- save must not run: with `editing` cleared it would add a new timer.
		local function current()
			return window == w
		end

		local function save()
			if not current() then
				return
			end
			local length, problem = Timers.parseDuration(hoursField:GetText(), minutesField:GetText())
			if not length then
				errorText.content = problem
				return
			end
			app.actions.saveTimer(timer, {
				name = Timers.cleanName(nameField:GetText()) or "",
				length = length,
				notify = notify:IsSelected("notify"),
				pulse = pulse:IsSelected("pulse"),
				-- nil (unreadable selection) keeps the timer's current sound
				sound = sound.keyForIndex(soundCombo:GetSelectedID()),
			})
			-- Close (destroyOnClose) rather than Destroy: it is PrettyUI's own path
			-- for closing a window from one of its buttons.
			w:Close()
		end

		-- Button and onChange callbacks run as PrettyUI, so they go through app.defer
		-- (main.lua). onClose stays direct: it only clears locals and stops the preview.
		-- Fixed width, so "Save" fills the same space as "Add timer" (the window is
		-- sized for that).
		w:AddFancyButton(saveLabel, app.defer(save), { variant = "positive", marginTop = 12, width = widest })
		w:AddFancyButton("Cancel", app.defer(function()
			if current() then
				w:Close()
			end
		end), { inline = true })

		-- Fit the window to the form (PrettyUI keeps contentHeight up to date as
		-- things are added), at most the screen's height, and centre it again.
		-- SetPos then SetSize: PrettyUI's drag bounds keep a bare SetPos from sticking.
		local fit = (w.contentHeight or BUILD_HEIGHT) + TITLE_BAR + BOTTOM_BORDER
		local height = math.min(fit, (layer.height or fit) - 20)
		w.root:SetPos(-width // 2, -height // 2, 0.5, 0.5)
		w:SetSize(width, height)
		w:Show()
	end

	return {
		open = open,
		destroy = destroy,
		-- True while the editor is open on this timer.
		isEditing = function(timer)
			return window ~= nil and editing == timer
		end,
	}
end

return M
