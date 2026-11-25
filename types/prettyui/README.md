# types/prettyui — vendored PrettyUI type definitions

Unmodified copy of `library/prettyui-definitions.lua` from PrettyUI's official
LuaLS addon, `PrettyUI-luals-addon-1.4.0.zip` on the
[1.4.0 release](https://github.com/PrettyRS/prettyui/releases/tag/1.4.0) of
[PrettyRS/prettyui](https://github.com/PrettyRS/prettyui) (BSD-3-Clause, its
`LICENSE` copied alongside). PrettyUI generates it from its own source. Its classes
are named `PrettyUI.X` (`PrettyUI.Window`, `PrettyUI.Panel`, ...); the module is
the global `prettyui`.

These are editor-only `---@meta` definitions for PrettyUI, the UI library plugin
by J3 (mod.io 6398181, docs: <https://prettyui.j3.gg/>). None of PrettyUI's own
code is included: the client loads the real library from the Plugin Hub because
`plugin.json` lists it under `requiredDependencies`, and exposes it as the global
`prettyui`.

1.4.0 was tagged on 24 Nov 2026 and is in review on mod.io; the client still runs
1.3.3 (no release of its own) until it's served. 1.4.0's definitions are a superset
of 1.3.0's for what this plugin uses, but they also show APIs 1.3.3 lacks
(`prettyui.IsClassicUI`, `Window:Hide`, `RefreshLayout`, ...): guard any such call
until 1.4.0 is served. What the definitions lack or get wrong (such as
`prettyui.NewComponent`, given as an empty class, and a panel's `width` and
`height`) and the PrettyUI internals this plugin uses are declared in
`types/local.d.lua`. To update: take the addon from the newest release, replace
the definitions file, and run LuaLS.
