-- src/ui/common/hint.lua — Descriptions under controls, read as secondary to the labels and
-- values: the grey of the game's own secondary text (its news panel's category and
-- date lines, under F0BE79 titles and E3D7CF body text; sampled from a screenshot,
-- Nov 2026), a size smaller than the labels. The plugin window's and the edit
-- window's descriptions both use it.

local M = {}

M.COLOUR = 0x8E8E8EFF
M.FONT = id.Font.MUSEO_SANS_11PT_REGULAR

-- Add `text` to `host`'s flow as a description. Returns the Text.
---@param host PrettyUI.ContentHost
---@param text string
function M.add(host, text)
	return host:AddText({ text = text, colour = M.COLOUR, font = M.FONT })
end

return M
