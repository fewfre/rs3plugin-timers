# Tools

- `package.py`: builds the zip to upload to mod.io, with only what the client loads;
  see [DEVELOPMENT.md](../DEVELOPMENT.md), "Run it in-game".
- `launch-beta.cmd`: starts the plugin beta client through the Jagex Launcher
  (Windows); see [DEVELOPMENT.md](../DEVELOPMENT.md), "Run it in-game".
- `sound_names.py`: lists the game's sound names and numbers from the local cache
  (below).

## Game sound IDs

`audio.Play` takes a built-in sound number. The API can't list them: every
namespace of the `id` global (`id.Sound`, `id.Music`, ...) is a table holding only
`FromID` and `assetTypeID`, and names such as `id.Sound.ARCH_INFO_POPUP` resolve
only when looked up. The docs and wikis don't list RS3 sound numbers either (the
Old School wiki's list doesn't match RS3).

The names are in the client's local cache:
- `C:\ProgramData\Jagex\RuneScape-BETA\js5-67.jcache` (the beta client's cache;
  the live client's wasn't checked) is SQLite: table `cache (KEY, DATA, VERSION, CRC)`.
  Its keys look like `assetTypeID`s: entry **64** is `id.Sound`'s name table
  (`id.Sound.assetTypeID` is 64); 69 is `id.Music`'s, in a different layout
  (version 2, not decoded).
- An entry is `"ZLB"`, a version byte, the unpacked size (4 bytes), then zlib.
- Unpacked (all big-endian): version (1), count, then one 4-byte offset per sound
  number from 0 to count - 1, into a pool of NUL-terminated names after the table;
  `0xFFFFFFFF` marks a number with no name (sound 0 has none). A sound's number is
  its position in the table (about 61,000 names, Nov 2026). Checked in the client
  against `id.Sound` for four names (e.g. `ARCH_INFO_POPUP` is 48145). Reading the
  table one entry off plays the neighbouring sound, and playing some of those
  crashed the client, so get the numbers from the script, not by hand.

`python -I tools/sound_names.py out.csv` writes the list as `id,name`. It's
Jagex's data, so keep the CSV out of the repo. Use it to find names: voice lines
are sounds too, named after what is said (`..._HURRY_UP_1`). `src/sound/list.lua`
lists sounds by **name** and looks the number up in `id.Sound` when playing, so a
game update that renumbers them can't make it play the wrong sound; a name the
client doesn't know plays the fallback instead.
