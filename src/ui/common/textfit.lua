-- src/ui/common/textfit.lua — Cut text to a pixel width with ASCII "...".
--
-- ui.Text can't clip or ellipsise, so labels that must stay clear of buttons
-- are measured with the client's font metrics
-- (config.Font.<name>:GetStringWidth(text, false), as PrettyUI does) and cut. "..." is three ASCII dots: game fonts may lack "…".

local M = {}

-- Font used for overlay row text; also passed to the Text components so the
-- measurement matches what is drawn.
M.FONT_NAME = "MUSEO_SANS_15PT_REGULAR"

local CHAR_CAP = 14 -- fallback when the font can't be measured

local function measurer()
	local ok, font = pcall(function()
		return config.Font[M.FONT_NAME]
	end)
	if not ok or not font then
		return nil
	end
	return function(s)
		local okW, w = pcall(font.GetStringWidth, font, s, false)
		return okW and type(w) == "number" and w or nil
	end
end

-- `text`'s width in px, or nil when the font can't be measured.
function M.width(text)
	local width = measurer()
	return width and width(text) or nil
end

-- A PrettyUI FancyButton's width with this label, as PrettyUI computes it
-- (Cinzel text + 25 px segments + end caps); a rough estimate if getSize isn't there.
function M.fancyButtonWidth(label)
	local getSize = prettyui.FancyButton and prettyui.FancyButton.getSize
	if getSize then
		local ok, width = pcall(getSize, label)
		if ok and type(width) == "number" then
			return width
		end
	end
	return 50 + math.ceil((#label * 9 + 24) / 25) * 25
end

-- `text` cut to fit `maxWidth` px, or unchanged if it fits.
function M.fit(text, maxWidth)
	local width = measurer()
	local full = width and width(text)
	if not width or not full then
		return #text > CHAR_CAP and text:sub(1, CHAR_CAP - 3) .. "..." or text
	end
	if full <= maxWidth then
		return text
	end
	for n = #text - 1, 1, -1 do
		local cut = text:sub(1, n) .. "..."
		local w = width(cut)
		if w and w <= maxWidth then
			return cut
		end
	end
	return "..."
end

return M
