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
local InfoIcon = require("src/ui/common/info_icon")
local textfit = require("src/ui/common/textfit")
local Colour = require("src/ui/colour")
local FancyComboBox = require("src/ui/common/fancy_combo_box")
local Hint = require("src/ui/common/hint") -- the special timers' descriptions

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

-- A row label's width: its text plus a little (then the row's usual 8 px gap).
function M.labelWidth(label)
	return (textfit.width(label) or #label * 8) + LABEL_GAP
end

-- An alarm's row labels ("Day", "Time"): one width, so the day list and the HH
-- field line up.
local function alarmLabelWidth()
	return math.max(M.labelWidth("Day"), M.labelWidth("Time"))
end

-- "Time", then HH : MM : SS in one flow row of `w`, filled from `timer` (nil: blank).
-- Returns the three fields. For an alarm (`alarm`), HH : MM UTC, its time of day:
-- returns the two.
local function addTimeRow(w, timer, alarm)
	-- 0 shows as the placeholder (HH, MM, SS: greyed, gone once typing starts),
	-- not as text to delete; a blank field counts as 0 (Timers.parseDuration). An
	-- alarm's are a time, so 00 shows as 00.
	local hours, minutes, seconds = 0, 0, 0
	if alarm then
		hours, minutes = timer.atMinute // 60, timer.atMinute % 60
	elseif timer then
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
		local text = alarm and string.format("%02d", value)
			or value > 0 and (first and tostring(value) or string.format("%02d", value)) or ""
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
		width = alarm and alarmLabelWidth() or M.labelWidth("Time"),
		height = FIELD_H,
		marginTop = 8,
	})
	local hoursField = timeField(hours, "HH", alarm and 2 or 3, true)
	local minutesField = timeField(minutes, "MM", 2)
	if alarm then
		-- What the time is in, after it: "00 : 00 UTC".
		w:AddText({ text = "UTC", inline = true, width = (textfit.width("UTC") or 30) + 4, height = FIELD_H })
		return hoursField, minutesField
	end
	local secondsField = timeField(seconds, "SS", 2)
	return hoursField, minutesField, secondsField
end

-- An alarm's day choices, Monday first: entry 0 is every day, 1 to 7 Monday to
-- Sunday (Timers' atDay: 0 is Sunday).
local DAY_NAMES = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" }
local function dayEntry(atDay)
	return atDay == nil and 0 or atDay == 0 and 7 or atDay
end
local function entryDay(entryID)
	return entryID and entryID >= 1 and entryID <= 7 and entryID % 7 or nil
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

-- app fields used:
--   layer() -> parent, settings (the default colours, repeatSoundSeconds), defer(fn)
--   actions: saveTimer(timer?, fields)
--     fields = { name, length, notify, pulse, repeats, repeatSound, buffBar?,
--                fillColour?, doneColour?, sound?, xpSkill?, atMinute?, atDay? }
--                (Timers.applyEdit)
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
		-- An alarm (the plugin window's reset presets): a time of day, not a length.
		local alarm = timer ~= nil and Timers.isAlarm(timer)
		local saveLabel = isNew and (alarm and "Add alarm" or "Add timer") or "Save"
		local widest = math.max(fancyWidth("Save"), fancyWidth("Add timer"), fancyWidth("Add alarm"))
		local width = math.max(MIN_WIDTH, widest + BUTTON_GAP + fancyWidth("Cancel") + SIDES)

		local w = prettyui.Window.new(layer, {
			categoryID = "auto",
			title = (isNew and "ADD " or "EDIT ") .. (alarm and "ALARM" or "TIMER"),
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
			-- An alarm's: what a blank name shows ("Daily reset", "Mon 07:05 UTC"), as it
			-- opened.
			placeholder = alarm and Timers.alarmLabel(timer) or "Optional - shows the duration if blank",
			maxLength = NAME_MAX,
		})

		-- An alarm's day first, then its time, each labelled on its left (the two labels
		-- one width, so the list and the HH field line up), then what it does.
		local dayCombo ---@type PrettyUI.ComboBox?
		if alarm then
			---@cast timer -nil
			local labelW = alarmLabelWidth()
			w:AddText({ text = "Day", width = labelW, height = FIELD_H, marginTop = 8 })
			local entries = { { label = "Every day", id = 0, order = 0 } }
			for i, name in ipairs(DAY_NAMES) do
				entries[#entries + 1] = { label = name, id = i, order = i }
			end
			dayCombo = FancyComboBox.add(w, { entries = entries, selectedID = dayEntry(timer.atDay),
				maxVisibleEntries = 8, inline = true, width = width - SIDES - labelW - 8 })
		end
		local hoursField, minutesField, secondsField = addTimeRow(w, timer, alarm)
		if alarm then
			Hint.add(w, "Goes off at this time every day, or once a week on the day picked. The time is"
				.. " UTC, the game's time: the daily reset is 00:00, and the weekly reset Wednesday 00:00.")
		end
		if timer and timer.kind == "logout" then
			-- A logout timer (the plugin window's "Add logout timer", src/triggers/activity.lua).
			-- The player's current idle logout length, so they can check the timer's.
			local logoutMinutes = activity.logoutMinutes()
			local current = logoutMinutes and ("Yours is currently " .. logoutMinutes .. " minutes.")
				or "Yours couldn't be read right now."
			Hint.add(w, "Starts over whenever you click, press a key, or move the mouse over the"
				.. " game, so it finishes before the game's idle logout (5 to 15 minutes). "
				.. current)
		end
		-- An XP timer (the plugin window's "Add XP timer", src/triggers/xp.lua): the
		-- skill whose XP restarts it, or any (entry 0; the rest are Timers.SKILLS).
		local skillCombo ---@type PrettyUI.ComboBox?
		if timer and timer.kind == "xp" then
			Hint.add(w, "Starts over whenever you gain XP in the skill below (or any skill), so it"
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
			skillCombo = FancyComboBox.add(w, { entries = entries, selectedID = selected, maxVisibleEntries = 14 })
			-- Each skill's icon beside its name (entry i is Timers.SKILLS[i]).
			FancyComboBox.setIcons(skillCombo, function(entryID)
				local skill = Timers.SKILLS[entryID]
				return skill and skillSprite(skill.key)
			end)
		end
		local errorText = w:AddText({ text = "", colour = ERROR_COLOUR, maxLines = 1 })

		-- One checkbox per row, each with the game's info icon just after its label
		-- carrying what it does (not on the checkbox: hovering to toggle it would show
		-- the tooltip in the way). The window owns the icons and their tooltips.
		-- Repeat (made below) isn't offered for a logout or XP timer: what it watches
		-- restarts it. An alarm always repeats: its Repeat shows ticked and greyed out,
		-- to say so. Beside it, "Show until dismissed", only while Repeat is ticked: a
		-- repeating timer (or alarm) that goes off then shows ALARM, pulses, and shows
		-- in the buff bar until dismissed (Timers.isAlerting), as a finished one does
		-- until restarted. Without it, a repeating timer never shows as finished, so
		-- Pulse and the buff bar are greyed out (their ticks kept, for if it's ticked).
		local pulse, buffBox, buffRadio ---@type PrettyUI.CheckboxButton?, PrettyUI.CheckboxButton?, PrettyUI.RadioButton?
		local repeatBox, untilBox ---@type PrettyUI.CheckboxButton|false, PrettyUI.CheckboxButton?
		local function greyForRepeat()
			-- Runs as PrettyUI too (the boxes' onChange): upvalues and methods only.
			local repeating = repeatBox and repeatBox:IsSelected("repeats") or false
			if untilBox then
				untilBox:SetDisabled(not repeating)
			end
			local held = untilBox and untilBox:IsSelected("untilDismissed") or false
			for _, control in ipairs({ pulse, buffBox, buffRadio }) do
				if control then
					control:SetDisabled(repeating and not held) -- SelectionButtons (1.3.x source)
				end
			end
		end
		repeatBox = not (timer and Timers.restartOn(timer)) and InfoIcon.checkbox(w,
			{ text = "Repeat", value = "repeats", selected = alarm or (timer ~= nil and timer.repeats) },
			alarm and ("An alarm always repeats: as soon as it goes off, it counts down to its next"
					.. " time. One that went off while you were logged out goes off once at login.")
				or ("Starts again as soon as it finishes (after its alarm and popup), so it never shows as"
					.. " finished, unless 'Show until dismissed'. It keeps its rhythm: rounds that end while"
					.. " you're logged out count, and it carries on in the one it would be in by now."),
			false, { onChange = greyForRepeat })
		if repeatBox then
			if alarm then
				repeatBox:SetDisabled(true)
			end
			untilBox = InfoIcon.checkbox(w,
				{ text = "Show until dismissed", value = "untilDismissed",
					selected = timer ~= nil and timer.untilDismissed },
				"Once it goes off, it shows ALARM in place of its countdown, in its finished colour (with"
					.. " Pulse and the buff bar, if ticked). Dismiss it with its speaker button (or, compact,"
					.. " by clicking the timer), its buff bar entry, its popup's X, or the speaker by the"
					.. " plugin window's title; pausing, editing, or restarting it dismisses it too."
					.. "<br>The timer still counts down while waiting to be dismissed.",
				false, { inline = true, onChange = greyForRepeat })
		end
		local notify = InfoIcon.checkbox(w,
			{ text = "Popup when finished", value = "notify", selected = timer ~= nil and timer.notify },
			"Shows a popup with the timer's name when it finishes. Drag the popup by its title"
				.. " bar to move it, or place it with 'Show test popup' in the plugin window.")
		pulse = InfoIcon.checkbox(w,
			{ text = "Pulse when finished", value = "pulse", selected = timer ~= nil and timer.pulse },
			"The timer's bar slowly brightens and dims (once every 2 seconds) until you restart it, or"
				.. " with 'Show until dismissed', until it's dismissed; a bright finished colour dims a"
				.. " little instead. Every pulsing timer keeps in step.")
		-- The game's buff bar or debuff bar, chosen on the same row, after the info
		-- icon, and only shown while it's ticked (on its own row it would leave a gap:
		-- PrettyUI's flow can't take a row out).
		local buffKind = timer and timer.buffBar
		buffBox = InfoIcon.checkbox(w,
			{ text = "Show in buff bar", value = "buff", selected = buffKind ~= nil },
			"When the timer finishes, puts a timer icon labelled DONE in the game's buff bar or"
				.. " debuff bar until you restart it (with 'Show until dismissed', until it's"
				.. " dismissed), with the timer's name in the icon's tooltip. A buff's border is the"
				.. " timer's finished colour; a debuff's is always red. With 'Pulse when finished', the"
				.. " icon's background pulses too.",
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
			speaker.root.spriteID = SPEAKER_SPRITE -- drawn by spriteID (src/ui/common/info_icon.lua)
		end
		local currentKey = timer and timer.sound or Timers.DEFAULT_SOUND
		-- Kept open after a pick, so sounds can be previewed one after another.
		local soundCombo = FancyComboBox.add(w, {
			entries = sound.comboEntries(currentKey),
			selectedID = sound.indexForKey(currentKey),
			maxVisibleEntries = 14, -- PrettyUI's ordered dropdown shows 8 rows by default
			onChange = app.defer(function(_, entryID)
				-- As Alt1 does; replaces the last preview. The "Missing: ..." entry
				-- previews the fallback, which is what it plays.
				sound.preview(sound.keyForIndex(entryID) or currentKey)
			end),
		}, { keepOpenAfterPick = true })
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
			"Once it finishes, the alarm plays again every " .. app.settings.repeatSoundSeconds .. " seconds (set"
				.. " in the plugin window's Audio section) until you"
				.. " restart, pause, edit, or delete the timer, click its speaker button (or, compact, the"
				.. " timer) or its buff bar entry, close its popup, or click the speaker by the plugin"
				.. " window's title. A logout or XP timer also stops it by starting over. It stops at"
				.. " logout.",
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
		-- (A repeating timer's too, with "Show until dismissed": its ALARM.)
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
			local length, atMinute, problem
			if alarm then
				atMinute, problem = Timers.parseTimeOfDay(hoursField:GetText(), minutesField:GetText())
			elseif secondsField then
				length, problem = Timers.parseDuration(hoursField:GetText(), minutesField:GetText(),
					secondsField:GetText())
			end
			if not (length or atMinute) then
				errorText.content = problem
				return
			end
			app.actions.saveTimer(timer, {
				name = Timers.cleanName(nameField:GetText()) or "",
				length = length,
				notify = notify:IsSelected("notify"),
				pulse = pulse ~= nil and pulse:IsSelected("pulse"),
				untilDismissed = untilBox ~= nil and untilBox:IsSelected("untilDismissed"),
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
				-- An alarm's time and day (nil: every day).
				atMinute = atMinute,
				atDay = dayCombo and entryDay(dayCombo:GetSelectedID()),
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
