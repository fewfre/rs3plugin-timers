# types/prettyui — vendored PrettyUI type stubs

Unmodified copy of `deps/prettyui/prettyui.lua` from
[Scyllasis/rs3-plugin-lua](https://github.com/Scyllasis/rs3-plugin-lua) (MIT,
copied alongside as `LICENSE`), pinned to the same commit as `types/rs3`:
`b698d249b74ab8f1c12539f0f582d34b24062d08`.

These are editor-only `---@meta` definitions for PrettyUI 1.2.0, the UI library
plugin by J3 (mod.io 6398181, docs: <https://prettyui.j3.gg/>). None of
PrettyUI's own code is included: the client loads the real library from the
Plugin Hub because `plugin.json` lists it under `requiredDependencies`, and
exposes it as the global `prettyui`.

Newer PrettyUI APIs this plugin uses but 1.2.0's stubs lack (`categoryID`,
`onPositionChange`, `prettyui.NewComponent`, `Panel.root`) are declared in
`types/local.d.lua`. PrettyUI also publishes an official LuaLS addon on its
GitHub releases, which could replace this copy.
