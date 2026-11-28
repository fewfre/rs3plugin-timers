-- src/ui/overlay/notices.lua — The overlay's notice line under the timers: the time
-- while it isn't known, else the game clock hidden.

local M = {}

-- While main.lua doesn't know the time yet (app.timeStatus, src/time/sync.lua), in
-- place of the "game clock hidden" warning: timers that were running wait for it.
local TIME_NOTICES = {
	checking = {
		text = "Checking the time...",
		tip = "Timers that were running wait for the time, to count the time you were away."
			.. " The game clock gives only whole minutes, and right after a relog its reading may"
			.. " be an old one, so they can wait until its minute next changes (up to a minute).",
		-- Added only while plugin.json offers chat access (app.chatOffered; DORMANT:
		-- src/time/chat_clock.lua OFFERED).
		chatTip = " With chat access allowed (Plugin Hub), the exact time comes from a chat line"
			.. " instead, without the wait.",
	},
	unknown = {
		text = "Time unknown: show the game clock",
		tip = "Timers that were running can't count the time you were away until the plugin"
			.. " knows the time. Show the game clock (Settings > Interfaces > Game Clock).",
	},
	-- The same, while chat access isn't granted: it gives the time too (from a chat line).
	-- Only while plugin.json offers it (DORMANT: src/time/chat_clock.lua OFFERED).
	noChat = {
		text = "Time unknown: show clock / allow chat",
		tip = "Timers that were running can't count the time you were away until the plugin"
			.. " knows the time. Show the game clock (Settings > Interfaces > Game Clock), or"
			.. " allow this plugin chat access in the Plugin Hub: it then reads the time from"
			.. " a chat line it posts.",
	},
}
local WARN_TEXT = "Game clock hidden: timers will wait at login"
local WARN_TIP = "The game only updates its clock while the clock is shown. If it's still"
	.. " hidden at your next login, running timers wait until you show it (Settings >"
	.. " Interfaces > Game Clock) to count the time you were away."
M.WARN_TEXT = WARN_TEXT

-- The notice line, { text, tip }, or nil for none. app fields used: timeStatus,
-- chatOffered, clockStale.
function M.of(app)
	if app.timeStatus then
		local shown = TIME_NOTICES[app.timeStatus]
		if shown and shown.chatTip and app.chatOffered then
			return { text = shown.text, tip = shown.tip .. shown.chatTip }
		end
		return shown
	end
	if app.clockStale then
		return { text = WARN_TEXT, tip = WARN_TIP }
	end
end

return M
