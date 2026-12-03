-- src/store.lua — PersistentDB access: the timer list, the settings, and the
-- open stopwatches.
--
-- The only module that touches PersistentDB, so the model (src/timers.lua) and the
-- settings' rules (src/settings.lua) stay pure. Stored values hold only strings,
-- numbers, booleans, and tables, the types PersistentDB keeps.

local Timers = require("src/timers")
local Settings = require("src/settings")

local M = {}

-- The timers and when they were saved, in one value: one write, so they always
-- match.
local TIMERS_KEY = "persistent-timers-saved"
-- Every setting (src/settings.lua).
local SETTINGS_KEY = "persistent-timers-settings"
local DEV_CHAT_KEY = "persistent-timers-dev-chat-access"
local DEV_PC_CLOCK_KEY = "persistent-timers-dev-pc-clock"
-- The player's own login music volume, while "Custom volume" holds that option
-- (src/sound/controller.lua).
local LOGIN_MUSIC_KEY = "persistent-timers-original-login-music"
-- The open stopwatches (src/ui/stopwatch.lua).
local STOPWATCHES_KEY = "persistent-timers-stopwatches"

-- The saved timers (src/timers.lua's Timers.normalise: running ones wait for the
-- time with their end time), and when they were saved (wall seconds) or nil.
function M.loadTimers()
	local stored = PersistentDB:GetStructuredData(TIMERS_KEY)
	if type(stored) ~= "table" then
		return {}, nil
	end
	return Timers.normalise(stored.timers), Timers.finite(stored.savedAt)
end

-- Save the timers (Timers.toStored: running ones by their end time) with `savedAt`.
-- `now` and `savedAt` are wall seconds, nil while the time isn't known; `nowFor(t)`
-- (optional) gives a timer's own `now`. Times are stored as strings: PersistentDB
-- keeps numbers as 32-bit floats, only multiples of 128 s near today's Unix time.
function M.saveTimers(list, now, savedAt, nowFor)
	PersistentDB:SetStructuredData(TIMERS_KEY, {
		savedAt = savedAt and string.format("%.3f", savedAt) or nil,
		timers = Timers.toStored(list, now, nowFor),
	})
end

-- Dev plugins only: the plugin window's "Chat access" checkbox, whether chatAccess
-- is granted at every load (else revoked; src/time/chat_clock.lua). On until
-- unticked, and not one of the settings, so "Reset all settings" keeps it.
-- DORMANT with the chat fallback.
function M.devChatAccess()
	local stored = PersistentDB:GetStructuredData(DEV_CHAT_KEY)
	return not (type(stored) == "table" and stored.on == false)
end

function M.setDevChatAccess(on)
	PersistentDB:SetStructuredData(DEV_CHAT_KEY, { on = on == true })
end

-- Dev plugins only: the plugin window's "Use PC clock" checkbox. Unticked, the PC's
-- clock is skipped at load (src/time/sync.lua), to test the game clock and the chat
-- line. On until unticked; "Reset all settings" keeps it.
function M.devPcClock()
	local stored = PersistentDB:GetStructuredData(DEV_PC_CLOCK_KEY)
	return not (type(stored) == "table" and stored.on == false)
end

function M.setDevPcClock(on)
	PersistentDB:SetStructuredData(DEV_PC_CLOCK_KEY, { on = on == true })
end

-- While "Custom volume" holds the client's login music option: the player's own
-- value, and the level the plugin set it to; else nil. Saved, not just kept in
-- memory: should a crash leave the option at that level, the next load puts the
-- player's value back rather than take that level for it.
local function whole(n)
	-- An integer, as the option gave it: PersistentDB hands numbers back as floats.
	return type(n) == "number" and math.tointeger(math.floor(n + 0.5)) or nil
end

function M.loginMusic()
	local stored = PersistentDB:GetStructuredData(LOGIN_MUSIC_KEY)
	if type(stored) ~= "table" or whole(stored.volume) == nil then
		return nil, nil
	end
	return whole(stored.volume), whole(stored.level)
end

-- Remember them (numbers), or forget them (nil) once put back.
function M.setLoginMusic(volume, level)
	if volume == nil then
		PersistentDB:Delete(LOGIN_MUSIC_KEY)
	else
		PersistentDB:SetStructuredData(LOGIN_MUSIC_KEY, { volume = volume, level = level })
	end
end

-- A count stored as a string (or a number, should one be found), as a whole
-- number of 0 or more; else nil.
local function count(v)
	local n = math.tointeger(tonumber(v))
	return n and n >= 0 and n or nil
end

---@class StoredStopwatch
---@field cs integer its time, in centiseconds
---@field laps integer[] the time at each lap kept (centiseconds), oldest first
---@field dropped integer laps before those, no longer kept (for the laps' numbers)
---@field x integer? its window's position, once known
---@field y integer?

-- The saved stopwatches, oldest first; any that don't read back are dropped.
---@return StoredStopwatch[]
function M.loadStopwatches()
	local stored = PersistentDB:GetStructuredData(STOPWATCHES_KEY)
	local list = {}
	if type(stored) ~= "table" or type(stored.stopwatches) ~= "table" then
		return list
	end
	for _, s in ipairs(stored.stopwatches) do
		local cs = type(s) == "table" and count(s.cs)
		if cs then
			local laps = {}
			for _, at in ipairs(type(s.laps) == "table" and s.laps or {}) do
				laps[#laps + 1] = count(at)
			end
			list[#list + 1] = { cs = cs, laps = laps, dropped = count(s.dropped) or 0, x = whole(s.x), y = whole(s.y) }
		end
	end
	return list
end

-- Save the open stopwatches. The times are strings: PersistentDB keeps numbers
-- as 32-bit floats, exact in centiseconds only to about 46 hours.
---@param list StoredStopwatch[]
function M.saveStopwatches(list)
	local stored = {}
	for i, s in ipairs(list) do
		local laps = {}
		for k, at in ipairs(s.laps) do
			laps[k] = tostring(at)
		end
		stored[i] = { cs = tostring(s.cs), laps = laps, dropped = tostring(s.dropped or 0), x = s.x, y = s.y }
	end
	PersistentDB:SetStructuredData(STOPWATCHES_KEY, { stopwatches = stored })
end

-- The settings (src/settings.lua: missing or invalid fields take the defaults).
function M.loadSettings()
	return Settings.fromStored(PersistentDB:GetStructuredData(SETTINGS_KEY))
end

---@param settings Settings
function M.saveSettings(settings)
	PersistentDB:SetStructuredData(SETTINGS_KEY, Settings.toStored(settings))
end

-- Forget the saved settings (overlay, popups, alarms, default colours): loadSettings()
-- gives the defaults again, as for a fresh install. Timers are kept.
function M.resetSettings()
	PersistentDB:Delete(SETTINGS_KEY)
end

return M
