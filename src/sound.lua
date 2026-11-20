-- src/sound.lua — Alarm-sound catalog and playback.
--
-- The SOUNDS catalog is the single source of truth for which sounds exist. The
-- editor's combo box uses each entry's position as its id (integers are
-- always unique and safe as PrettyUI entry ids; "" for None might not be).

local M = {}

-- Display label -> resource key. The key is the file name in resources/
-- without extension; RS3 exposes .ogg audio only, and every entry below is
-- bundled as resources/<key>.ogg (oggenc, q4). "" is None (silent).
local SOUNDS = {
	{ label = "None", key = "" },
	{ label = "Generic Alarm", key = "alarm2" },
	{ label = "Reception Bell", key = "bell" },
	{ label = "Elevator", key = "elevator" },
	{ label = "Notification 1", key = "notification1" },
	{ label = "Notification 2", key = "notification2" },
	{ label = "Notification 3", key = "notification3" },
	{ label = "Nuclear Meltdown", key = "nuclear" },
	{ label = "Oil Rig", key = "oilrig" },
}
M.SOUNDS = SOUNDS

-- Entries for a PrettyUI ComboBox: { label, id = catalog index }.
function M.comboEntries()
	local entries = {}
	for i, s in ipairs(SOUNDS) do
		entries[i] = { label = s.label, id = i }
	end
	return entries
end

-- Catalog index for a key (1, None, when unknown), and back.
function M.indexForKey(key)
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

-- Play a sound by key; "" (None) or an unknown key does nothing. Resources are
-- keyed by filename without extension: resources/oilrig.ogg is
-- Plugin.resources.oilrig. Play loads the PluginAudioResource on demand and
-- returns nil if loading fails (PluginResource:Load() only returns a status enum).
function M.play(key)
	local resource = key ~= "" and Plugin.resources and Plugin.resources[key]
	if not resource then
		return
	end
	local params = audio.SoundPlaybackParams.new()
	params.audioBus = audio.AudioBus.SFX
	params.volume = 0.5 -- Alt1 played presets at half volume too
	return audio.Play(resource, params)
end

local previewing ---@type audio.SoundInstance? the editor's current preview

-- Stop the editor's preview, if one is playing.
function M.stopPreview()
	if previewing then
		pcall(previewing.Stop, previewing) -- a finished instance may be expired
		previewing = nil
	end
end

-- Preview a sound in the editor: stops the previous preview first, so picking
-- through the list doesn't stack sounds. "" (None) just stops.
function M.preview(key)
	M.stopPreview()
	previewing = M.play(key)
end

return M
