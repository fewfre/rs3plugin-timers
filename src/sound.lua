-- src/sound.lua — Alarm-sound lookup and playback.
--
-- The lists live in src/sound_list.lua (the single source of truth for which
-- sounds exist). The editor's combo box uses each entry's position as its id
-- (integers are always unique and safe as PrettyUI entry ids; "" for None might
-- not be).

local dev = require("src/dev")
local list = require("src/sound_list")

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

-- Play alarms and previews on the master bus (the plugin window's "at master
-- volume" option; main.lua keeps it in step with the saved setting). There they
-- skip the game's Sound effects and Voice over sliders, and may play louder than those
-- channels even at 100% (checked in the client). `volume` can't make them quieter
-- (AGENTS.md), so this on/off is the only level control.
M.masterBus = false

-- Play a sound by number (nil: nothing). By default game sounds play with no
-- parameters, as proven in the client with ARCH_INFO_POPUP, at the game's own level.
-- Returns the playing instance, or nil. A sound that fails to play gives nil rather
-- than an error: a finish goes on to its popup and save without it.
function M.playID(soundID)
	if not soundID then
		return nil
	end
	local ok, instance = pcall(function()
		if M.masterBus then
			local params = audio.SoundPlaybackParams.new()
			params.audioBus = audio.AudioBus.MASTER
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

return M
