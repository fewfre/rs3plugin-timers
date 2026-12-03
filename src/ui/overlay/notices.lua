-- src/ui/overlay/notices.lua — The overlay's notice line under the timers: the time
-- while it isn't known, else the game clock hidden.

local M = {}

-- While the time isn't known yet (app.timeStatus, src/time/sync.lua), in
-- place of the "game clock hidden" warning: timers that were running wait for it.
local TIME_NOTICES = {
	checking = {
		text = "Checking the time...",
		tip = "Running timers wait for the current time, to count the time you were away. The game"
			.. " clock gives only whole minutes and can be out of date just after logging in, so this"
			.. " can take up to a minute.",
		-- Added only while plugin.json offers chat access (app.chatOffered; DORMANT:
		-- src/time/chat_clock.lua OFFERED).
		chatTip = " With chat access allowed (Plugin Hub), the exact time comes from a chat line"
			.. " instead, without the wait.",
	},
	unknown = {
		text = "Time unknown: show the game clock",
		tip = "Running timers can't count the time you were away until the plugin"
			.. " knows the time. Show the game clock (Settings > Interfaces > Game Clock).",
	},
	-- The same, while chat access isn't granted: it gives the time too (from a chat line).
	-- Only while plugin.json offers it (DORMANT: src/time/chat_clock.lua OFFERED).
	noChat = {
		text = "Time unknown: show clock / allow chat",
		tip = "Running timers can't count the time you were away until the plugin"
			.. " knows the time. Show the game clock (Settings > Interfaces > Game Clock), or"
			.. " allow this plugin chat access in the Plugin Hub: it then reads the time from"
			.. " a chat line it posts.",
	},
}
local WARN_TEXT = "Game clock hidden: timers will wait at login"
local WARN_TIP = "The game only updates its clock while the clock is shown. If it's still"
	.. " hidden at your next login, running timers wait until you show it (Settings >"
	.. " Interfaces > Game Clock) to count the time you were away."

---@class Notice
---@field text string
---@field tip string

-- The notice line, or nil for none. app fields used: timeStatus, chatOffered,
-- clockStale.
---@return Notice?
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
