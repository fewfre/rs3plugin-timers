-- src/ui/overlay/components.lua — The plain parts the overlay and its cells are built
-- from: native components, filled rectangles, and one-line labels, and their text
-- colours; and two reads the panel and its band share: the game's interface lock,
-- and the mouse's scale.

local textfit = require("src/ui/common/textfit")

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

-- A one-line label in the overlay's font (src/ui/common/textfit.lua measures in it), empty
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

-- The game's "lock interface" setting, read as PrettyUI reads it for its own
-- windows and panels (src/core/native_interface_settings.lua). If the client
-- doesn't know the name, the overlay counts as unlocked (always movable).
-- ponytail: PrettyUI 1.3.2+ ignores this lock in classic UI mode, and 1.4.0 locks
-- its components there instead (unless its "Unlock PrettyUI in classic UI mode"
-- setting is on), Alt-drag and resizing included; the overlay follows this lock in
-- either mode. Classic UI mode isn't tested.
local LOCK_VARBIT = "TOPLEVEL_V2_CUSTOMIZATION_LOCK"
function M.interfaceLocked()
	local ok, value = pcall(function()
		return var.VarPlayer[LOCK_VARBIT].value
	end)
	return ok and type(value) == "number" and value ~= 0
end

-- Interface units per raw mouse pixel. Mouse.GetPosition() is in window pixels,
-- which may include the game's interface scale and the OS display scaling; a
-- hook's x, y are interface units inside the component. Worked out from one
-- hook as PrettyUI's InterfaceMouse does, else the interface scale setting.
function M.screenScale(component, x, y, raw)
	local origin = component.xyGlobal
	if raw and origin then
		for _, pair in ipairs({ { raw.x, origin.x + x }, { raw.y, origin.y + y } }) do
			local expected = pair[2]
			if math.abs(expected) >= 32 then
				local scale = pair[1] / expected
				if scale >= 0.5 and scale <= 4 then
					return scale
				end
			end
		end
	end
	local option = game and game.options and game.options.InterfaceScale
	local percent = option and tonumber(option.setting) or 100
	return percent > 0 and percent / 100 or 1
end

return M
