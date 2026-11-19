-- src/management_panel.lua — Management panel UI for adding/editing timers.
-- Extracted from main.lua. Builds the panel widgets and provides open/close logic.
--
-- ctx fields:
--   state            – shared mutable table: { overlay, manage, manageOpen, form, editing }
--   timers           – table of active timer objects
--   persist          – function() to save state
--   refreshUI        – function() to redraw the overlay
--   SOUND_LABELS     – {string} display labels for the sound combo
--   MAX_MINUTES      – number, slider ceiling (24 h)
--   Timers           – the Timers module (from require "timers")
--   DEFAULT_SOUND    – string, default combo key for new/edit forms (Timers.DEFAULT_SOUND; "" == None)
--   soundKeyForLabel(label) -> string?  nil for an unknown label
--   soundLabelForKey(key) -> string
--   defaultComboIndex(key) -> number  combo index for a default sound key (src/sound.lua)

local M = {}

function M.create(ctx)
	local state = ctx.state

	-- ------------------------------------------------------------ manage panel --

	local function buildManagePanel()
		local manage = ui.Panel.new(state.overlay)
		manage.clickthrough = false
		manage.hidden = true
		manage:SetPos(0, 30)
		manage:SetSize(260, 130)

		state.form.minutes = ui.Slider.new(manage)
		state.form.minutes.clickthrough = false
		state.form.minutes:Setup(0, ctx.MAX_MINUTES, 5, 1, 1) -- 0..MAX min, default 5
		state.form.minutes:SetPos(60, 8)
		state.form.minutes:SetSize(170, 20)

		state.form.notify = ui.Check.new(manage)
		state.form.notify.clickthrough = false
		state.form.notify.label = "Notify on finish"
		state.form.notify.value = false
		state.form.notify:SetPos(60, 36)
		state.form.notify:SetSize(170, 20)

		state.form.name = ui.InputField.new(manage)
		state.form.name.clickthrough = false
		-- Setup(visibility, filter, maxLength). NONE (not ALPHANUMERIC) so names can contain spaces.
		state.form.name:Setup(ui.TextContentVisibilityMode.VISIBLE, ui.InputFieldFilterMode.NONE, 24)
		state.form.name:SetPos(60, 62)
		state.form.name:SetSize(170, 20)

		state.form.sound = ui.ComboField.new(manage)
		state.form.sound.clickthrough = false
		-- Default the combo to ctx.DEFAULT_SOUND ("" == "None", silent) so it
		-- stays in sync with Timers.new.
		local defaultIndex = ctx.defaultComboIndex(ctx.DEFAULT_SOUND)
		state.form.sound:SetEntries(ctx.SOUND_LABELS, defaultIndex)
		state.form.sound:SetPos(60, 88)
		state.form.sound:SetSize(170, 20)

		state.form.add = ui.Button.new(manage)
		state.form.add.clickthrough = false
		state.form.add.stylesheetID = id.StyleSheet.BUTTON_DEFAULT
		state.form.add.label = "Add timer"
		state.form.add:SetPos(6, 110)
		state.form.add:SetSize(120, 20)
		state.form.add:Subscribe(ui.Hook.ONCLICK, "persistenttimers_add", function()
			local minutes = state.form.minutes.value or 5
			if minutes <= 0 then
				return -- ponytail: reject zero-length (Alt1's "total time > 0" check)
			end
			-- ponytail: .content is typed string (ui.d.lua:547) but guard a non-string
			-- (TextData/nil) so it can't concatenate in refreshUI; blank keeps the name.
			-- annotate string? up front so the reassignments to nil type-check.
			---@type string?
			local rawName = state.form.name.content
			rawName = type(rawName) == "string" and rawName or nil
			if rawName then
				-- strip ui.Text markup characters (<col=..>, <br>) so a name can't restyle the row
				rawName = rawName:gsub("<[^>]*>", ""):gsub("[<>]", "")
				if rawName == "" then
					rawName = nil
				end
			end
			local length = minutes * 60
			local notify = state.form.notify.value == true
			-- ponytail: selectedLabel read is unverified in client; an unreadable
			-- selection keeps the timer's current sound (or None for a new timer).
			local sound = ctx.soundKeyForLabel(state.form.sound.selectedLabel)
			local editing = state.editing
			if editing then
				editing.name = rawName or editing.name
				editing.notify = notify
				editing.sound = sound or editing.sound
				-- ponytail: a duration-locked edit (over the slider ceiling) is disabled,
				-- so its length/remaining are left untouched instead of truncated.
				if state.form.minutes.enabled and length ~= editing.length then
					editing.length = length
					editing.remaining = length
				end
				-- Like Alt1, saving a finished timer starts it again.
				if editing.remaining <= 0 then
					ctx.Timers.restart(editing)
				end
			else
				-- Blank name: label it by its duration ("1h 30m"), as Alt1 displays it.
				local timer = ctx.Timers.new(rawName or ctx.Timers.initialLabel(length), length)
				timer.notify = notify
				timer.sound = sound or ctx.DEFAULT_SOUND
				ctx.timers[#ctx.timers + 1] = timer
				-- ponytail: ensure the new timer row exists & flashes on finish
			end
			-- Clear the editing ref for both add and edit; the form is reused, so a
			-- stale editing ref could otherwise re-save on the next submit.
			state.editing = nil
			state.manageOpen = false
			ctx.persist()
			ctx.refreshUI()
		end)

		state.form.close = ui.Button.new(manage)
		state.form.close.clickthrough = false
		state.form.close.stylesheetID = id.StyleSheet.BUTTON_DEFAULT
		state.form.close.label = "Close"
		state.form.close:SetPos(134, 110)
		state.form.close:SetSize(120, 20)
		state.form.close:Subscribe(ui.Hook.ONCLICK, "persistenttimers_close", function()
			state.editing = nil
			state.manageOpen = false
			ctx.refreshUI()
		end)

		-- ponytail: store on the shared state so refreshUI can toggle visibility
		state.manage = manage
	end

	-- Open the shared form. openManagePanel = blank add; openEditForm = pre-filled edit.
	local function openManagePanel()
		state.editing = nil
		state.form.minutes.value = 5
		state.form.minutes.enabled = true
		state.form.notify.value = false
		state.form.name.content = "" -- clear a stale name from a prior edit/add
		-- Default to the plugin's default (None / silent), matching Timers.new.
		state.form.sound.selectedLabel = ctx.soundLabelForKey(ctx.DEFAULT_SOUND)
		state.form.add.label = "Add timer"
		state.manageOpen = true
	end

	local function openEditForm(timer)
		state.editing = timer
		-- ponytail: pre-fill the current name so a stale value can't bleed into this
		-- timer on save; lock the slider when the timer exceeds the ceiling so a save
		-- can't truncate it (the save gate skips length while form.minutes.enabled is false).
		state.form.name.content = type(timer.name) == "string" and timer.name or ""
		local mins = math.ceil(timer.length / 60)
		if mins > ctx.MAX_MINUTES then
			state.form.minutes.value = ctx.MAX_MINUTES
			state.form.minutes.enabled = false
		else
			state.form.minutes.value = mins
			state.form.minutes.enabled = true
		end
		state.form.notify.value = timer.notify == true
		state.form.sound.selectedLabel = ctx.soundLabelForKey(timer.sound)
		state.form.add.label = "Save"
		state.manageOpen = true
	end

	return {
		buildManagePanel = buildManagePanel,
		openManagePanel  = openManagePanel,
		openEditForm     = openEditForm,
	}
end

return M