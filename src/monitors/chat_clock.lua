-- src/monitors/chat_clock.lua — The exact time at load, from a chat line's timestamp.
--
-- The game clock variable gives whole minutes, and only while the game clock is
-- shown. A chat line's Event.ChatMessage carries `timestamp` in Unix seconds, and a
-- line the plugin adds itself (Chat.AddMessage) comes back with the current time
-- one logic tick later (checked in the client: same second as the chat box shows).
-- So at load, when there's something to catch up, this posts one line, reads its
-- timestamp, and rewrites the line (before it's drawn) into a short summary.
-- Chat lines can't be removed or hidden: blanking the text leaves an empty line.
--
-- Needs the optional `chatAccess` permission. Without it, or with an unusable
-- timestamp, main.lua keeps using the game clock.

local dev = require("src/dev")

local M = {}

local SUB = "persistenttimers-chatclock"
local PLACEHOLDER = "[Persistent Timers] Checking the time..."
local FALLBACK = "[Persistent Timers] Couldn't read the time from chat; using the game clock."
local FAILED = "[Persistent Timers] The catch-up hit an error; timers may be behind."
-- A plausible Unix time: 2020 to 2096. Anything else is treated as missing.
local MIN_EPOCH, MAX_EPOCH = 1577836800, 4000000000

local function granted()
	local ok, yes = pcall(function()
		return Plugin.HasPermission(PluginPermissions.chatAccess)
	end)
	return ok and yes == true
end

-- A dev plugin (loaded from dev_plugins) has no Plugin Hub to grant permissions,
-- `ppe` typed in the console didn't take, and `prl` clears what was granted (seen
-- in the client, Nov 2026); requesting then enabling from the plugin itself did
-- (as for UberMouse/rsplugins' dev-bridge). So the plugin window's dev-only "Chat
-- access" checkbox (store.devChatAccess) sets it at every load and when ticked:
-- on grants it, off revokes it, to test without chat.
-- ponytail: `ppd` run from the plugin isn't seen in the client yet.
-- Published (not a dev plugin), this does nothing.
local function devSetAccess(on)
	if not dev.isDevPlugin() then
		return
	end
	if on and not granted() then
		pcall(ExecuteConsoleCommand, "ppr persistent-timers")
		pcall(ExecuteConsoleCommand, "ppe persistent-timers chatAccess")
	elseif not on and granted() then
		pcall(ExecuteConsoleCommand, "ppd persistent-timers chatAccess")
	end
end

-- onTime(seconds) is called with the exact Unix time; it returns the text to put
-- on the chat line (or nil to keep the placeholder).
function M.create(onTime)
	local subscribed = false
	local pending = false -- the placeholder is on its way back
	local asked = false -- posted this load (once is enough)

	local function onChat(event)
		if not pending then
			return
		end
		local ok, message, stamp = pcall(function()
			return event.chatMessage, event.timestamp
		end)
		if not ok or message ~= PLACEHOLDER then
			return
		end
		pending = false
		local seconds = tonumber(stamp)
		local text
		if seconds and seconds > MIN_EPOCH and seconds < MAX_EPOCH then
			-- Protected: an error here would go into the client's chat dispatch and
			-- leave the placeholder line in chat for good.
			local caught, result = pcall(onTime, seconds)
			if caught then
				text = result
			else
				text = FAILED
				dev.log("catch-up from chat failed: " .. tostring(result))
			end
		else
			text = FALLBACK
		end
		if text then
			pcall(function()
				event.chatMessage = text -- rewritten before the chat box draws it
			end)
		end
	end

	-- Post the line, if chat is allowed and it hasn't been done this load.
	local function request()
		if asked or not granted() then
			return false
		end
		if not subscribed then
			subscribed = pcall(function()
				Event.ChatMessage.Subscribe(SUB, onChat)
			end)
		end
		if not subscribed then
			return false
		end
		asked, pending = true, true
		local sent = pcall(function()
			Chat.AddMessage(PLACEHOLDER)
		end)
		pending = sent
		return sent
	end

	return {
		devSetAccess = devSetAccess,
		request = request,
		-- True when chat can give the exact time (the permission is granted).
		available = granted,
		-- True while the line is posted and its timestamp hasn't come back yet.
		pending = function()
			return pending
		end,
		-- Called from PluginShutdown; unsubscribes directly (see AGENTS.md).
		shutdown = function()
			if subscribed then
				Event.ChatMessage.Unsubscribe(SUB)
			end
		end,
	}
end

return M
