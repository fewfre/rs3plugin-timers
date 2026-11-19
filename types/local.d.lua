---@meta
-- Local additions to the vendored types/rs3 stubs (which stay unmodified).
-- Each entry is documented in the official API docs but missing upstream;
-- drop it once Scyllasis/rs3-plugin-lua adds it.

audio.SoundPlaybackParams = {}

--- Creates a playback-parameters object with default values.
---
--- [Docs](https://developer.runescape.com/rs/audio/index.html)
---@return audio.SoundPlaybackParams
function audio.SoundPlaybackParams.new() end
