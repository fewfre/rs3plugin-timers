# types/rs3 — vendored RS3 Lua type stubs

Unmodified copy of the `library/` folder of
[Scyllasis/rs3-plugin-lua](https://github.com/Scyllasis/rs3-plugin-lua) (the
"RS3 Plugin API (Lua)" VS Code extension). They are `---@meta` Lua Language
Server stubs, summarised from the official API docs
(<https://developer.runescape.com/rs/>) with `[Docs]` links on hover. They are
used only for editor autocomplete / type checking (wired via `.luarc.json` →
`workspace.library: ["types/rs3"]`); the plugin never loads them.

- **Source:** `Scyllasis/rs3-plugin-lua`, branch `main`, folder `library/`
- **Pinned commit:** `b698d249b74ab8f1c12539f0f582d34b24062d08` (2026-11-01)
- **Copied:** 2026-11-19
- **License:** MIT (copied alongside as `LICENSE`)
- **Local changes:** none. Do not patch these files; gaps go in
  `types/local.d.lua` (currently: `audio.SoundPlaybackParams.new()`).

Replaced the earlier `arvcork/rs3-lua-sdk` stubs, which were missing several
UI hooks (`ONHOLD`, `ONMOUSEOVER`, `ONTIMER`, …) and had a local patch that
mis-modelled `PluginResource:Load()` (it returns a `PluginResourceLoadResult`
enum, not the loaded resource).

The extension also ships PrettyUI definitions (`deps/prettyui/prettyui.lua`, for
1.2.0); `types/prettyui/` uses PrettyUI's official definitions instead.

## Re-syncing

```sh
git clone --depth 1 https://github.com/Scyllasis/rs3-plugin-lua /tmp/rs3lua
rm -rf types/rs3/{config,core,entity,game,math,ui,ui2}
cp -r /tmp/rs3lua/library/. types/rs3/
cp /tmp/rs3lua/LICENSE types/rs3/LICENSE
git -C /tmp/rs3lua rev-parse HEAD   # bump the pinned commit above
```
