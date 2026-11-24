-- src/timers.lua — pure timer model + math for Persistent Timers (ported from Alt1Timers).
--
-- No RuneScape API dependencies here on purpose: every function below works on
-- plain tables and strings, so spec/timers_spec.lua can run it on plain Lua 5.4
-- offline. Persistence lives in src/store.lua; UI in src/overlay.lua etc.
--
-- Model divergence from the original (intentional):
--   * Alt1 stored {start, length, paused} as wall-clock epoch ms and computed
--     progress from Date.now(). The plugin sandbox has no `os` clock, so we store
--     `remaining` (seconds) and decrement it per logic tick; pause stops the
--     decrement. Time logged out (or stalled) is counted down in one go from the
--     game's minute clock by src/clock.lua and main.lua, which use Timers.tick
--     with the elapsed seconds.
--   * Alt1's web-only features (OS title-bar text, cursor tooltip) have no RS3
--     equivalent and are dropped. `notify` becomes an in-game popup, and
--     `sound` is a src/sound_list.lua key (a game sound, by name).
-- `remaining` decrements by a fixed 1/50 s per Event.Logic tick: Logic keeps real
-- time, 3,000 ticks a minute through loading screens, lag, high graphics and the
-- game minimised (checked in the client against the game clock, Nov 2026).

local Timers = {}

local HOUR, MIN, SEC = 3600, 60, 1

-- The sound a freshly created (or loaded-with-no-sound) timer carries. Empty
-- string == "None", so new timers are silent by default, as in Alt1. Single
-- source of truth so the model (Timers.new/load) and the UI combo agree.
Timers.DEFAULT_SOUND = ""

-- Create a fresh timer. `length` is the total duration in seconds.
-- A blank name is kept blank: Timers.displayName shows the duration instead.
function Timers.new(name, length)
	return {
		name = Timers.cleanName(name) or "",
		length = math.max(0, length or 0),
		remaining = math.max(0, length or 0),
		paused = false,
		notify = false,
		pulse = false,
		sound = Timers.DEFAULT_SOUND, -- silent by default; single source of truth
	}
end

-- 0..1 fraction of the timer that has elapsed.
function Timers.progress(t)
	if t.length <= 0 then
		return 1
	end
	return math.max(0, math.min(1, 1 - t.remaining / t.length))
end

function Timers.isPaused(t)
	return t.paused == true
end

-- True while the timer is counting down (not paused, not finished).
function Timers.isRunning(t)
	return not Timers.isPaused(t) and t.remaining > 0
end

function Timers.anyRunning(list)
	for _, t in ipairs(list) do
		if Timers.isRunning(t) then
			return true
		end
	end
	return false
end

-- Decrement a running timer by `dt` seconds. Returns true on the single tick
-- where it crosses zero (its "just finished" event), so callers fire the
-- finish handler exactly once.
function Timers.tick(t, dt)
	if Timers.isPaused(t) or t.remaining <= 0 then
		return false
	end
	local was = t.remaining
	t.remaining = was - dt
	if was > 0 and t.remaining <= 0 then
		t.remaining = 0
		return true
	end
	return false
end

function Timers.pause(t)
	if t.remaining > 0 then
		t.paused = true
	end
end

function Timers.resume(t)
	t.paused = false
end

-- Restart from the full length.
function Timers.restart(t)
	t.remaining = t.length
	t.paused = false
end

-- Apply an editor save to a timer. fields = { name, length, notify, sound? }
-- (sound nil keeps the current one). Like Alt1, which kept the start time:
-- elapsed time is kept when the length changes, and a timer whose new length
-- is already used up (or that had finished) starts again. Pause state is kept.
function Timers.applyEdit(t, fields)
	t.name = fields.name or ""
	t.notify = fields.notify == true
	t.pulse = fields.pulse == true
	if fields.sound ~= nil then
		t.sound = fields.sound
	end
	if fields.length and fields.length ~= t.length then
		local elapsed = t.length - t.remaining
		t.length = fields.length
		t.remaining = math.max(0, fields.length - elapsed)
	end
	if t.remaining <= 0 then
		Timers.restart(t)
	end
end

--- Split a whole-second count into hours/minutes/seconds.
function Timers.toHMS(totalSeconds)
	local s = math.floor(totalSeconds + 0.5)
	local hours = math.floor(s / (HOUR))
	s = s - hours * HOUR
	local minutes = math.floor(s / MIN)
	s = s - minutes * MIN
	return hours, minutes, s
end

-- "1h 5m 30s" style. Mirrors Alt1's getInitialTimestamp (ms → s here).
function Timers.initialLabel(totalSeconds)
	local h, m, s = Timers.toHMS(totalSeconds)
	local parts = {}
	if h > 0 then
		table.insert(parts, h .. "h")
	end
	if m > 0 then
		table.insert(parts, m .. "m")
	end
	if s > 0 or (h == 0 and m == 0) then
		table.insert(parts, s .. "s")
	end
	return table.concat(parts, " ")
end

local function pad2(n)
	return string.format("%02d", n)
end

-- Above this, the countdown shows days and hours instead of hours, minutes and
-- seconds (48:00:00 itself is still "48h 00:00").
Timers.DAYS_ABOVE = 48 * HOUR

-- "3d 1h" (over 48 hours, rounded down) / "1h 05:30" / "0:45" / "30s" style. Below
-- 48 hours it mirrors Alt1's getCountdownTimestamp.
function Timers.countdownLabel(totalSeconds)
	local h, m, s = Timers.toHMS(totalSeconds)
	if h * HOUR + m * MIN + s > Timers.DAYS_ABOVE then
		return (h // 24) .. "d " .. (h % 24) .. "h"
	elseif h > 0 then
		return h .. "h " .. pad2(m) .. ":" .. pad2(s)
	elseif m > 0 then
		return pad2(m) .. ":" .. pad2(s)
	else
		return s .. "s"
	end
end

----------------------------------------------------------- form input ----

-- Whole hours and minutes of a duration, for pre-filling the editor
-- (Alt1's millisecondsToHourMinutes; leftover seconds are dropped).
function Timers.splitHM(totalSeconds)
	local h, m = Timers.toHMS(totalSeconds)
	return h, m
end

-- Parse the editor's hours/minutes text into seconds. Blank counts as 0.
-- Returns seconds, or nil plus a message for the user (Alt1's check:
-- "Must have a total time greater than 0").
function Timers.parseDuration(hoursText, minutesText)
	local function whole(text)
		text = (text or ""):match("^%s*(.-)%s*$")
		if text == "" then
			return 0
		end
		if not text:match("^%d+$") then
			return nil
		end
		return tonumber(text)
	end
	local h, m = whole(hoursText), whole(minutesText)
	if not h or not m then
		return nil, "Hours and minutes must be whole numbers"
	end
	local total = (h * 60 + m) * 60
	if total <= 0 then
		return nil, "Must have a total time greater than 0"
	end
	return total
end

-- Clean a typed timer name: strip ui.Text markup (<col=..>, <br>) and stray
-- angle brackets, and trim spaces. Returns nil for a blank result.
function Timers.cleanName(name)
	if type(name) ~= "string" then
		return nil
	end
	name = name:gsub("<[^>]*>", ""):gsub("[<>]", "")
	name = name:match("^%s*(.-)%s*$")
	return name ~= "" and name or nil
end

-- Name shown for a timer: its own, or its duration like Alt1 ("1h 30m").
function Timers.displayName(t)
	return Timers.cleanName(t.name) or Timers.initialLabel(t.length)
end

----------------------------------------------------------- persistence ----

-- Move `timer` one place up (delta -1) or down (+1) in `list`, in place.
-- Returns true if it moved (false at either end, or if it isn't in the list).
function Timers.move(list, timer, delta)
	for i, t in ipairs(list) do
		if t == timer then
			local j = i + delta
			if j < 1 or j > #list then
				return false
			end
			list[i], list[j] = list[j], list[i]
			return true
		end
	end
	return false
end

-- Normalise a stored list (hand-edited, older, or corrupt) into valid timers.
-- Non-table entries are dropped. Returns a new list.
function Timers.normalise(list)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	for _, t in ipairs(list) do
		if type(t) == "table" then
			local length = tonumber(t.length) or 0
			out[#out + 1] = {
				name = type(t.name) == "string" and t.name or "",
				length = math.max(0, length),
				remaining = math.max(0, math.min(tonumber(t.remaining) or length, length)),
				paused = t.paused == true,
				notify = t.notify == true,
				pulse = t.pulse == true,
				sound = type(t.sound) == "string" and t.sound or Timers.DEFAULT_SOUND,
			}
		end
	end
	return out
end

return Timers
