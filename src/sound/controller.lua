-- src/sound/controller.lua — Alarm-sound lookup and playback: previews, finished
-- timers' alarms, and alarms that repeat until dismissed.
--
-- The lists live in src/sound/list.lua (the single source of truth for which
-- sounds exist). The editor's combo box uses each entry's position as its id
-- (integers are always unique and safe as PrettyUI entry ids; "" for None might
-- not be).

local dev = require("src/dev")
local store = require("src/store") -- the player's own login music volume, while held
local list = require("src/sound/list")

local M = {}

M.FALLBACK_SOUNDS = list.FALLBACK_SOUNDS

-- Combo-box id of the "Missing: ..." entry the editor shows for a timer whose
-- alarm is missing (catalog entries use their index, from 1).
M.MISSING_ID = 0

local SOUNDS = list.SOUNDS
for _, s in ipairs(SOUNDS) do
	s.key = s.key or s.name
end
M.SOUNDS = SOUNDS

local BY_KEY = {}
for _, s in ipairs(SOUNDS) do
	BY_KEY[s.key] = s
end

-- A game sound's number, or nil if the client doesn't know the name. In the
-- client an unknown name gives no usable number (checked with the dev-only test
-- entry below); sound numbers start at 1, so anything else counts as unknown too.
local function gameSoundID(name)
	local ok, soundID = pcall(function()
		return id.Sound[name]
	end)
	return ok and type(soundID) == "number" and soundID > 0 and soundID or nil
end

-- True for a key that isn't None and can't be played: not in the list, or a
-- name the game no longer has.
function M.isMissing(key)
	if key == "" then
		return false
	end
	local entry = BY_KEY[key]
	return not (entry and entry.name and gameSoundID(entry.name))
end

-- A missing key's label: the list's own if it's still there, else the key.
function M.missingLabel(key)
	local entry = BY_KEY[key]
	return entry and entry.label or tostring(key)
end

-- The first fallback sound the game still has: its name, or nil if none.
local function fallbackName()
	for _, name in ipairs(M.FALLBACK_SOUNDS) do
		if gameSoundID(name) then
			return name
		end
	end
	return nil
end

-- The fallback's label for the editor's note (nil: none is left, so nothing plays).
function M.fallbackLabel()
	local name = fallbackName()
	local entry = name and BY_KEY[name]
	return entry and entry.label or name
end

-- Entries for a PrettyUI ComboBox: { label, id = catalog index, order }. `order`
-- makes PrettyUI use its ordered combo box; the game's own sorts alphabetically.
-- Sounds the game no longer has are left out. For a timer whose key is missing,
-- a "Missing: ..." entry (MISSING_ID) comes first, so it shows as selected and
-- saving without a new pick keeps the key.
function M.comboEntries(currentKey)
	local entries = {}
	if currentKey and M.isMissing(currentKey) then
		entries[1] = { label = "Missing: " .. M.missingLabel(currentKey), id = M.MISSING_ID, order = 0 }
	end
	local devPlugin = dev.isDevPlugin()
	for i, s in ipairs(SOUNDS) do
		local listed
		if s.devTest then
			listed = devPlugin
		else
			listed = not s.name or gameSoundID(s.name) ~= nil
		end
		if listed then
			entries[#entries + 1] = { label = s.label, id = i, order = i }
		end
	end
	return entries
end

-- Combo-box id for a key (MISSING_ID when missing), and back (nil for
-- MISSING_ID or an unknown id: the timer keeps its key).
function M.indexForKey(key)
	if M.isMissing(key) then
		return M.MISSING_ID
	end
	for i, s in ipairs(SOUNDS) do
		if s.key == key then
			return i
		end
	end
	return 1
end

function M.keyForIndex(index)
	local s = SOUNDS[index]
	return s and s.key or nil
end

-- The game sound number a timer with this key plays: nil for None, the
-- fallback's for a missing key.
function M.alarmID(key)
	if key == "" then
		return nil
	end
	local entry = BY_KEY[key]
	local name = fallbackName()
	return entry and entry.name and gameSoundID(entry.name) or (name and gameSoundID(name))
end

-- How alarms and previews play: the plugin window's Audio choice (settings
-- alarmVolume and customVolume, applied by M.setAudio). `volume` in the playback
-- parameters doesn't scale game sounds (AGENTS.md), so each way is a bus:
--   "game": no parameters, the SFX bus: the game's Sound Effects slider and its mute;
--   "full": the MASTER bus: past that slider and the mute, at the master volume,
--     louder than effects at 100%;
--   "custom": the MUSIC_LOGIN bus, also past the effects slider and the mute. Only
--     the login screen plays music on it, where plugins don't run, and game sounds
--     play there in game at the game's login music volume (a client option plugins
--     may set; Jagex's own docs example sets this one). So that option, set from
--     M.customVolume, is their volume while the plugin runs, and the player's own
--     value goes back when it stops (M.restoreLoginVolume) or the choice changes.
--     That value is also saved (store.loginMusic), with the level set, in case a
--     crash leaves the option at that level: the next load puts it back, but only if
--     the option is still at that level. In the crash tried (the dev-only "Crash
--     client", Nov 2026) the client had kept the player's own value instead, and a
--     value set on the login screen since is the player's too. At 100% a little
--     quieter than "full". (Dev probe, Nov 2026.)
M.mode = "game"
M.customVolume = 100 -- percent, for "custom"
local LOGIN_BUS = 3 -- audio.AudioBus.MUSIC_LOGIN (the docs' name; the stubs misspell it MUSIC_LOGIC)

-- The player's own login music volume while this client holds the option. Kept here
-- as well as saved: another client running the plugin shares the saved value, and
-- may put its own back and forget it first. Outlives a load on purpose, cleared once
-- put back (PluginShutdown does).
local heldOriginal

local function loginOption()
	return game and game.options and game.options.VolumeLoginMusic
end

-- Hold the login music volume at M.customVolume while "custom" is the choice, else put
-- the player's own value back. `moving`: the custom volume slider is still moving, so
-- the saved level waits for the next call (one write a drag). Errors only reach the
-- dev console.
local function applyLoginVolume(moving)
	local ok, err = pcall(function()
		local option = loginOption()
		if not option then
			return
		end
		-- The option's value as last read or set: not read back after a Set, in case the
		-- client applies it later. A Set that fails is logged (alarms on "custom" then
		-- play at whatever the option holds).
		local current = option.setting
		local function set(v)
			if option:Set(v) == false then
				dev.log("login music volume not set to " .. tostring(v))
			end
			current = v
		end
		if heldOriginal == nil then
			-- Saved by a run that didn't get to put it back (a crash). The option still at
			-- the level that run set: the saved value is the player's, so it goes back.
			-- At any other value the player (or the client) has set it since: theirs stands.
			local saved, level = store.loginMusic()
			if saved ~= nil then
				if current == level then
					set(saved)
				end
				store.setLoginMusic(nil)
			end
		end
		if M.mode == "custom" then
			heldOriginal = heldOriginal or current
			local value = math.floor(option.min + (option.max - option.min) * M.customVolume / 100 + 0.5)
			if current ~= value then
				set(value)
			end
			local saved, level = store.loginMusic()
			if saved ~= heldOriginal or (level ~= value and not moving) then
				store.setLoginMusic(heldOriginal, value)
			end
		elseif heldOriginal ~= nil then
			set(heldOriginal)
			store.setLoginMusic(nil)
			heldOriginal = nil
		end
	end)
	if not ok then
		dev.log("login music volume not set: " .. tostring(err))
	end
end

-- Take the Audio settings (`settings.alarmVolume`, `.customVolume`): at load, and
-- whenever they change. `moving`: the custom volume slider is mid-drag (then call
-- again once it stops, to save the level).
function M.setAudio(settings, moving)
	M.mode = settings.alarmVolume or "game"
	M.customVolume = tonumber(settings.customVolume) or 100
	applyLoginVolume(moving)
end

-- PluginShutdown: the player's own login music volume back, if "custom" held it.
function M.restoreLoginVolume()
	M.mode = "game"
	applyLoginVolume()
end

-- Play a sound by number (nil: nothing). By default game sounds play with no
-- parameters, as proven in the client with ARCH_INFO_POPUP, at the game's own level.
-- Returns the playing instance, or nil. A sound that fails to play gives nil rather
-- than an error: a finish goes on to its popup and save without it.
function M.playID(soundID)
	if not soundID then
		return nil
	end
	local ok, instance = pcall(function()
		if M.mode == "full" or M.mode == "custom" then
			local params = audio.SoundPlaybackParams.new()
			params.audioBus = M.mode == "full" and audio.AudioBus.MASTER or LOGIN_BUS
			return audio.Play(soundID, params)
		end
		return audio.Play(soundID)
	end)
	if not ok then
		dev.log("sound " .. tostring(soundID) .. " didn't play: " .. tostring(instance))
		return nil
	end
	return instance
end

-- Play a sound by key: nothing for None, the fallback for a missing key.
function M.play(key)
	return M.playID(M.alarmID(key))
end

local previewing ---@type audio.SoundInstance? the editor's current preview

-- Stop the editor's preview, if one is playing.
function M.stopPreview()
	local instance = previewing
	previewing = nil
	if instance then
		-- A finished instance may be expired: even looking up its Stop can fail.
		pcall(function()
			instance:Stop()
		end)
	end
end

-- Preview a sound in the editor: stops the previous preview first, so picking
-- through the list doesn't stack sounds. "" (None) just stops.
function M.preview(key)
	M.stopPreview()
	previewing = M.play(key)
end

-- Preview the Audio choice (the plugin window): the first fallback alarm, as alarms play now.
function M.previewAudio()
	M.stopPreview()
	local name = fallbackName()
	previewing = name and M.playID(gameSoundID(name))
end

---------------------------------------------------------- finished timers ----

-- "Repeat sound until dismissed" (a timer's repeatSound): finished timers whose alarm
-- plays again every `every` seconds (the settings' repeatSoundSeconds), by the seconds
-- until it next does.
-- Not saved, so it stops at logout. Dismissed (stopRepeating) by restarting,
-- pausing, editing, or deleting the timer, its speaker button (a click, compact), the
-- finish popup's X, and for a logout or XP timer, what restarts it (main.lua).
local repeating = {} ---@type table<Timer, number>
-- The tick each alarm (by sound number) last played: one sound plays at most once a
-- tick, whether for a finish or a repeat.
local playedOnTick = {}
local function playOnce(soundID, tick)
	if playedOnTick[soundID] ~= tick then
		playedOnTick[soundID] = tick
		M.playID(soundID)
	end
end

-- A timer finished on Event.Logic tick `tick`: its alarm plays (the fallback for a
-- missing one; an alarm several timers share plays once), and with repeatSound it
-- keeps playing, every `every` seconds.
function M.playFinished(timer, tick, every)
	local soundID = M.alarmID(timer.sound)
	if not soundID then
		return
	end
	playOnce(soundID, tick)
	if timer.repeatSound then
		repeating[timer] = every
	end
end

-- Per tick (`dt` seconds): play each alarm that's due again, every `every` seconds
-- (give or take a tick). Made shorter, it applies at once: none waits longer than
-- `every`. A sound already played this tick (for another timer, or a finish) isn't
-- played again.
function M.repeatDue(tick, dt, every)
	for timer, left in pairs(repeating) do
		left = math.min(left, every) - dt
		if left <= 0 then
			left = every
			local soundID = M.alarmID(timer.sound)
			if soundID then
				playOnce(soundID, tick)
			end
		end
		repeating[timer] = left -- an existing key: allowed while traversing
	end
end

function M.stopRepeating(timer)
	repeating[timer] = nil
end

function M.stopAllRepeating()
	repeating = {}
end

-- At load: nothing repeating, nothing played yet. Modules stay loaded across
-- main.lua's loads (the smoke test's, and maybe the client's `prl`), and the tick
-- count starts again at 0.
function M.reset()
	repeating = {}
	playedOnTick = {}
end

-- The overlay shows its speaker button (compact: marker) while this is true.
function M.isRepeating(timer)
	return repeating[timer] ~= nil
end

-- The plugin window shows "Stop sound" while this is true.
function M.anyRepeating()
	return next(repeating) ~= nil
end

return M
