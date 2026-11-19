-- src/timers.lua — pure timer model + math for Persistent Timers (ported from Alt1Timers).
--
-- No RuneScape API dependencies here on purpose: every function below works on
-- plain tables, so spec/timers_spec.lua can run it on plain Lua 5.4 offline.
-- The only API touch is Timers.load / Timers.save (PersistentDB), which the
-- spec never calls.
--
-- Model divergence from the original (intentional):
--   * Alt1 stored {start, length, paused} as wall-clock epoch ms and computed
--     progress from Date.now(). The plugin sandbox has no `os` clock, and a plugin
--     should not tick while the client is closed, so we store a frozen
--     `remaining` (seconds) and decrement it per logic tick. Pause simply stops
--     decrementing; resume restarts it — same effect, correct across relog.
--   * Alt1's web-only features (OS title-bar text, cursor tooltip) have no RS3
--     equivalent and are dropped. `notify` becomes a visual "done/attention"
--     state, and `sound` is an RS3 audio-resource key.
-- ponytail: `remaining` decrements by a fixed 1/50 s per Event.Logic tick.
-- Good enough for a countdown; switch to Event.Draw's timeDeltaSecs if drift
-- matters over very long timers.

local Timers = {}

local HOUR, MIN, SEC = 3600, 60, 1

-- The sound a freshly created (or loaded-with-no-sound) timer carries. Empty
-- string == "None", so new timers are silent by default, as in Alt1. Single
-- source of truth so the model (Timers.new/load) and the UI combo agree.
Timers.DEFAULT_SOUND = ""

-- Create a fresh timer. `length` is the total duration in seconds.
function Timers.new(name, length)
	return {
		name = (name ~= nil and name ~= "") and name or "Timer",
		length = math.max(0, length or 0),
		remaining = math.max(0, length or 0),
		paused = false,
		notify = false,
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

-- "1h 05:30" / "0:45" / "30s" style. Mirrors Alt1's getCountdownTimestamp.
function Timers.countdownLabel(totalSeconds)
	local h, m, s = Timers.toHMS(totalSeconds)
	if h > 0 then
		return h .. "h " .. pad2(m) .. ":" .. pad2(s)
	elseif m > 0 then
		return pad2(m) .. ":" .. pad2(s)
	else
		return s .. "s"
	end
end

---------------- persistence (PersistentDB; not exercised by the spec) ---------

local KEY = "persistent-timers"

function Timers.load()
	local list = PersistentDB:GetStructuredData(KEY)
	if type(list) ~= "table" then
		return {}
	end
	-- Defend against a hand-edited or older record: normalise every field.
	for _, t in ipairs(list) do
		t.name = t.name or "Timer"
		t.length = t.length or 0
		t.remaining = t.remaining or t.length or 0
		t.paused = t.paused == true
		t.notify = t.notify == true
		t.sound = t.sound or Timers.DEFAULT_SOUND
	end
	return list
end

function Timers.save(list)
	return PersistentDB:SetStructuredData(KEY, list)
end

return Timers
