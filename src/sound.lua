-- src/sound.lua — Alarm-sound catalog, label/key resolution, and playback.
--
-- Extracted from main.lua so the overlay/panel wiring stays focused on UI.
-- Holds the SOUNDS catalog (the single source of truth for which sounds exist),
-- the label<->key helpers, the derived combo-label list, the default-combo index
-- derivation, and the audio.Play wrapper that plays a bundled .ogg on finish.

local M = {}

-- Sound options for the add/edit combo: display label -> resource key. The key
-- is the file name in resources/ without extension; RS3 exposes .ogg audio
-- only, and every entry below is bundled as resources/<key>.ogg (oggenc, q4).
local SOUNDS = {
	{ label = "None", key = "" },
	{ label = "Alarm 2", key = "alarm2" },
	{ label = "Bell", key = "bell" },
	{ label = "Elevator", key = "elevator" },
	{ label = "Notification 1", key = "notification1" },
	{ label = "Notification 2", key = "notification2" },
	{ label = "Notification 3", key = "notification3" },
	{ label = "Nuclear", key = "nuclear" },
	{ label = "Oil Rig", key = "oilrig" },
}
M.SOUNDS = SOUNDS

-- Derived combo label list, built once from the catalog.
local SOUND_LABELS = {}
for _, s in ipairs(SOUNDS) do
	SOUND_LABELS[#SOUND_LABELS + 1] = s.label
end
M.SOUND_LABELS = SOUND_LABELS

-- Resolve a combo selection to a resource key. Returns nil for an unknown
-- label (e.g. if the combo's selectedLabel can't be read), so the caller keeps
-- the timer's existing sound instead of guessing an alarm.
function M.soundKeyForLabel(label)
	for _, s in ipairs(SOUNDS) do
		if s.label == label then
			return s.key
		end
	end
	return nil
end

-- Resolve a resource key back to its combo label, for edit pre-fill.
function M.soundLabelForKey(key)
	for _, s in ipairs(SOUNDS) do
		if s.key == key then
			return s.label
		end
	end
	return "None" -- unknown / empty key shows "None"
end

-- Combo index (1-based) for a sound key; 1 ("None") when the key isn't found.
function M.defaultComboIndex(key)
	local label = M.soundLabelForKey(key)
	for i, l in ipairs(SOUND_LABELS) do
		if l == label then
			return i
		end
	end
	return 1
end

-- Play a timer's alarm. Resources are keyed by filename without extension, so
-- resources/oilrig.ogg is Plugin.resources.oilrig; "" (None) has no resource.
function M.playSound(timer)
	local resource = Plugin.resources and Plugin.resources[timer.sound]
	if not resource then
		return
	end
	-- The .ogg resource itself is the PluginAudioResource handed to audio.Play;
	-- Play loads it on demand and returns nil if loading fails (official docs:
	-- developer.runescape.com/rs/audio). Note PluginResource:Load() returns only
	-- a PluginResourceLoadResult status enum, never the loaded resource.
	local params = audio.SoundPlaybackParams.new()
	params.audioBus = audio.AudioBus.SFX
	params.volume = 0.5
	audio.Play(resource, params)
end

return M
