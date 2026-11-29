-- src/ui/editor.lua — The add/edit timer window (PrettyUI Window).
--
-- A titled, draggable PrettyUI Window centred on the plugin build layer, based on
-- Alt1's TimerEditForm: the name, the time (hours, minutes, seconds), what happens
-- at the finish, the alarm (previewed when picked), the bar colours, and Save /
-- Cancel. PrettyUI has no way to clear a window's content, so each open builds a
-- fresh window and closing destroys it.

local Timers = require("src/timers")
local sound = require("src/sound/controller")
local activity = require("src/triggers/activity")
local InfoIcon = require("src/ui/info_icon")
local textfit = require("src/ui/textfit")
local Colour = require("src/ui/colour")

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
local LABEL_W = 64 -- "Running" / "Finished" labels
-- The HH / MM / SS fields: PrettyUI 1.3.x TextField margins (8 each side), a few
-- px for the caret, and a width to use if the font can't be measured.
local FIELD_MARGIN, CARET_ROOM, FIELD_W = 8, 4, 48
local FIELD_H = 30 -- PrettyUI 1.3.x TextField's default height
local LABEL_GAP = 6 -- after "Time", on top of the flow's 8 px gap
local HOOK_ID = "persistenttimers-editor"
local SWATCH = 24 -- colour picker button (PrettyUI's default size)
local SPEAKER = 16 -- the speaker before "Alarm sound" (as on compact overlay cells)
local SPEAKER_SPRITE = id.Sprite.RS3_AUDIO_OPTION_ICONS_5

-- "RRGGBB" as an opaque 0xRRGGBBAA for a colour picker, and back.
local pickerValue, pickerHex = Colour.rgba, Colour.hex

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

-- "Time", then HH : MM : SS in one flow row of `w`, filled from `timer` (nil: blank).
-- Returns the three fields.
local function addTimeRow(w, timer)
	-- 0 shows as the placeholder (HH, MM, SS: greyed, gone once typing starts),
	-- not as text to delete; a blank field counts as 0 (Timers.parseDuration).
	local hours, minutes, seconds = 0, 0, 0
	if timer then
		hours, minutes, seconds = Timers.toHMS(timer.length)
	end

	-- Every field is wide enough for three digits (hours take three), with
	-- PrettyUI's 8 px margins inside.
	local fieldW = math.max(textfit.width("000") or 0, textfit.width("MM") or 0) + 2 * FIELD_MARGIN + CARET_ROOM
	if fieldW <= 2 * FIELD_MARGIN + CARET_ROOM then
		fieldW = FIELD_W -- the font couldn't be measured
	end
	local colonW = textfit.width(":") or 4
	local function timeField(value, placeholder, maxLength, first)
		if not first then
			w:AddText({ text = ":", inline = true, width = colonW, height = FIELD_H })
		end
		-- Minutes and seconds as two digits ("1 : 05 : 00" reads as a time).
		local text = value > 0 and (first and tostring(value) or string.format("%02d", value)) or ""
		local field = w:AddTextField({
			inline = true,
			width = fieldW,
			text = text,
			placeholder = placeholder,
			filterMode = ui.InputFieldFilterMode.NUMERIC,
			maxLength = maxLength,
		})
		-- The placeholder centred: it follows the text's alignment, but the typed
		-- value and caret stay left (seen in the client, Nov 2026). Centring those by
		-- hand (margins kept up while typing) is glitchy; they'll follow if PrettyUI
		-- or the client ever centres them. Guarded.
		local input = field.root
		if input then
			pcall(function()
				input.text.alignHorizontal = ui.AlignMode.CENTRE
			end)
		end
		return field
	end
	-- The label and colons as tall as the fields, so they're centred on them
	-- (PrettyUI centres text in its box, 24 px by default); the label as wide as
	-- its text plus a little, then the row's usual 8 px gap.
	w:AddText({
		text = "Time",
		width = (textfit.width("Time") or 34) + LABEL_GAP,
		height = FIELD_H,
		marginTop = 8,
	})
	local hoursField = timeField(hours, "HH", 3, true)
	local minutesField = timeField(minutes, "MM", 2)
	local secondsField = timeField(seconds, "SS", 2)
	return hoursField, minutesField, secondsField
end

-- PrettyUI 1.3.0's ordered combo box (the alarm sounds), changed through its
-- internals: `combo`, and `list`, its dropdown. Each change is skipped if what it
-- needs isn't there.

-- Opening the list re-runs its type-to-filter, which in PrettyUI 1.3.0 shows or
-- hides entries one at a time, and every change rebuilds all the rows: with this
-- many sounds that's thousands of components per open, which froze the game and
-- hit the client's 1-second limit. Same filter, one rebuild, and none when nothing
-- changed (a plain open). Runs as PrettyUI: standard library only.
local function filterInOneRebuild(combo, list)
	if not (list.entriesByID and list._RebuildRows and combo._Filter) then
		return
	end
	combo._Filter = function(self, value)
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

-- Emptying the field after typing shows the whole list again. PrettyUI 1.3.3
-- skips the field's content events for text it set itself, queueing that text
-- (`_pendingInputContents`) until its event comes. Opening the list empties the
-- field and queues "", but that event seems not to come in the client: the ""
-- stays queued, and the player's own empty field is later skipped as it, so the
-- list stays filtered (seen in the client, Nov 2026). Events come in order, so
-- once the player's own text arrives (a _Filter call outside _Open), anything
-- still queued is never coming: drop it. Runs as PrettyUI: upvalues only.
local function dropStaleEchoes(combo)
	if not (combo._Filter and combo._Open and type(combo._pendingInputContents) == "table") then
		return
	end
	local filter, open = combo._Filter, combo._Open
	local opening = false
	combo._Filter = function(self, value)
		if not opening then
			self._pendingInputContents = {}
		end
		filter(self, value)
	end
	combo._Open = function(self, clearInput)
		opening = true
		local ok, err = pcall(open, self, clearInput)
		opening = false -- also after an error, or the clearing would stop for good
		if not ok then
			error(err, 0)
		end
	end
end

-- Keep the list open after a pick, so sounds can be previewed one after another.
-- PrettyUI closes the list from the handler it gives it for entry clicks (select,
-- then close); swap in one that only selects. It closes with its arrow button,
-- Escape, or a click elsewhere (closeOnClickElsewhere).
local function keepOpenAfterPick(combo, list)
	if not (list._onEntryClick and combo.Select) then
		return
	end
	-- Runs as PrettyUI: only upvalues. Select fires onChange (deferred) with its
	-- default event type, SELECTED, as PrettyUI's own handler does.
	list._onEntryClick = function(_, entryID)
		combo:Select(entryID, true)
	end
end

-- Close the list on a click elsewhere in the window `w`. The client has no global
-- click event, only clicks on components, and PrettyUI only closes the list when
-- its text field loses focus (which a pick from the list already did). So while the
-- list is open, a transparent layer covers the window (a child of it, so it can't
-- cover anything else, other plugins included, and goes with the window); the
-- list, on the layer above the window, stays clickable. A click on the layer closes
-- the list and does nothing else. Made here, in our own context; shown and hidden
-- from PrettyUI's _Open/_Close, which run as PrettyUI (upvalues and method calls
-- only).
local function closeOnClickElsewhere(combo, list, w)
	if not (list.root and combo._Open and combo._Close) then
		return
	end
	local catcher = prettyui.NewComponent(ui.Layer, w.root)
	catcher:SetPos(0, 0)
	catcher:SetSize(0, 0, 1.0, 1.0) -- all of the window
	catcher.clickthrough = false
	catcher.hidden = true
	catcher:Subscribe(ui.Hook.ONCLICK, HOOK_ID, function()
		combo:_Close()
		return true
	end)
	local openList, closeList = combo._Open, combo._Close
	combo._Open = function(self, clearInput)
		openList(self, clearInput)
		if self.open then
			catcher.hidden = false
			catcher:MoveToFront()
			list.root:MoveToFront() -- the list (on the layer, over the window) stays on top
		end
	end
	combo._Close = function(self)
		closeList(self)
		catcher.hidden = true
	end
	-- PrettyUI can also hide the list without _Close: the window re-syncs its
	-- overlays (on show, move, scroll) and hides the list while its field is out of
	-- view. Follow the list's own visibility there too, so the catcher is never up
	-- without the list (it would eat a click for nothing).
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

-- An XP timer's skill list: each skill's icon beside its name, from the cache's
-- BP3_MISSION_ICON_SKILL_ sprites (one style, every skill); the key, except where
-- the game's name for the skill differs.
local SKILL_SPRITES = { HITPOINTS = "CONSTITUTION" }

-- A skill's icon (a sprite number), or nil if the client doesn't know the name.
local function skillSprite(key)
	local name = "BP3_MISSION_ICON_SKILL_" .. (SKILL_SPRITES[key] or key)
	local ok, value = pcall(function()
		return id.Sprite[name]
	end)
	return ok and math.type(value) == "integer" and value > 0 and value or nil
end

-- Put the skills' icons on the skill list's rows (entry i is Timers.SKILLS[i]).
-- The combo passes only labels on to its list, so they're set on the list itself
-- (PrettyUI 1.3.x internals: `dropdown`, its `entriesByID`, which its rows are
-- drawn from with a 16 px icon each, and _RebuildRows), with one rebuild for all;
-- List:SetEntryIcon would rebuild every row for each. Skipped if they aren't there.
local function addSkillIcons(combo)
	local list = (combo --[[@as table]]).dropdown
	if type(list) ~= "table" or type(list.entriesByID) ~= "table" or type(list._RebuildRows) ~= "function" then
		return
	end
	local any = false
	for i, skill in ipairs(Timers.SKILLS) do
		local entry = list.entriesByID[i]
		local sprite = type(entry) == "table" and skillSprite(skill.key)
		if sprite then
			entry.icon = sprite
			any = true
		end
	end
	if any then
		list:_RebuildRows()
	end
end

-- app fields used:
--   layer() -> parent, settings (the default colours), defer(fn)
--   actions: saveTimer(timer?, fields)
--     fields = { name, length, notify, pulse, repeats, repeatSound, buffBar?,
--                fillColour?, doneColour?, sound?, xpSkill? } (Timers.applyEdit)
function M.create(app)
	local window ---@type PrettyUI.Window?
	local editing = nil -- the timer being edited, or the preset being added; nil when adding a blank one

	local function destroy()
		sound.stopPreview()
		if window then
			local w = window
			window = nil
			editing = nil
			w:Destroy()
		end
	end

	-- Open the editor: `timer` to edit it, nil to add a new one; with `adding`,
	-- `timer` is a preset to add (not in the list yet), its fields filled in.
	local function open(timer, adding)
		destroy()
		local layer = app.layer()
		if not layer then
			return
		end
		editing = timer

		-- Wide enough for the two buttons side by side ("Add timer" + "Cancel"
		-- overflow 340). Sized for the longer label in both modes, so adding and
		-- editing open the same window.
		local isNew = timer == nil or adding == true
		local saveLabel = isNew and "Add timer" or "Save"
		local widest = math.max(fancyWidth("Save"), fancyWidth("Add timer"))
		local width = math.max(MIN_WIDTH, widest + BUTTON_GAP + fancyWidth("Cancel") + SIDES)

		local w = prettyui.Window.new(layer, {
			categoryID = "auto",
			title = isNew and "ADD TIMER" or "EDIT TIMER",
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

		w:AddText("Name")
		local nameField = w:AddTextField({
			text = timer and timer.name or "",
			placeholder = "Optional - shows the duration if blank",
			maxLength = NAME_MAX,
		})

		local hoursField, minutesField, secondsField = addTimeRow(w, timer)
		if timer and timer.restartOn == "activity" then
			-- A logout timer (the plugin window's "Add logout timer", src/triggers/activity.lua).
			-- The player's current idle logout length, so they can check the timer's.
			local logoutMinutes = activity.logoutMinutes()
			local current = logoutMinutes and ("Yours is currently " .. logoutMinutes .. " minutes.")
				or "Yours couldn't be read right now."
			w:AddText("Starts over whenever you click, press a key, or move the mouse over the"
				.. " game, so it finishes before the game's idle logout (5 to 15 minutes). "
				.. current)
		end
		-- An XP timer (the plugin window's "Add XP timer", src/triggers/xp.lua): the
		-- skill whose XP restarts it, or any (entry 0; the rest are Timers.SKILLS).
		local skillCombo ---@type PrettyUI.ComboBox?
		if timer and timer.restartOn == "xp" then
			w:AddText("Starts over whenever you gain XP in the skill below (or any skill), so it"
				.. " finishes once you have gone this long without any.")
			w:AddText({ text = "Skill", marginTop = 4 })
			local entries, selected = { { label = "Any skill", id = 0, order = 0 } }, 0
			for i, skill in ipairs(Timers.SKILLS) do
				entries[#entries + 1] = { label = skill.label, id = i, order = i }
				if skill.key == timer.xpSkill then
					selected = i
				end
			end
			-- `order` keeps "Any skill" first and the skills A to Z, as listed.
			skillCombo = w:AddComboBox({ entries = entries, selectedID = selected, maxVisibleEntries = 14 })
			addSkillIcons(skillCombo)
			-- Typing filters it in one rebuild (emptied, the whole list again), and a
			-- click elsewhere closes it, as the alarm list does (below).
			local skillInternals = skillCombo --[[@as table]]
			if type(skillInternals.dropdown) == "table" then
				filterInOneRebuild(skillInternals, skillInternals.dropdown)
				dropStaleEchoes(skillInternals)
				closeOnClickElsewhere(skillInternals, skillInternals.dropdown, w)
			end
		end
		local errorText = w:AddText({ text = "", colour = ERROR_COLOUR, maxLines = 1 })

		-- One checkbox per row, each with the game's info icon just after its label
		-- carrying what it does (not on the checkbox: hovering to toggle it would show
		-- the tooltip in the way). The window owns the icons and their tooltips.
		-- Repeat (made below) isn't offered for a logout or XP timer: what it watches
		-- restarts it. A repeating timer never stays finished, so ticking Repeat greys
		-- out Pulse and the buff bar (their ticks kept, for if it's unticked).
		local pulse, buffBox, buffRadio ---@type PrettyUI.CheckboxButton?, PrettyUI.CheckboxButton?, PrettyUI.RadioButton?
		local repeatBox ---@type PrettyUI.CheckboxButton|false
		local function greyForRepeat()
			-- Runs as PrettyUI too (repeatBox's onChange): upvalues and methods only.
			local on = repeatBox and repeatBox:IsSelected("repeats") or false
			for _, control in ipairs({ pulse, buffBox, buffRadio }) do
				if control then
					control:SetDisabled(on) -- both are SelectionButtons (1.3.x source)
				end
			end
		end
		repeatBox = not (timer and timer.restartOn) and InfoIcon.checkbox(w,
			{ text = "Repeat", value = "repeats", selected = timer ~= nil and timer.repeats },
			"Starts again as soon as it finishes (after its alarm and popup), so it never shows as"
				.. " finished. It keeps its rhythm: rounds that end while you're logged out count, and"
				.. " it carries on in the one it would be in by now.",
			false, { onChange = greyForRepeat })
		local notify = InfoIcon.checkbox(w,
			{ text = "Popup when finished", value = "notify", selected = timer ~= nil and timer.notify },
			"Shows a popup with the timer's name when it finishes. Drag the popup by its title"
				.. " bar to move it, or place it with 'Show test popup' in the plugin window.")
		pulse = InfoIcon.checkbox(w,
			{ text = "Pulse when finished", value = "pulse", selected = timer ~= nil and timer.pulse },
			"The timer's bar slowly brightens and dims (once every 2 seconds) until you restart it;"
				.. " a bright finished colour dims a little instead. Every pulsing timer keeps in step.")
		-- The game's buff bar or debuff bar, chosen on the same row, after the info
		-- icon, and only shown while it's ticked (on its own row it would leave a gap:
		-- PrettyUI's flow can't take a row out).
		local buffKind = timer and timer.buffBar
		buffBox = InfoIcon.checkbox(w,
			{ text = "Show in buff bar", value = "buff", selected = buffKind ~= nil },
			"When the timer finishes, puts a timer icon labelled DONE in the game's buff bar or"
				.. " debuff bar until you restart it, with the timer's name in the icon's tooltip. A"
				.. " buff's border is the timer's finished colour; a debuff's is always red. With"
				.. " 'Pulse when finished', the icon's background pulses too.",
			true,
			{
				-- Runs as PrettyUI: upvalues only.
				onChange = function()
					if buffRadio and buffRadio.root and buffBox then
						buffRadio.root.hidden = not buffBox:IsSelected("buff")
					end
				end,
			})
		buffRadio = w:AddRadioButton({
			{ text = "Buff", value = "buff" },
			{ text = "Debuff", value = "debuff" },
		}, {
			inline = true, -- on the checkbox's row, and the two choices side by side
			selectedValue = buffKind or "buff",
		})
		if buffRadio.root then
			buffRadio.root.hidden = buffKind == nil
		end
		greyForRepeat()

		-- The game's speaker (as on the overlay's stop buttons) before the label, for
		-- looks: the label starts the row past it, and the icon goes inline at the
		-- row's left edge (the flow's padding, read from the line above), centred on
		-- the label's 24 px.
		-- Seen in the client (Nov 2026).
		local pad = errorText.x or 14
		w:AddText({ text = "Alarm sound", marginTop = 8, x = pad + SPEAKER + 6 })
		local speaker = w:AddSprite(SPEAKER_SPRITE, { inline = true, x = pad, size = SPEAKER,
			offsetY = (InfoIcon.TEXT_ROW - SPEAKER) // 2 })
		if speaker and speaker.root then
			speaker.root.spriteID = SPEAKER_SPRITE -- drawn by spriteID (src/ui/info_icon.lua)
		end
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
		local repeatSoundBox = InfoIcon.checkbox(w,
			{ text = "Repeat sound until dismissed", value = "repeatSound",
				selected = timer ~= nil and timer.repeatSound },
			"Once it finishes, the alarm plays again every " .. Timers.SOUND_EVERY .. " seconds until you"
				.. " restart, pause, edit or delete the timer, click its speaker button (or, compact, the"
				.. " timer), close its popup, or click the speaker by the plugin window's title. A logout or XP timer also stops it by starting over. It stops at logout.",
			true)
		-- Bar colours, while running and once finished; Default puts both back to the
		-- defaults (the plugin window's, else the built-in ones). Each picker opens its
		-- own window on the plugin layer; destroying the editor's window destroys the
		-- pickers, and their windows with them (PrettyUI 1.3.0).
		-- What each picker started at, and the colour of the timer's own then (nil:
		-- it follows the defaults). Saved untouched, a picker keeps that, so a default
		-- changed while this window is open doesn't become the timer's own colour.
		local colours = {
			fill = { start = pickerValue(Colour.fillOf(timer, app.settings)), own = timer and timer.fillColour },
			done = { start = pickerValue(Colour.doneOf(timer, app.settings)), own = timer and timer.doneColour },
		}
		w:AddText({ text = "Bar colours", marginTop = 8 })
		local fillPicker = w:AddColourPicker({
			value = colours.fill.start,
			buttonSize = SWATCH,
			windowTitle = "Running colour",
		})
		w:AddText({ text = "Running", inline = true, width = LABEL_W })
		local donePicker = w:AddColourPicker({
			inline = true,
			value = colours.done.start,
			buttonSize = SWATCH,
			windowTitle = "Finished colour",
		})
		w:AddText({ text = "Finished", inline = true, width = LABEL_W })
		w:AddSimpleButton("Default", app.defer(function()
			if window == w then
				-- Following the defaults again, whatever they are when it's saved.
				colours.fill = { start = pickerValue(Colour.fillOf(nil, app.settings)) }
				colours.done = { start = pickerValue(Colour.doneOf(nil, app.settings)) }
				fillPicker:SetValue(colours.fill.start, false)
				donePicker:SetValue(colours.done.start, false)
			end
		end), { inline = true })

		-- The alarm list: filtered with one rebuild (emptied, the whole list again), kept
		-- open after a pick so sounds can be previewed one after another, and closed by
		-- a click elsewhere in the window.
		local comboInternals = soundCombo --[[@as table]]
		local list = comboInternals.dropdown
		if type(list) == "table" then
			filterInOneRebuild(comboInternals, list)
			dropStaleEchoes(comboInternals)
			keepOpenAfterPick(comboInternals, list)
			closeOnClickElsewhere(comboInternals, list, w)
		end

		-- Save and Cancel run a tick after the click (app.defer). By then this window
		-- may be gone (closed, or destroyed because its timer was deleted), and a stale
		-- save must not run: with `editing` cleared it would add a new timer.
		local function current()
			return window == w
		end

		-- A picker's colour, or nil for the default: untouched, what the timer had;
		-- picked, the colour, unless it's the default now.
		local function ownColour(picker, started, default)
			local value = picker:GetValue()
			if value == started.start then
				return started.own
			end
			local hex = pickerHex(value)
			return hex ~= default and hex or nil
		end

		local function save()
			if not current() then
				return
			end
			local length, problem = Timers.parseDuration(hoursField:GetText(), minutesField:GetText(),
				secondsField:GetText())
			if not length then
				errorText.content = problem
				return
			end
			app.actions.saveTimer(timer, {
				name = Timers.cleanName(nameField:GetText()) or "",
				length = length,
				notify = notify:IsSelected("notify"),
				pulse = pulse:IsSelected("pulse"),
				repeats = repeatBox and repeatBox:IsSelected("repeats") or false,
				repeatSound = repeatSoundBox:IsSelected("repeatSound"),
				buffBar = buffBox and buffBox:IsSelected("buff") and buffRadio and buffRadio:GetSelectedValue() or nil,
				-- The defaults are stored as none, so they follow any change to them.
				fillColour = ownColour(fillPicker, colours.fill, Colour.fillOf(nil, app.settings)),
				doneColour = ownColour(donePicker, colours.done, Colour.doneOf(nil, app.settings)),
				-- nil (unreadable selection) keeps the timer's current sound
				sound = sound.keyForIndex(soundCombo:GetSelectedID()),
				-- An XP timer's skill (nil: any skill).
				xpSkill = skillCombo and (Timers.SKILLS[skillCombo:GetSelectedID()] or {}).key,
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
