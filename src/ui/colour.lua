-- src/ui/colour.lua — Timers' bar colours, and the finished-timer pulse (no API calls).
--
-- Bar colours are stored as "RRGGBB" strings (a timer's own, else the plugin
-- window's defaults, else the built-in DEFAULT_FILL / DEFAULT_DONE); the client
-- draws 0xRRGGBBAA numbers (rgba / hex convert).
--
-- The pulse: one cycle every SECONDS (0.5 Hz: noticeable, far below flashing
-- rates), the same for every timer, so pulsing bars move together: all are at
-- their dim end at once, then at their bright end.

local M = {}

-- The built-in bar colours, for timers without their own and no plugin-window default.
M.DEFAULT_FILL = "2F5F7F"
M.DEFAULT_DONE = "7A5A14"

-- A timer's bar colours ("RRGGBB"): its own, else the plugin window's defaults
-- (`settings.defaultFillColour` / `defaultDoneColour`, nil for none), else DEFAULT_FILL / DEFAULT_DONE.
-- `t` may be nil (a new timer).
function M.fillOf(t, settings)
	return t and t.fillColour or settings and settings.defaultFillColour or M.DEFAULT_FILL
end
function M.doneOf(t, settings)
	return t and t.doneColour or settings and settings.defaultDoneColour or M.DEFAULT_DONE
end

-- "RRGGBB" as 0xRRGGBBAA, at `alpha` (0 to 0xFF; default opaque).
function M.rgba(hex, alpha)
	return (tonumber(hex, 16) or 0) << 8 | (alpha or 0xFF)
end

-- 0xRRGGBBAA as "RRGGBB" (the alpha dropped).
function M.hex(rgba)
	return string.format("%06X", (math.tointeger(rgba) or 0) >> 8 & 0xFFFFFF)
end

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
