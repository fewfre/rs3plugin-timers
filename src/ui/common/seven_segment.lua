-- src/ui/common/seven_segment.lua — A digital clock's seven-segment digits, built
-- from filled rectangles.
--
-- The game has no monospace font (none of the 225 in its cache, Dec 2026), so a
-- time in a game font shifts as its digits change width. These digits are all one
-- width, at any size. Shows digits, ":" and "."; digits after a "." are smaller,
-- so the whole ones stand out. Unlit segments show faintly, as on an LCD.
--
-- Each digit is 7 bars:
--
--    aaa
--   f   b
--    ggg
--   e   c
--    ddd
--
-- The client's UI can't rotate or clip a rectangle, so each bar is drawn a line
-- of pixels at a time, one rectangle per row (a, g, d) or column (b, c, e, f),
-- each line a pixel shorter at both ends than the one outside it: 45-degree ends
-- (so the bars must be thin enough for the digit: M.new checks).
-- The bars meet at the corners as mitred corners do, and the middle bar's ends
-- are points between the side bars'. As on a real display, they never touch: a
-- one-pixel diagonal gap runs between neighbours, through the corners too, so a
-- 1 is a pixel shorter than a 0 at each end. For t = 4, a and f at the top-left
-- corner, and the middle-left joint:
--
--   .aaaa      fff....
--   f.aaa      ff.gggg
--   ff.aa      f.ggggg
--   fff.a      .gggggg
--   ffff.      e.ggggg
--   ffff.      ee.....

local M = {}

local SEGMENTS = "abcdefg"
-- The segments each digit lights.
local LIT = {
	["0"] = "abcdef",
	["1"] = "bc",
	["2"] = "abdeg",
	["3"] = "abcdg",
	["4"] = "bcfg",
	["5"] = "acdfg",
	["6"] = "acdefg",
	["7"] = "abc",
	["8"] = "abcdefg",
	["9"] = "abcdfg",
}

-- The lines each segment of a `w` by `h` digit with bars `t` thick is made of,
-- outermost first: { x, y, w, h } each.
local function segmentBoxes(w, h, t)
	local mid = (h - t) // 2 -- g's top row
	local tip = mid + t // 2 -- the row g's points reach; f ends above it, e starts below
	local boxes = { a = {}, b = {}, c = {}, d = {}, e = {}, f = {}, g = {} }
	for i = 0, t - 1 do -- i: how far in from the digit's edge
		-- the top and bottom bars: a row each, from one corner's gap to the other's
		boxes.a[i + 1] = { i + 1, i, w - 2 * (i + 1), 1 }
		boxes.d[i + 1] = { i + 1, h - 1 - i, w - 2 * (i + 1), 1 }
		-- the side bars: a column each, from the corner's gap to their point by g
		local upper, lower = tip - 1 - 2 * i, h - tip - 2 - 2 * i
		boxes.f[i + 1] = { i, i + 1, 1, upper }
		boxes.b[i + 1] = { w - 1 - i, i + 1, 1, upper }
		boxes.e[i + 1] = { i, tip + 1 + i, 1, lower }
		boxes.c[i + 1] = { w - 1 - i, tip + 1 + i, 1, lower }
		-- the middle bar: a row each, longest at the points' row
		local away = math.abs(mid + i - tip)
		boxes.g[i + 1] = { away + 1, mid + i, w - 2 * (away + 1), 1 }
	end
	return boxes
end

-- Errors if a digit of this size can't fit its bars (too thick for its width or
-- height), rather than draw lines of no size.
local function checkSize(size)
	for _, lines in pairs(segmentBoxes(size.w, size.h, size.t)) do
		for _, box in ipairs(lines) do
			if box[3] < 1 or box[4] < 1 then
				error(string.format("seven-segment: bars %d thick don't fit a %d by %d digit", size.t, size.w, size.h), 3)
			end
		end
	end
end

---@class SevenSegmentOptions
---@field digit { w: integer, h: integer, t: integer } a whole digit's size and bar thickness
---@field small { w: integer, h: integer, t: integer } a digit after the "." (bottom-aligned)
---@field gap integer between characters
---@field lit integer a lit segment's colour, 0xRRGGBBAA
---@field unlit integer an unlit one's

-- How wide `text` shows, without building it (to size a window for the widest
-- time it will show).
---@param o SevenSegmentOptions
function M.measure(text, o)
	local x, small = 0, false
	for i = 1, #text do
		local ch = text:sub(i, i)
		if ch == ":" or ch == "." then
			x = x + o.digit.t
			small = small or ch == "."
		else
			x = x + (small and o.small or o.digit).w
		end
		if i < #text then
			x = x + o.gap
		end
	end
	return x
end

-- A display on `parent` (a native layer of its own, at 0, 0 until moved, and as
-- wide as its text). Its `layer` is the layer, `width` and `height` its size;
-- `set(text)` shows `text`, rebuilt only when its shape (where the ":" and "."
-- go, and how many digits) changes, and returns true when it did (the width
-- may have changed).
---@param o SevenSegmentOptions
function M.new(parent, o)
	checkSize(o.digit)
	checkSize(o.small)
	local layer = prettyui.NewComponent(ui.Layer, parent)
	layer.clickthrough = true
	local display = { layer = layer, width = 0, height = o.digit.h }
	local slots = {} -- per character: its kind, and a digit's segments or a mark's squares
	local parts = {} -- every rectangle, to destroy on a rebuild
	local shape

	local function rect(x, y, w, h, rgba)
		local r = prettyui.NewComponent(ui.Rectangle, layer)
		r.fill = true
		r.rgba = rgba
		r.clickthrough = true
		r:SetPos(x, y)
		r:SetSize(w, h)
		parts[#parts + 1] = r
		return r
	end

	local function build(newShape)
		for _, r in ipairs(parts) do
			r:Destroy()
		end
		parts, slots = {}, {}
		local x, small, H = 0, false, o.digit.h
		for i = 1, #newShape do
			local ch = newShape:sub(i, i)
			local t = o.digit.t
			if ch == ":" then -- two squares, a third and two thirds down
				rect(x, H // 3 - t // 2, t, t, o.lit)
				rect(x, H * 2 // 3 - t // 2, t, t, o.lit)
				x = x + t
			elseif ch == "." then -- one square on the baseline
				rect(x, H - t, t, t, o.lit)
				x = x + t
				small = true
			else
				local size = small and o.small or o.digit
				local top = H - size.h
				local segments, boxes = {}, segmentBoxes(size.w, size.h, size.t)
				for k = 1, #SEGMENTS do -- in order, a to g, each outermost line first
					local name = SEGMENTS:sub(k, k)
					local blocks = {}
					for _, box in ipairs(boxes[name]) do
						blocks[#blocks + 1] = rect(x + box[1], top + box[2], box[3], box[4], o.unlit)
					end
					segments[name] = blocks
				end
				slots[i] = { segments = segments }
				x = x + size.w
			end
			if i < #newShape then
				x = x + o.gap
			end
		end
		shape = newShape
		display.width = x
		layer:SetSize(x, H)
	end

	function display.set(text)
		local newShape = text:gsub("%d", "8")
		local rebuilt = newShape ~= shape
		if rebuilt then
			build(newShape)
		end
		for i, slot in pairs(slots) do
			local ch = text:sub(i, i)
			if ch ~= slot.shown then
				slot.shown = ch
				local on = LIT[ch] or ""
				for k = 1, #SEGMENTS do
					local name = SEGMENTS:sub(k, k)
					local rgba = on:find(name, 1, true) and o.lit or o.unlit
					for _, block in ipairs(slot.segments[name]) do
						block.rgba = rgba
					end
				end
			end
		end
		return rebuilt
	end

	return display
end

return M
