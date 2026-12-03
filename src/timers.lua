-- src/timers.lua — The timer model: counting down, pausing, restarting, edits,
-- formatting, and parsing (ported from Alt1Timers).
--
-- No API calls: every function works on plain tables and strings, so
-- spec/timers_spec.lua runs it on plain Lua 5.4. Saving is src/store.lua's.
--
-- How it differs from Alt1's model:
--   * Alt1 stored {start, length, paused} as wall-clock epoch ms and worked out
--     progress from Date.now(). The plugin sandbox has no `os` clock: the time comes
--     from the PC's clock at load, else the game clock (or the dormant chat line),
--     through src/time/sync.lua. So in a session `remaining` (seconds) counts down
--     per logic tick (pause stops it), and a save stores a running timer's end time
--     (Timers.toStored), the wall-clock second it finishes. Loaded, a running timer
--     waits with that `endsAt` until the time is known (Timers.isWaiting), then
--     Timers.settle works out what's left.
--   * `notify` is an in-game popup, and `sound` a src/sound/list.lua key (a game
--     sound, by name).
-- `remaining` goes down by a fixed 1/50 s per Event.Logic tick: Logic keeps real
-- time, 3,000 ticks a minute through loading screens, lag, high graphics, and the
-- game minimised (checked in the client against the game clock, Nov 2026).

local Timers = {}

local HOUR, MIN, SEC = 3600, 60, 1

-- A new timer's sound, and a loaded one's without any: "" is "None", so new timers
-- are silent, as in Alt1. The model and the editor's sound list both use it.
Timers.DEFAULT_SOUND = ""

---@alias TimerKind "logout"|"xp"|"alarm"

---@class Timer
---@field name string "" shows the duration instead (Timers.displayName)
---@field length number seconds
---@field remaining number seconds (while waiting: the full length, standing in)
---@field endsAt number? wall seconds it ends: set while it waits for the time (Timers.isWaiting)
---@field paused boolean
---@field notify boolean popup when finished
---@field pulse boolean pulse the row while finished
---@field sound string its alarm, a src/sound/list.lua key ("" for none)
---@field fillColour string? bar colour while running, "RRGGBB" (nil: the default)
---@field doneColour string? bar colour once finished, "RRGGBB" (nil: the default)
---@field buffBar "buff"|"debuff"|nil the game bar it shows in once finished (src/ui/buff_bar.lua)
---@field repeats boolean starts its next round as soon as it finishes (never for a logout or XP timer)
---@field repeatSound boolean once finished, its alarm plays every Timers.SOUND_EVERY s until dismissed
---@field untilDismissed boolean a repeating timer's (or alarm's) "Show until dismissed": once it goes off, `wentOff`
---@field wentOff boolean? a repeating timer (or alarm) with untilDismissed that went off, until dismissed (Timers.isAlerting)
---@field kind TimerKind? what sort of timer it is (Timers.KINDS); nil: a plain one
---@field xpSkill string? an XP timer's skill (a Timers.SKILLS key; nil: any skill)
---@field atMinute integer? an alarm's time of day, minutes past 00:00 UTC
---@field atDay integer? an alarm's day, 0 (Sunday) to 6; nil: every day
---@field aligning boolean? an alarm waiting for the time, to be placed then (not saved; Timers.align)

-- Create a fresh timer. `length` is the total duration in seconds.
-- A blank name is kept blank: Timers.displayName shows the duration instead.
---@return Timer
function Timers.new(name, length)
	return {
		name = Timers.cleanName(name) or "",
		length = math.max(0, length or 0),
		remaining = math.max(0, length or 0),
		paused = false,
		-- Starts its next round as soon as it finishes (after the alarm), keeping its
		-- rhythm (Timers.tick, settle). Never for a timer with a trigger
		-- (Timers.restartOn), which restarts it already; always for an alarm.
		repeats = false,
		-- A repeating one's "Show until dismissed": once it goes off, it shows so
		-- (ALARM, pulse, buff bar) until dismissed (`wentOff`, Timers.isAlerting).
		untilDismissed = false,
		notify = false,
		pulse = false,
		buffBar = nil,
		sound = Timers.DEFAULT_SOUND, -- silent by default; single source of truth
		-- Its alarm plays again every few seconds once it finishes, until dismissed
		-- (src/sound/controller.lua).
		repeatSound = false,
		-- Optional, nil for the defaults: bar colours ("RRGGBB", Timers.cleanColour)
		-- while running and once finished, and the game bar to show it in once
		-- finished (Timers.BUFF_BARS).
		fillColour = nil,
		doneColour = nil,
		-- What sort of timer it is (Timers.KINDS), nil for a plain one.
		kind = nil,
		-- An XP timer's skill (Timers.SKILLS), nil for any: only XP in it restarts it.
		xpSkill = nil,
	}
end

-- How often "Repeat sound until dismissed" plays the alarm again, in seconds.
Timers.SOUND_EVERY = 5

---------------------------------------------------------------- kinds ----
-- What sort of timer it is (`kind`), nil for a plain one. Set when it's made from
-- one of the plugin window's presets, and kept when the add window saves it
-- (actions.saveTimer):
--   "logout"  "Add logout timer": starts over on any player activity, finishing
--             before the game's idle logout (src/triggers/activity.lua);
--   "xp"      "Add XP timer": starts over on an XP gain, in its `xpSkill` if set
--             (src/triggers/xp.lua);
--   "alarm"   "Add alarm": goes off at a time of day, `atMinute`, every day or on
--             its `atDay` (below).
-- A kind's own fields are kept only on a timer of that kind (Timers.normalise).
Timers.KINDS = { logout = true, xp = true, alarm = true }

-- What restarts a timer of a kind that restarts on something: its trigger, a key
-- of main.lua's restartSources (checked at load). Such a timer counts from login:
-- it starts over at load, clock catch-ups skip it, and it never repeats (its
-- trigger restarts it already).
Timers.TRIGGERS = { logout = "activity", xp = "xp" }

-- The trigger that restarts `t` (a Timers.TRIGGERS value), or nil.
function Timers.restartOn(t)
	return Timers.TRIGGERS[t.kind]
end

-------------------------------------------------------------- alarms ----
-- An alarm goes off at a time of day (UTC, the game's time), every day or once a
-- week on its day: a repeating timer a day or a week long, placed to end then
-- (Timers.align). Its rounds then keep step as any repeating timer's do, across
-- logouts too. It can't be restarted: it follows the clock. Paused, it's off (it
-- doesn't go off); resumed, it's placed at its next time again
-- (src/timer_actions.lua).

Timers.DAY, Timers.WEEK = 24 * HOUR, 7 * 24 * HOUR

-- The plugin window's presets: the game's daily reset (00:00 UTC) and weekly reset
-- (Wednesday, 00:00 UTC).
Timers.RESETS = {
	daily = { name = "Daily reset", atMinute = 0 },
	weekly = { name = "Weekly reset", atMinute = 0, atDay = 3 },
}

function Timers.isAlarm(t)
	return t.kind == "alarm"
end

-- `v` as a whole number from `low` to `high`, else nil. PersistentDB gives numbers
-- back as floats (425.0), so a whole float counts.
local function wholeIn(v, low, high)
	v = tonumber(v)
	v = v and math.tointeger(v)
	return v and v >= low and v <= high and v or nil
end
-- A valid time of day (whole minutes, 0 to 23:59), else nil.
local function cleanMinute(v)
	return wholeIn(v, 0, 24 * 60 - 1)
end
-- A valid day (0, Sunday, to 6), else nil (every day).
local function cleanDay(v)
	return wholeIn(v, 0, 6)
end

-- An alarm's round: a day, or a week for one with a day.
function Timers.alarmPeriod(t)
	return t.atDay and Timers.WEEK or Timers.DAY
end

-- Seconds from `now` (Unix seconds) to an alarm's next time: more than 0, at most
-- its period. 1 Jan 1970 was a Thursday, so a week's phase counts from 4 days in.
function Timers.untilAlarm(t, now)
	local period = Timers.alarmPeriod(t)
	local target = (t.atDay or 0) * Timers.DAY + t.atMinute * MIN
	local phase = t.atDay and (now + 4 * Timers.DAY) % Timers.WEEK or now % Timers.DAY
	local left = (target - phase) % period
	return left > 0 and left or period
end

-- A new alarm, waiting to be placed (Timers.align) once it's saved.
---@return Timer
function Timers.newAlarm(name, atMinute, atDay)
	local t = Timers.new(name, 0)
	t.kind = "alarm"
	t.atMinute = cleanMinute(atMinute) or 0
	t.atDay = cleanDay(atDay)
	t.length = Timers.alarmPeriod(t)
	t.remaining = t.length
	t.repeats = true
	t.aligning = true
	return t
end

-- Place an alarm at its next time from `now` (Unix seconds). With `now` nil (the
-- time unknown), a running one waits until it's known (Timers.settle places it
-- then). An alarm waits only so (`aligning`): a saved end (`endsAt`, kept while it
-- waits) is only when it was due, which tells settle whether it went off while
-- away. A paused one stays paused; resuming places it again.
function Timers.align(t, now)
	t.length = Timers.alarmPeriod(t)
	if now then
		t.remaining = Timers.untilAlarm(t, now)
		t.endsAt, t.aligning = nil, nil
	elseif t.paused then
		-- Placed when resumed; never shown as finished (a save left with nothing:
		-- the full length).
		t.remaining = t.remaining > 0 and math.min(t.remaining, t.length) or t.length
	else
		t.remaining = t.length
		t.aligning = true
	end
end

-- Where a finished timer can show in the game's own bars (src/ui/buff_bar.lua).
Timers.BUFF_BARS = { buff = true, debuff = true }

-- The skills an XP timer can watch, in the editor's order: the key is the
-- SkillType name, `id` its number (the official docs' SkillType, which
-- Event.SkillTransmit's `skill` gives), and `label` the game's name for it.
Timers.SKILLS = {
	{ key = "AGILITY", id = 16, label = "Agility" },
	{ key = "ARCHAEOLOGY", id = 27, label = "Archaeology" },
	{ key = "ATTACK", id = 0, label = "Attack" },
	{ key = "HITPOINTS", id = 3, label = "Constitution" },
	{ key = "CONSTRUCTION", id = 22, label = "Construction" },
	{ key = "COOKING", id = 7, label = "Cooking" },
	{ key = "CRAFTING", id = 12, label = "Crafting" },
	{ key = "DEFENCE", id = 1, label = "Defence" },
	{ key = "DIVINATION", id = 25, label = "Divination" },
	{ key = "DUNGEONEERING", id = 24, label = "Dungeoneering" },
	{ key = "FARMING", id = 19, label = "Farming" },
	{ key = "FIREMAKING", id = 11, label = "Firemaking" },
	{ key = "FISHING", id = 10, label = "Fishing" },
	{ key = "FLETCHING", id = 9, label = "Fletching" },
	{ key = "HERBLORE", id = 15, label = "Herblore" },
	{ key = "HUNTER", id = 21, label = "Hunter" },
	{ key = "INVENTION", id = 26, label = "Invention" },
	{ key = "MAGIC", id = 6, label = "Magic" },
	{ key = "MINING", id = 14, label = "Mining" },
	{ key = "NECROMANCY", id = 28, label = "Necromancy" },
	{ key = "PRAYER", id = 5, label = "Prayer" },
	{ key = "RANGED", id = 4, label = "Ranged" },
	{ key = "RUNECRAFTING", id = 20, label = "Runecrafting" },
	{ key = "SLAYER", id = 18, label = "Slayer" },
	{ key = "SMITHING", id = 13, label = "Smithing" },
	{ key = "STRENGTH", id = 2, label = "Strength" },
	{ key = "SUMMONING", id = 23, label = "Summoning" },
	{ key = "THIEVING", id = 17, label = "Thieving" },
	{ key = "WOODCUTTING", id = 8, label = "Woodcutting" },
}
-- Timers.SKILLS entries by key.
Timers.SKILL_BY_KEY = {}
for _, skill in ipairs(Timers.SKILLS) do
	Timers.SKILL_BY_KEY[skill.key] = skill
end

-- A valid xpSkill for a timer of `kind`: `key` for an XP timer and a known skill,
-- else nil (any skill).
local function cleanSkill(kind, key)
	return kind == "xp" and Timers.SKILL_BY_KEY[key] and key or nil
end

-- A bar colour as stored (src/ui/colour.lua): six hex digits, upper case ("2F5F7F"),
-- or nil for none (anything else). Strings, as PersistentDB keeps numbers as 32-bit
-- floats.
function Timers.cleanColour(value)
	if type(value) ~= "string" or not value:match("^%x%x%x%x%x%x$") then
		return nil
	end
	return value:upper()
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

-- Loaded running, waiting for the time to be known: `endsAt` (wall seconds) is set
-- and `remaining` isn't real yet. Timers.settle ends the wait. (An alarm waits to
-- be placed, `aligning`, with or without an `endsAt`: Timers.align.)
function Timers.isWaiting(t)
	return t.endsAt ~= nil or t.aligning == true
end

-- True while the timer is counting down (not paused, not finished).
function Timers.isRunning(t)
	return not Timers.isPaused(t) and t.remaining > 0
end

-- True once it has run out and stays so (a repeating timer goes on to its next
-- round instead; a waiting one isn't known to have run out yet).
function Timers.isFinished(t)
	return not Timers.isWaiting(t) and t.remaining <= 0
end

-- True while Timers.pause would pause it: counting down, and not waiting.
function Timers.canPause(t)
	return Timers.isRunning(t) and not Timers.isWaiting(t)
end

function Timers.anyWaiting(list)
	for _, t in ipairs(list) do
		if Timers.isWaiting(t) then
			return true
		end
	end
	return false
end

-- A timer whose time ran out `over` seconds ago: a repeating one is that far into
-- its next round (so it keeps its rhythm, a logout included; rounds missed meanwhile
-- finish as one), and with untilDismissed, went off until dismissed; any other
-- stays finished at 0.
local function runOut(t, over)
	if t.repeats and t.length > 0 then
		t.remaining = t.length - (over % t.length)
		t.wentOff = t.untilDismissed or nil
	else
		t.remaining = 0
	end
end

-- Decrement a running timer by `dt` seconds. Returns true on the single tick
-- where it crosses zero (its "just finished" event), so callers fire the
-- finish handler exactly once; a repeating one is then already in its next round.
function Timers.tick(t, dt)
	if Timers.isPaused(t) or Timers.isWaiting(t) or t.remaining <= 0 then
		return false
	end
	local was = t.remaining
	t.remaining = was - dt
	if was > 0 and t.remaining <= 0 then
		runOut(t, -t.remaining)
		return true
	end
	return false
end

-- (Not while waiting: what's left isn't known yet.)
function Timers.pause(t)
	if Timers.canPause(t) then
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
	t.endsAt = nil
	t.wentOff = nil
end

-- Showing that it went off (DONE or ALARM; its pulse and buff bar entry): finished,
-- or a repeating timer (or alarm) with "Show until dismissed" that went off and isn't
-- dismissed yet (`wentOff`), while its next round already counts. Not while it
-- waits for the time (loaded, it shows WAITING until settled). src/timer_actions.lua's
-- dismiss() and its callers are what clear `wentOff`.
function Timers.isAlerting(t)
	return not Timers.isWaiting(t) and (t.remaining <= 0 or t.wentOff == true)
end

-- Restart the timers that restart on `trigger` (a Timers.TRIGGERS value) and are
-- counting or finished (paused ones stay as they are), as it happens. `accepts(t)`
-- (optional) narrows it further (an XP timer's skill). Returns the ones that had
-- finished (a list, maybe empty), so the caller can redraw at once and take them
-- off the popup; the rest is only a new time, drawn at the next refresh.
function Timers.restartAllOn(list, trigger, accepts)
	local wereDone = {}
	for _, t in ipairs(list) do
		if Timers.restartOn(t) == trigger and not t.paused and t.remaining < t.length
			and (not accepts or accepts(t)) then
			if t.remaining <= 0 then
				wereDone[#wereDone + 1] = t
			end
			Timers.restart(t)
		end
	end
	return wereDone
end

-- Whether any timer in the list restarts on `trigger`.
function Timers.anyRestartOn(list, trigger)
	for _, t in ipairs(list) do
		if Timers.restartOn(t) == trigger then
			return true
		end
	end
	return false
end

-- `timer`'s place in `list`, nil if it isn't there.
function Timers.indexOf(list, timer)
	for i, t in ipairs(list) do
		if t == timer then
			return i
		end
	end
end

-- Move `timer` one place up (delta -1) or down (+1) in `list`, in place.
-- Returns true if it moved (false at either end, or if it isn't in the list).
function Timers.move(list, timer, delta)
	local i = Timers.indexOf(list, timer)
	local j = i and i + delta
	if not j or j < 1 or j > #list then
		return false
	end
	list[i], list[j] = list[j], list[i]
	return true
end

-- Apply an editor save to a timer. fields = { name, length, notify, pulse,
-- repeats, repeatSound, fillColour?, doneColour?, buffBar?, sound?, xpSkill?,
-- atMinute?, atDay? } (sound nil keeps the current one; xpSkill counts only for an
-- XP timer; atMinute and atDay only for an alarm, which the caller then places with
-- Timers.align: length and repeats don't apply to it). A timer with a trigger
-- (Timers.restartOn) starts over, as at its trigger (a paused one stays paused).
-- Otherwise, like Alt1, which kept the start time: elapsed time is kept when the
-- length changes. A timer whose new length is
-- already used up finishes there and then (paused or not): returns true, so the
-- caller fires its finish (alarm, popup); a repeating one goes on into its next
-- round. A finished timer stays finished until restarted, unless the edit turns
-- Repeat on: then it starts its first round. Pause state is otherwise kept.
function Timers.applyEdit(t, fields)
	local wasRepeating = t.repeats == true
	t.name = Timers.cleanName(fields.name) or ""
	t.notify = fields.notify == true
	t.pulse = fields.pulse == true
	t.repeats = fields.repeats == true and not Timers.restartOn(t)
	t.untilDismissed = fields.untilDismissed == true and (t.repeats or Timers.isAlarm(t))
	if not t.untilDismissed then
		t.wentOff = nil
	end
	t.repeatSound = fields.repeatSound == true
	t.fillColour = Timers.cleanColour(fields.fillColour)
	t.doneColour = Timers.cleanColour(fields.doneColour)
	t.buffBar = Timers.BUFF_BARS[fields.buffBar] and fields.buffBar or nil
	t.xpSkill = cleanSkill(t.kind, fields.xpSkill)
	if fields.sound ~= nil then
		t.sound = fields.sound
	end
	if Timers.isAlarm(t) then
		t.atMinute = cleanMinute(fields.atMinute) or t.atMinute or 0
		t.atDay = cleanDay(fields.atDay)
		t.length = Timers.alarmPeriod(t)
		t.repeats = true
		return false
	end
	if Timers.restartOn(t) then
		local paused = t.paused
		t.length = fields.length or t.length
		Timers.restart(t)
		t.paused = paused
		return false
	end
	if fields.length and fields.length ~= t.length then
		if Timers.isWaiting(t) then
			-- Elapsed time kept: the end moves by the change in length. Timers.settle
			-- sees whether that's already past.
			t.endsAt = t.endsAt + (fields.length - t.length)
			t.length = fields.length
			t.remaining = fields.length
			return false
		end
		if t.remaining <= 0 then
			t.length = fields.length -- finished: stays so (unless Repeat was just turned on: below)
		else
			local over = (t.length - t.remaining) - fields.length -- elapsed past the new length
			t.length = fields.length
			if over >= 0 then
				t.paused = false
				runOut(t, over)
				return true
			end
			t.remaining = -over -- what's left of the new length
		end
	end
	-- Repeat just turned on for a finished timer: a repeating timer never sits
	-- finished, so it starts (its alarm already played, so this is no finish).
	if t.repeats and not wasRepeating and t.remaining <= 0 and not Timers.isWaiting(t) then
		Timers.restart(t)
	end
	return false
end

-- The time is known (`now`, wall seconds): every waiting timer gets what's left of
-- it (its end less now, at most its length) and stops waiting. Returns those that
-- ran out while away, to fire their finishes (a repeating one is then in the
-- round it would be in by now). An alarm is placed at its next time; it finishes
-- (once) if its saved end has passed.
function Timers.settle(list, now)
	local finished = {}
	for _, t in ipairs(list) do
		if Timers.isAlarm(t) and Timers.isWaiting(t) then
			local missed = t.endsAt ~= nil and t.endsAt <= now
			Timers.align(t, now)
			if missed then
				t.wentOff = t.untilDismissed or nil
				finished[#finished + 1] = t
			end
		elseif Timers.isWaiting(t) then
			local left = t.endsAt - now
			t.endsAt = nil
			if left <= 0 or t.length <= 0 then -- a zero-length one is over at once
				runOut(t, math.max(0, -left))
				finished[#finished + 1] = t
			else
				t.remaining = math.min(t.length, left)
			end
		end
	end
	return finished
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

-- Above this, the countdown shows days and hours instead of hours, minutes, and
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

local WEEKDAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

-- The day and month (1-12) of a day count since 1 Jan 1970 (Howard Hinnant's
-- civil_from_days, for days on or after it).
local function dayMonth(days)
	local z = days + 719468
	local doe = z % 146097
	local yoe = (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365
	local doy = doe - (365 * yoe + yoe // 4 - yoe // 100)
	local mp = (5 * doy + 2) // 153
	return doy - (153 * mp + 2) // 5 + 1, mp < 10 and mp + 3 or mp - 9
end

-- When a timer ends, for its tooltip: "ends 14:32 UTC" (game time is UTC), or
-- "ends Thu 27 Nov, 14:32 UTC" on another day. `endsAt` and `now` are Unix
-- seconds; the minute is rounded down.
function Timers.endTimeLabel(endsAt, now)
	local at = math.floor(endsAt)
	local days, inDay = at // 86400, at % 86400
	local clock = pad2(inDay // HOUR) .. ":" .. pad2(inDay % HOUR // MIN) .. " UTC"
	if days == math.floor(now) // 86400 then
		return "ends " .. clock
	end
	local day, month = dayMonth(days)
	return "ends " .. WEEKDAYS[(days + 4) % 7 + 1] .. " " .. day .. " " .. MONTHS[month] .. ", " .. clock
end

----------------------------------------------------------- form input ----

-- The longest timer: 999:59:59, the most the editor's fields show (hours take
-- three digits).
Timers.MAX_LENGTH = 999 * HOUR + 59 * MIN + 59 * SEC

-- Parse the editor's hours, minutes, and seconds text into seconds (the editor
-- fills its fields from Timers.toHMS). Blank (or nil) counts as 0; minutes and
-- seconds may be over 59 (90 minutes is 1:30:00). Anything over MAX_LENGTH is
-- saved as MAX_LENGTH, so it opens again in the fields. Returns seconds, or nil
-- plus a message for the user (Alt1's check: "Must have a total time greater than 0").
function Timers.parseDuration(hoursText, minutesText, secondsText)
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
	local h, m, s = whole(hoursText), whole(minutesText), whole(secondsText)
	if not h or not m or not s then
		return nil, "The time must be whole numbers"
	end
	local total = (h * 60 + m) * 60 + s
	if total <= 0 then
		return nil, "Must have a total time greater than 0"
	end
	return math.min(total, Timers.MAX_LENGTH)
end

-- Parse an alarm's hours and minutes text (UTC) into minutes past 00:00. Blank
-- counts as 0. Returns the minutes, or nil plus a message for the user.
function Timers.parseTimeOfDay(hoursText, minutesText)
	local function whole(text)
		text = (text or ""):match("^%s*(.-)%s*$")
		if text == "" then
			return 0
		end
		return text:match("^%d+$") and tonumber(text) or nil
	end
	local h, m = whole(hoursText), whole(minutesText)
	if not h or not m or h > 23 or m > 59 then
		return nil, "The time must be 00:00 to 23:59"
	end
	return h * 60 + m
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

-- An alarm's label, for a blank name: the reset it's at ("Daily reset",
-- Timers.RESETS), else its time ("Daily 07:05 UTC", "Mon 07:05 UTC").
function Timers.alarmLabel(t)
	local at = t.atMinute or 0
	for _, reset in pairs(Timers.RESETS) do
		if reset.atMinute == at and reset.atDay == t.atDay then
			return reset.name
		end
	end
	return (t.atDay and WEEKDAYS[t.atDay + 1] or "Daily") .. " " .. pad2(at // 60) .. ":" .. pad2(at % 60) .. " UTC"
end

-- Name shown for a timer: its own, or its duration like Alt1 ("1h 30m"); an
-- alarm's, its time.
function Timers.displayName(t)
	return Timers.cleanName(t.name) or (Timers.isAlarm(t) and Timers.alarmLabel(t)) or Timers.initialLabel(t.length)
end

----------------------------------------------------------- persistence ----

-- A stored value as a finite number, else nil ("1e999" or "nan" would break the
-- countdown and its labels). src/store.lua checks the save time with it too.
function Timers.finite(v)
	v = tonumber(v)
	if v and v == v and v ~= math.huge and v ~= -math.huge then
		return v
	end
end
local finite = Timers.finite

-- Normalise a stored list (hand-edited or corrupt) into valid timers. Non-table
-- entries are dropped. A running timer saved with an end time (`endsAt`, a string
-- or a number) waits for the time to be known (Timers.isWaiting); one saved without
-- (it started while the time wasn't known) carries on from its `remaining`, late
-- by the time away rather than early. Returns a new list.
function Timers.normalise(list)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	for _, t in ipairs(list) do
		if type(t) == "table" then
			local length = math.max(0, finite(t.length) or 0)
			local paused = t.paused == true
			local kind = Timers.KINDS[t.kind] and t.kind or nil
			local endsAt = not paused and finite(t.endsAt) or nil
			out[#out + 1] = {
				name = type(t.name) == "string" and t.name or "",
				length = length,
				-- While waiting, the full length stands in (what's shown is "waiting").
				remaining = endsAt and length or math.max(0, math.min(finite(t.remaining) or length, length)),
				endsAt = endsAt,
				paused = paused,
				notify = t.notify == true,
				pulse = t.pulse == true,
				sound = type(t.sound) == "string" and t.sound or Timers.DEFAULT_SOUND,
				fillColour = Timers.cleanColour(t.fillColour),
				doneColour = Timers.cleanColour(t.doneColour),
				buffBar = Timers.BUFF_BARS[t.buffBar] and t.buffBar or nil,
				kind = kind,
				xpSkill = cleanSkill(kind, t.xpSkill),
				repeats = t.repeats == true and not Timers.TRIGGERS[kind],
				repeatSound = t.repeatSound == true,
			}
			local loaded = out[#out]
			if kind == "alarm" then
				-- An alarm: a day or a week long, repeating. A running one waits to be
				-- placed once the time is known (settle), its saved end (if any) kept as
				-- when it was due; a paused one keeps what it had left, as shown.
				loaded.atMinute, loaded.atDay = cleanMinute(t.atMinute) or 0, cleanDay(t.atDay)
				loaded.repeats = true
				Timers.align(loaded, nil)
			end
			-- Went off and not dismissed: still so (a paused one was dismissed).
			loaded.untilDismissed = t.untilDismissed == true and loaded.repeats
			loaded.wentOff = t.wentOff == true and loaded.untilDismissed and not loaded.paused or nil
			-- A timer that restarts on something counts from login (for activity,
			-- logging in resets the game's idle timer): it starts over at load, so
			-- neither the time away nor its end time counts. A paused one keeps what it
			-- had left, as paused timers do.
			if Timers.restartOn(loaded) and not paused then
				loaded.endsAt = nil
				loaded.remaining = length
			end
		end
	end
	return out
end

-- The list as stored. A running timer by its end time: `now` plus what's left (wall
-- seconds, as a string: PersistentDB keeps numbers as 32-bit floats, 128-s steps
-- near today's Unix time), or a waiting one's own end time. Paused and finished
-- ones, and every one while `now` is nil (the time unknown), by what's left.
-- `nowFor(t)` (optional) gives a timer's own `now`: main.lua errs late on the end
-- times of timers that counted real ticks while the clock isn't exact.
function Timers.toStored(list, now, nowFor)
	local out = {}
	for i, t in ipairs(list) do
		local entry = {
			name = t.name,
			length = t.length,
			paused = t.paused == true,
			notify = t.notify == true,
			pulse = t.pulse == true,
			sound = t.sound,
			fillColour = t.fillColour,
			doneColour = t.doneColour,
			buffBar = t.buffBar,
			kind = t.kind,
			xpSkill = t.xpSkill,
			repeats = t.repeats == true,
			repeatSound = t.repeatSound == true,
			untilDismissed = t.untilDismissed == true,
			wentOff = t.wentOff or nil,
			atMinute = t.atMinute,
			atDay = t.atDay,
		}
		local at = now and nowFor and nowFor(t) or now
		local endsAt = t.endsAt or (at and not t.aligning and Timers.isRunning(t) and at + t.remaining) or nil
		if endsAt then
			entry.endsAt = string.format("%.3f", endsAt)
		else
			entry.remaining = t.remaining
		end
		out[i] = entry
	end
	return out
end

return Timers
