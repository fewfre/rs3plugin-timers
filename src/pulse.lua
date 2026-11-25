-- src/pulse.lua — The finished-timer pulse: its timing and colours (no API calls).
--
-- One cycle every SECONDS (0.5 Hz: noticeable, far below flashing rates), the
-- same for every timer, so pulsing bars move together: all are at their dim end
-- at once, then at their bright end. Colours are 0xRRGGBBAA.

local M = {}

M.SECONDS = 2
local TICKS_PER_SECOND = 50
-- A colour's other end: towards white by LIGHTEN, or, for a colour that's already
-- bright (luminance over BRIGHT, 0 to 1), towards black by DARKEN (a gentler
-- change: a bright colour dimming shows more), the colour itself then being the
-- bright end.
local LIGHTEN = 0.45
local DARKEN = 0.35
local BRIGHT = 0.6

-- Mix two colours: f = 0 gives a, 1 gives b.
function M.mix(a, b, f)
	local out = 0
	for shift = 24, 0, -8 do
		local ca, cb = (a >> shift) & 0xFF, (b >> shift) & 0xFF
		out = out | (math.floor(ca + (cb - ca) * f + 0.5) << shift)
	end
	return out
end

-- Where the pulse is `ticks` (Event.Logic ticks) in: 0 at the dim end, 1 at the bright end.
function M.amount(ticks)
	local phase = ticks / TICKS_PER_SECOND / M.SECONDS * 2 * math.pi
	return (1 - math.cos(phase)) / 2
end

-- A colour's dim and bright ends (its alpha kept).
function M.ends(colour)
	local r, g, b = (colour >> 24) & 0xFF, (colour >> 16) & 0xFF, (colour >> 8) & 0xFF
	local alpha = colour & 0xFF
	if (0.299 * r + 0.587 * g + 0.114 * b) / 255 > BRIGHT then
		return M.mix(colour, alpha, DARKEN), colour
	end
	return colour, M.mix(colour, 0xFFFFFF00 | alpha, LIGHTEN)
end

return M
