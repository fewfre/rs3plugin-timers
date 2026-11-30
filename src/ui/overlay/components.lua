-- src/ui/overlay/components.lua — The plain parts the overlay and its cells are built
-- from: native components, filled rectangles, and one-line labels, and their text
-- colours.

local textfit = require("src/ui/textfit")

local M = {}

-- What the overlay's listeners subscribe under.
M.HOOK_ID = "persistenttimers"

-- Text colours, 0xRRGGBBAA. TEXT is PrettyUI's default body colour.
M.TEXT = 0xE7D7B0FF
M.TEXT_PAUSED = 0x9A8F78FF
M.TEXT_DONE = 0xFFC04DFF

-- A native component, through PrettyUI's NewComponent (its component-ID guards).
-- Inside a PrettyUI host it takes the host's ID allocation. Made straight on the
-- plugin layer it's a root of its own, so `root` opts it in to automatic
-- allocation (categoryID = "auto"), as AGENTS.md asks of every root: else
-- PrettyUI uses its legacy allocation, to be dropped in PrettyUI v2.
function M.native(kind, parent, root)
	return prettyui.NewComponent(kind, parent, root and { categoryID = "auto" } or nil)
end

-- Set `component`'s mouse-over cursor (a config.Cursor entry or its number), as
-- PrettyUI's Cursor.apply does; nothing if there's none.
function M.setCursor(component, cursor)
	local cursorID = type(cursor) == "number" and cursor or cursor and cursor.id
	if not cursorID then
		return
	end
	pcall(function()
		component.opConfig:ClearOpCursors()
		component.cursorConfig.mouseOverCursor = cursorID
		component.opConfig:SetOpCursor(0, cursorID)
	end)
end

-- A filled rectangle that lets clicks through.
function M.rect(parent, rgba)
	local r = M.native(ui.Rectangle, parent)
	r.fill = true
	r.rgba = rgba
	r.clickthrough = true
	return r
end

-- A one-line label in the overlay's font (src/ui/textfit.lua measures in it), empty
-- until its `content` is set.
function M.text(parent, x, y, w, h, colour, align)
	return prettyui.Text.new(parent, {
		text = "",
		x = x,
		y = y,
		width = w,
		height = h,
		colour = colour,
		font = id.Font[textfit.FONT_NAME],
		maxLines = 1,
		alignHorizontal = align,
	})
end

return M
