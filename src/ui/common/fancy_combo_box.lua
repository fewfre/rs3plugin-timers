-- src/ui/common/fancy_combo_box.lua — PrettyUI's ordered combo box with our fixes on top.
--
-- Not a PrettyUI component of its own: `add` makes a plain `w:AddComboBox` and
-- then changes it through its internals (PrettyUI 1.3.x: `_Filter`, `_Open`,
-- `_Close`, `_pendingInputContents`, and its list, `dropdown`, with
-- `entriesByID`, `_RebuildRows`, and `_onEntryClick`; the window's `overlays`).
-- Each change is skipped if what it needs isn't there, and is dropped if it ever
-- fails (src/guard.lua): the combo then works as PrettyUI's own, except a filter
-- that fails, which stays as far as it got (filterInOneRebuild). What it adds:
--   * typing filters the list with one rebuild (filterInOneRebuild);
--   * emptying the field shows the whole list again (dropStaleEchoes);
--   * a click elsewhere in the window closes the list (closeOnClickElsewhere);
--   * optionally, the list stays open after a pick (keepOpenAfterPick);
--   * `setIcons` puts icons on the rows with one rebuild.

local guard = require("src/guard")

local M = {}

local HOOK_ID = "persistenttimers-combo"

-- Opening the list re-runs its type-to-filter, which in PrettyUI 1.3.0 shows or
-- hides entries one at a time, and every change rebuilds all the rows: with many
-- entries (the alarm sounds) that's thousands of components per open, which froze
-- the game and hit the client's 1-second limit. Same filter, one rebuild, and none
-- when nothing changed (a plain open). Needs only what the one rebuild needs: the
-- rest of PrettyUI's filter (select, scroll to the top, lay out) is done if it's
-- there. Should it fail, the list stays as far as it got, and the failure is noted:
-- no falling back to PrettyUI's own filter, the slow path above (so not
-- guard.replace). Runs as PrettyUI: standard library only.
local function filterInOneRebuild(combo, list)
	if not (list.entriesByID and list._RebuildRows and combo._Filter) then
		return
	end
	local function filter(self, value)
		local query = string.lower(tostring(value or ""))
		local changed = false
		for _, entry in ipairs(self.entries) do
			local visible = query == "" or string.find(string.lower(entry.label), query, 1, true) ~= nil
			entry.visible = visible
			local row = list.entriesByID[entry.id]
			if type(row) == "table" and row.visible ~= visible then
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
		if selected and selected.visible and list.SetSelected then
			list:SetSelected(self.selectedID, true, false)
		end
		if list.SetScrollPosition then
			list:SetScrollPosition(0)
		end
		if self._LayoutDropdown then
			self:_LayoutDropdown()
		end
	end
	combo._Filter = function(self, value)
		guard.run("combo box: one-rebuild filter", filter, self, value)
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

-- Keep the list open after a pick (the alarm list, so sounds can be previewed one
-- after another). PrettyUI closes the list from the handler it gives it for entry
-- clicks (select, then close); swap in one that only selects. It closes with its
-- arrow button, Escape, or a click elsewhere (closeOnClickElsewhere).
local function keepOpenAfterPick(combo, list)
	if not (list._onEntryClick and combo.Select) then
		return
	end
	-- Runs as PrettyUI: only upvalues. Select fires onChange (deferred) with its
	-- default event type, SELECTED, as PrettyUI's own handler does.
	guard.replace("combo box: open after a pick", list, "_onEntryClick", function(_, entryID)
		combo:Select(entryID, true)
	end)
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
	guard.after("combo box: close on a click elsewhere", combo, "_Open", function(self)
		if self.open then
			catcher.hidden = false
			catcher:MoveToFront()
			list.root:MoveToFront() -- the list (on the layer, over the window) stays on top
		end
	end)
	guard.after("combo box: close on a click elsewhere (closing)", combo, "_Close", function()
		catcher.hidden = true
	end)
	-- PrettyUI can also hide the list without _Close: the window re-syncs its
	-- overlays (on show, move, scroll) and hides the list while its field is out of
	-- view. Follow the list's own visibility there too, so the catcher is never up
	-- without the list (it would eat a click for nothing).
	local overlays = (w --[[@as table]]).overlays
	local entry = type(overlays) == "table" and overlays[list.root]
	if type(entry) == "table" and type(entry.isVisible) == "function" then
		local listVisible = entry.isVisible
		entry.isVisible = function()
			local visible = listVisible() -- PrettyUI's own: only our one line below added
			catcher.hidden = not visible
			return visible
		end
	end
end

-- A combo box in window `w`: `w:AddComboBox(options)`, filtered in one rebuild,
-- whole again when emptied, and closed by a click elsewhere in `w`; with
-- `extras.keepOpenAfterPick`, it also stays open after a pick. Returns the combo.
---@param w PrettyUI.Window
---@param options PrettyUI.ComboBoxOptions
---@param extras { keepOpenAfterPick: boolean? }?
---@return PrettyUI.ComboBox
function M.add(w, options, extras)
	local combo = w:AddComboBox(options)
	local internals = combo --[[@as table]]
	local list = internals.dropdown
	if type(list) == "table" then
		guard.run("combo box: one-rebuild filter", filterInOneRebuild, internals, list)
		guard.run("combo box: whole list when emptied", dropStaleEchoes, internals)
		if extras and extras.keepOpenAfterPick then
			guard.run("combo box: open after a pick", keepOpenAfterPick, internals, list)
		end
		guard.run("combo box: close on a click elsewhere", closeOnClickElsewhere, internals, list, w)
	end
	return combo
end

-- Put icons on the list's rows: `iconFor(entryID)` gives a sprite number, or nil
-- for none. The combo passes only labels on to its list, so they're set on the
-- list itself (its `entriesByID`, which its rows are drawn from with a 16 px icon
-- each), with one rebuild for all; List:SetEntryIcon would rebuild every row for
-- each. Skipped if those internals aren't there.
---@param combo PrettyUI.ComboBox
---@param iconFor fun(entryID: any): integer?
function M.setIcons(combo, iconFor)
	local list = (combo --[[@as table]]).dropdown
	if type(list) ~= "table" or type(list.entriesByID) ~= "table" or type(list._RebuildRows) ~= "function" then
		return
	end
	guard.run("combo box: row icons", function()
		local any = false
		for entryID, entry in pairs(list.entriesByID) do
			local icon = type(entry) == "table" and iconFor(entryID)
			if icon then
				entry.icon = icon
				any = true
			end
		end
		if any then
			list:_RebuildRows()
		end
	end)
end

return M
