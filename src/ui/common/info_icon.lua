-- src/ui/common/info_icon.lua — The game's info icon after a control, carrying its tooltip.
--
-- Added to a PrettyUI host's flow (inline, after the control just added), so the
-- host owns the icon and its tooltip and cleans them up with the window. Tooltips
-- go on the icon rather than the control, where hovering to use it would show the
-- tooltip in the way.

local M = {}

M.SIZE = 17 -- the game's 21 px info icon, a little smaller
M.SPRITE = id.Sprite.RS3_ICON_INFO_21PX_2
-- Row heights of the PrettyUI 1.3.0 controls an icon follows, to centre it on them.
M.CHECKBOX_ROW = 22
M.TEXT_FIELD_ROW = 30
M.TEXT_ROW = 24 -- a one-line AddText
M.BUTTON_ROW = 24 -- a SimpleButton

-- Add the icon to `host` after the control just added, centred on that control's
-- row height (`rowHeight`), with `tip` as its tooltip (the returned Sprite's
-- SetTooltip changes it). `options` may add flow options such as marginBottom.
---@param host PrettyUI.ContentHost
---@param tip string
---@param rowHeight number
---@param options table?
---@return PrettyUI.Sprite
function M.add(host, tip, rowHeight, options)
	local o = { inline = true, size = M.SIZE, offsetY = (rowHeight - M.SIZE) // 2, tooltip = tip }
	for k, v in pairs(options or {}) do
		o[k] = v
	end
	local icon = host:AddSprite(M.SPRITE, o)
	-- PrettyUI 1.3.0's Sprite sets `root.sprite`; the client's ui.Sprite draws
	-- `spriteID` (as everywhere else in PrettyUI). Set both: the icons show in the client.
	if icon and icon.root then
		icon.root.spriteID = M.SPRITE
	end
	return icon
end

-- A one-choice checkbox on its own row, then (with `tip`) the icon after its label.
-- Rows stacked this way keep no gap between them, as one CheckboxButton group would;
-- `last` leaves the usual gap below the final one. `options` go to the checkbox
-- (onChange, ...). Returns the checkbox.
---@param host PrettyUI.ContentHost
---@param choice { text: string, value: any, selected: boolean? }
---@param tip string?
---@param last boolean?
---@param options table?
---@return PrettyUI.CheckboxButton
function M.checkbox(host, choice, tip, last, options)
	local gap = not last and 0 or nil
	local o = { marginBottom = gap }
	for k, v in pairs(options or {}) do
		o[k] = v
	end
	local box = host:AddCheckboxButton({ choice }, o)
	if tip then
		M.add(host, tip, M.CHECKBOX_ROW, { marginBottom = gap })
	end
	return box
end

return M
