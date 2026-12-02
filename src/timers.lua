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
---@field restartOn "activity"|"xp"|nil what restarts it (Timers.RESTART_ON: src/triggers/)
---@field xpSkill string? an XP timer's skill (a Timers.SKILLS key; nil: any skill)
---@field repeats boolean starts its next round as soon as it finishes (never with restartOn)
---@field repeatSound boolean once finished, its alarm plays every Timers.SOUND_EVERY s until dismissed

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
		-- rhythm (Timers.tick, settle). Never with `restartOn`, which restarts it already.
		repeats = false,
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
		-- What restarts it (Timers.RESTART_ON), nil for nothing: "activity" for the
		-- plugin window's "Add logout timer" (it finishes before the game's idle
		-- logout), "xp" for its "Add XP timer". Set only on such a preset; the add
		-- window keeps it when saving one (actions.saveTimer).
		restartOn = nil,
		-- An XP timer's skill (Timers.SKILLS), nil for any: only XP in it restarts it.
		xpSkill = nil,
	}
end

-- How often "Repeat sound until dismissed" plays the alarm again, in seconds.
Timers.SOUND_EVERY = 5

-- Where a finished timer can show in the game's own bars (src/ui/buff_bar.lua).
Timers.BUFF_BARS = { buff = true, debuff = true }

-- What can restart a timer (its `restartOn`): "activity", any player input
-- (src/triggers/activity.lua); "xp", an XP gain (in its `xpSkill`, else any skill:
-- src/triggers/xp.lua). Such a timer
-- counts from login: it starts over at load, and clock catch-ups skip it. Each
-- needs its module in main.lua's restartSources (checked at load).
Timers.RESTART_ON = { activity = true, xp = true }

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

-- A valid xpSkill for a timer that restarts on `restartOn`: `key` for an XP timer
-- and a known skill, else nil (any skill).
local function cleanSkill(restartOn, key)
	return restartOn == "xp" and Timers.SKILL_BY_KEY[key] and key or nil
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
-- and `remaining` isn't real yet. Timers.settle ends the wait.
function Timers.isWaiting(t)
	return t.endsAt ~= nil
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
-- finish as one), any other stays finished at 0.
local function runOut(t, over)
	if t.repeats and t.length > 0 then
		t.remaining = t.length - (over % t.length)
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
	if t.remaining > 0 and not Timers.isWaiting(t) then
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
end

-- Restart the timers that restart on `trigger` (a Timers.RESTART_ON key) and are
-- counting or finished (paused ones stay as they are), as it happens. `accepts(t)`
-- (optional) narrows it further (an XP timer's skill). Returns the ones that had
-- finished (a list, maybe empty), so the caller can redraw at once and take them
-- off the popup; the rest is only a new time, drawn at the next refresh.
function Timers.restartAllOn(list, trigger, accepts)
	local wereDone = {}
	for _, t in ipairs(list) do
		if t.restartOn == trigger and not t.paused and t.remaining < t.length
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
		if t.restartOn == trigger then
			return true
		end
	end
	return false
end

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

-- Apply an editor save to a timer. fields = { name, length, notify, pulse,
-- repeats, repeatSound, fillColour?, doneColour?, buffBar?, sound?, xpSkill? }
-- (sound nil keeps the current one; xpSkill counts only for an XP timer). A timer
-- with `restartOn` starts over, as at its trigger (a paused one stays paused).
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
	t.repeats = fields.repeats == true and not t.restartOn
	t.repeatSound = fields.repeatSound == true
	t.fillColour = Timers.cleanColour(fields.fillColour)
	t.doneColour = Timers.cleanColour(fields.doneColour)
	t.buffBar = Timers.BUFF_BARS[fields.buffBar] and fields.buffBar or nil
	t.xpSkill = cleanSkill(t.restartOn, fields.xpSkill)
	if fields.sound ~= nil then
		t.sound = fields.sound
	end
	if t.restartOn then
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
-- round it would be in by now).
function Timers.settle(list, now)
	local finished = {}
	for _, t in ipairs(list) do
		if Timers.isWaiting(t) then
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
				restartOn = Timers.RESTART_ON[t.restartOn] and t.restartOn or nil,
				xpSkill = cleanSkill(t.restartOn, t.xpSkill),
				repeats = t.repeats == true and not Timers.RESTART_ON[t.restartOn],
				repeatSound = t.repeatSound == true,
			}
			-- A timer that restarts on something counts from login (for activity,
			-- logging in resets the game's idle timer): it starts over at load, so
			-- neither the time away nor its end time counts. A paused one keeps what it
			-- had left, as paused timers do.
			local loaded = out[#out]
			if loaded.restartOn and not paused then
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
			restartOn = t.restartOn,
			xpSkill = t.xpSkill,
			repeats = t.repeats == true,
			repeatSound = t.repeatSound == true,
		}
		local at = now and nowFor and nowFor(t) or now
		local endsAt = t.endsAt or (at and Timers.isRunning(t) and at + t.remaining) or nil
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
