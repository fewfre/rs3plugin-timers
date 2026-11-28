-- src/time/sync.lua — Where the time comes from, at load and while playing.
--
-- Timers count down by Event.Logic ticks while logged in, and are saved with their
-- end times. At load, the time comes from the PC's clock (src/time/system_clock.lua,
-- readSystemTime), if it can be trusted (Clock.plausibleNow). Otherwise running
-- timers wait (overlay: WAITING, and a notice) until it's known: from the game's
-- minute clock (CLOCK_TIME_DATE_MINUTES, which only updates while the game clock is
-- shown), or the exact time from a chat line's timestamp with the chatAccess
-- permission (src/time/chat_clock.lua; DORMANT). The clock itself (src/time/clock.lua)
-- is pure; this reads the sources into it, and sets the overlay's time notice
-- (app.timeStatus) and the game clock's "hidden" warning (app.clockStale).
--
-- What the timers do with the time stays in main.lua, through `host`:
--   host.settle()          the time just became known: settle the waiting timers
--   host.catchUp(seconds)  count down time that was missed (Clock.observe's `behind`)
--   host.exact()           the time is exact now: nothing more is owed (owesCatchUp)
--   host.changed()         the timers changed outside a tick: save and refresh
--   host.anyWaiting()      whether any timer waits for the time
--   host.ranAtLoad         whether any timer was running at load (for the chat line)
--   host.summary(away)     the chat line's text, for `away` seconds away
--   host.invalidate()      rebuild the overlay (its notice changed)
--   host.ticks()           Event.Logic ticks since load
--   host.hz                Event.Logic ticks a second

local Clock = require("src/time/clock")
local ChatClock = require("src/time/chat_clock")
local systemClock = require("src/time/system_clock")
local dev = require("src/dev")

local M = {}

-- The game's wall clock, in minutes since the Unix epoch; nil if not available yet.
local function clockMinute()
	local ok, value = pcall(function()
		return var.VarPlayer.CLOCK_TIME_DATE_MINUTES.value
	end)
	return ok and value or nil
end

---@param app table app.devPcClock read; usesSystemTime, timeStatus and clockStale set
---@param clock Clock
---@param host table see the header
function M.create(app, clock, host)
	local HZ = host.hz
	local FAST_CLOCK_TICKS = HZ -- read the clock every tick for this long, until it answers
	-- The game clock changes every minute while it is shown; this long without a change
	-- means it is hidden (its variable only updates then): at the next login, running
	-- timers would wait until it's shown.
	local CLOCK_STALE_TICKS = 75 * HZ
	-- How long running timers wait for the chat line's time before the overlay says the
	-- time is unknown (it normally comes back a tick after it's posted).
	local CHAT_WAIT_TICKS = 5 * HZ
	-- How long a game clock reading in the save's own minute waits for the minute to
	-- change (src/time/clock.lua `confirming`) before the overlay says the time is unknown.
	local CONFIRM_TICKS = 65 * HZ

	local self = {}

	-- Read the game clock and count down whatever it says we missed: the time away
	-- on the first reading, missed ticks after that.
	local lastMinute -- the last clock value read, to notice it changing
	local lastRealMinute -- the same, leaving out failed reads (nil or 0)
	local ticksSinceChange = 0 -- logic ticks since it last changed (or since load)

	local function syncClock()
		local minute = clockMinute()
		if minute ~= lastMinute then
			lastMinute = minute
			ticksSinceChange = 0
		end
		-- A new minute, compared with the last real reading: a failed read (nil, or 0
		-- before it's sent) and the same minute back again aren't one, and nor is the
		-- first reading this load (with the time already known from the PC's clock, it
		-- only says now is somewhere in that minute: src/time/clock.lua observe).
		local real = (tonumber(minute) or 0) > 0
		local newMinute = real and lastRealMinute ~= nil and minute ~= lastRealMinute
		if real then
			lastRealMinute = minute
		end
		local behind, known = Clock.observe(clock, minute)
		if known then
			host.settle()
			return
		end
		if behind > 0 then
			host.catchUp(behind)
		end
		if newMinute then
			-- The minute changed: now is its start (what was missed is counted down), so
			-- the time is as exact as it gets, and nothing more is owed.
			host.exact()
		end
	end

	-- The exact time from the chat line (src/time/chat_clock.lua): catch up to it, and
	-- return the line's text, a summary of what happened while away.
	-- DORMANT (Nov 2026): plugin.json doesn't list `chatAccess` (optionalPermissions),
	-- so a published plugin is never granted it and this never runs there; see
	-- src/time/chat_clock.lua. Kept for when the PC's clock can't be used in
	-- production (a Lua 5.5 client, a changed sandbox, moderation refusing it).
	local function onChatTime(seconds)
		local behind, known = Clock.observeSeconds(clock, seconds)
		if known then
			host.settle()
		else
			if behind > 0 then
				host.catchUp(behind)
			end
			host.exact() -- the exact time: nothing more is owed
			host.changed()
		end
		-- Away: from the save to the load (the line may come later, once chat access
		-- is allowed).
		local away = clock.saved and math.max(0, seconds - host.ticks() / HZ - clock.saved) or 0
		return host.summary(away)
	end

	local chatClock = ChatClock.create(onChatTime)

	-- Whether chat access is granted: read at load, with the refresh and when the dev
	-- checkbox changes it (not every tick).
	-- DORMANT (Nov 2026): plugin.json doesn't list `chatAccess` (optionalPermissions),
	-- so a published plugin is never granted it and this never runs there; see
	-- src/time/chat_clock.lua. Kept for when the PC's clock can't be used in
	-- production (a Lua 5.5 client, a changed sandbox, moderation refusing it).
	local chatAllowed = false
	local chatLogged = false -- whether its value went to the console yet
	-- Read it again; dev plugins log it at load and whenever it changes (the dev
	-- "Chat access" checkbox reports nothing else while the PC's clock gives the time).
	local function updateChatAllowed()
		local now = chatClock.available()
		if now ~= chatAllowed or not chatLogged then
			dev.log("chat access: " .. (now and "granted" or "not granted"))
			chatLogged = true
		end
		chatAllowed = now
	end

	-- The time at load from the PC's clock (src/time/system_clock.lua: Lua's
	-- os.time() if the sandbox has it, else math.randomseed()), if it can be trusted
	-- (Clock.plausibleNow): then the timers settle at once, to the second, without the
	-- game clock or chat access. Read once (each read reseeds math.random).
	-- Otherwise, the game clock and the chat line as before.
	-- The game clock's reading is what can tell a PC clock that's wrong (Clock.plausibleNow),
	-- so while it isn't sent yet (nil or 0) the read waits for it, up to
	-- FAST_CLOCK_TICKS (onTick calls this again while `pcPending`), and then goes
	-- ahead unchecked against it.
	-- Seen in the client (a dev plugin with temporary logging, Nov 2026): loaded at
	-- client start, the game clock was already sent and nothing waited. The wait
	-- stays as a guard: it costs nothing when the clock is there.
	-- ponytail: a load where the game clock isn't sent yet isn't seen in the client.
	local pcPending = false
	-- The PC's time was refused for being before the last save: the save may be the
	-- one that's ahead (a PC clock that was ahead, since corrected), so a game clock
	-- reading before the save may be live, not hidden (updateTimeStatus).
	local pcBeforeSave = false
	local function readSystemTime()
		if dev.isDevPlugin() and not app.devPcClock then
			dev.log("PC clock not used: \"Use PC clock\" is off (plugin window, Dev)")
			return
		end
		local minute = clockMinute()
		pcPending = (tonumber(minute) or 0) <= 0 and host.ticks() < FAST_CLOCK_TICKS
		if pcPending then
			return
		end
		local seconds, why = systemClock.read()
		local ok, note = Clock.plausibleNow(seconds, clock.saved, minute)
		if not seconds or not ok then
			dev.log("PC clock not used: " .. tostring(why or note))
			-- Plausible but for the save (checked without it), and before it.
			pcBeforeSave = Clock.plausibleNow(seconds, nil, minute) and clock.saved ~= nil
				and seconds < clock.saved - Clock.PC_TOLERANCE
			return
		end
		app.usesSystemTime = true
		local _, known = Clock.observeSeconds(clock, seconds)
		if known then
			host.settle()
		end
	end

	-- Once a load, and only when something was running and there's a saved time: at
	-- load, or later while timers still wait for the time, as soon as chat access is
	-- granted (checked with the refresh). Not once the time is known: the summary is
	-- about the time away. Never when the PC's clock gave the time (readSystemTime):
	-- then the line would be only the summary, not worth a line in chat.
	-- Seen in the client (Nov 2026) with the dev plugin's "Chat access" checkbox: the
	-- line goes out and the timers settle. ponytail: granting it in the Plugin Hub
	-- (a published plugin) mid-session, without a reload, isn't seen yet.
	-- DORMANT (Nov 2026): plugin.json doesn't list `chatAccess` (optionalPermissions),
	-- so a published plugin is never granted it and this never runs there; see
	-- src/time/chat_clock.lua. Kept for when the PC's clock can't be used in
	-- production (a Lua 5.5 client, a changed sandbox, moderation refusing it).
	local chatAskedAt = 0 -- the tick the chat line was posted
	local function requestChatTime()
		if host.ranAtLoad and clock.saved and not app.usesSystemTime and not pcPending and chatClock.request() then
			chatAskedAt = host.ticks()
		end
	end

	-- The overlay's notice while any timer waits for the time (not once all that waited
	-- were restarted or deleted): "checking" for the first
	-- second (the game clock is read every tick), or while the chat line is on its way
	-- (a few seconds at most); then "unknown" ("noChat" while chat access isn't
	-- granted, to suggest it), until the game clock or a chat line gives it.
	-- Seen in the client: settled at login from the game clock alone and from chat
	-- alone; "unknown" with neither, settling as soon as the clock is shown.
	-- With the PC's time refused for being before the save (pcBeforeSave), a game
	-- clock reading before the save may be live (the save ahead): "checking" until its
	-- minute could have changed, as for the save's own minute, not "show the clock".
	local function updateTimeStatus()
		local status
		if not Clock.known(clock) and host.anyWaiting() then
			local ticks = host.ticks()
			local checking = (ticks <= FAST_CLOCK_TICKS and not clock.hidden)
				or ((clock.confirming or pcBeforeSave) and ticks <= CONFIRM_TICKS)
				or (chatClock.pending() and ticks <= chatAskedAt + CHAT_WAIT_TICKS)
			-- "noChat" suggests allowing chat: only while plugin.json offers it (DORMANT).
			status = checking and "checking" or (chatAllowed or not ChatClock.OFFERED) and "unknown" or "noChat"
		end
		if status ~= app.timeStatus then
			app.timeStatus = status
			host.invalidate()
		end
	end

	-- At load, before the overlay first draws: the PC's clock (the primary source:
	-- the time at once), then the game clock (the time from it, if the PC's clock
	-- couldn't be used), then the chat line (DORMANT).
	function self.start()
		readSystemTime()
		syncClock()
		chatClock.devSetAccess(app.devChatAccess)
		updateChatAllowed()
		requestChatTime()
		updateTimeStatus()
	end

	-- Every Event.Logic tick, after the timers have counted it down. `refreshDue`: the
	-- 500 ms refresh.
	function self.onTick(refreshDue)
		ticksSinceChange = ticksSinceChange + 1
		if refreshDue then
			updateChatAllowed()
		end
		-- Every tick until the first reading lands (so stale times never show), for at
		-- most a second; then, and after it lands, with the refresh.
		if refreshDue or (not clock.wall and host.ticks() <= FAST_CLOCK_TICKS) then
			if pcPending then
				readSystemTime() -- before the game clock's first reading: checked against it
			end
			syncClock()
			-- Warn while the game clock looks hidden, unless the PC's clock or chat gives
			-- the time at login instead; clear as soon as it changes again.
			local stale = ticksSinceChange > CLOCK_STALE_TICKS and not app.usesSystemTime and not chatAllowed
			if stale ~= app.clockStale then
				app.clockStale = stale
				host.invalidate()
			end
		end
		updateTimeStatus()
	end

	-- With the refresh, while timers still wait for the time: chat access may have
	-- been granted since (the chat line goes out once a load).
	self.requestChatTime = requestChatTime

	-- Dev plugins: the plugin window's "Chat access" checkbox (DORMANT).
	function self.setDevChatAccess(on)
		chatClock.devSetAccess(on)
		updateChatAllowed()
	end

	function self.shutdown()
		chatClock.shutdown()
	end

	return self
end

return M
