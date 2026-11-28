-- src/store.lua — PersistentDB access: the timer list and the settings.
--
-- The only module that touches PersistentDB, so the model (src/timers.lua) and the
-- settings' rules (src/settings.lua) stay pure. Stored values hold only strings,
-- numbers, booleans and tables, the types PersistentDB keeps.

local Timers = require("src/timers")
local Settings = require("src/settings")

local M = {}

-- The timers and when they were saved, in one value: one write, so they always
-- match. (Earlier builds kept them under two keys, "persistent-timers" and
-- "persistent-timers-clock", no longer read.)
local TIMERS_KEY = "persistent-timers-saved"
-- Every setting (src/settings.lua), under the name it had when it held only the
-- overlay's: renamed, it would lose the saved settings.
local SETTINGS_KEY = "persistent-timers-overlay"
local DEV_CHAT_KEY = "persistent-timers-dev-chat-access"
local DEV_PC_CLOCK_KEY = "persistent-timers-dev-pc-clock"

-- The saved timers (src/timers.lua's Timers.normalise: running ones wait for the
-- time with their end time), and when they were saved (wall seconds) or nil.
function M.loadTimers()
	local stored = PersistentDB:GetStructuredData(TIMERS_KEY)
	if type(stored) ~= "table" then
		return {}, nil
	end
	return Timers.normalise(stored.timers), Timers.finite(stored.savedAt)
end

-- Save the timers: running ones by their end time, `now` + what's left (wall
-- seconds; nil if the time isn't known), and `savedAt` (wall seconds, or nil) with
-- them. PersistentDB keeps numbers as 32-bit floats (seen in the client's store:
-- 34.86 comes back as 34.86000061035156), which near today's Unix time (~1.8e9 s)
-- can only hold multiples of 128 s, so times are stored as strings, which are exact.
-- `nowFor(t)` (optional): a timer's own `now` (Timers.toStored).
function M.saveTimers(list, now, savedAt, nowFor)
	PersistentDB:SetStructuredData(TIMERS_KEY, {
		savedAt = savedAt and string.format("%.3f", savedAt) or nil,
		timers = Timers.toStored(list, now, nowFor),
	})
end

-- Dev plugins only (src/time/chat_clock.lua): the plugin window's "Chat access"
-- checkbox, whether chatAccess is granted at every load (else revoked). On until
-- unticked. Not one of the settings (src/settings.lua): "Reset all settings" keeps it.
-- DORMANT with the chat fallback (src/time/chat_clock.lua).
function M.devChatAccess()
	local stored = PersistentDB:GetStructuredData(DEV_CHAT_KEY)
	return not (type(stored) == "table" and stored.on == false)
end

function M.setDevChatAccess(on)
	PersistentDB:SetStructuredData(DEV_CHAT_KEY, { on = on == true })
end

-- Dev plugins only (src/time/sync.lua readSystemTime): the plugin window's "Use PC clock"
-- checkbox. Unticked, the PC's clock is skipped at load, to test the fallbacks (the
-- game clock, the chat line). On until unticked; "Reset all settings" keeps it.
function M.devPcClock()
	local stored = PersistentDB:GetStructuredData(DEV_PC_CLOCK_KEY)
	return not (type(stored) == "table" and stored.on == false)
end

function M.setDevPcClock(on)
	PersistentDB:SetStructuredData(DEV_PC_CLOCK_KEY, { on = on == true })
end

-- The settings (src/settings.lua: missing or invalid fields take the defaults).
function M.loadSettings()
	return Settings.fromStored(PersistentDB:GetStructuredData(SETTINGS_KEY))
end

function M.saveSettings(settings)
	PersistentDB:SetStructuredData(SETTINGS_KEY, Settings.toStored(settings))
end

-- Forget the saved settings (overlay, popups, alarms, default colours): loadSettings()
-- gives the defaults again, as for a fresh install. Timers are kept.
function M.resetSettings()
	PersistentDB:Delete(SETTINGS_KEY)
end

return M
