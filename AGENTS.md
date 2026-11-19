# Agent notes — Persistent Timers (RS3 Lua plugin)

## Tooling
- `lua` (5.4) is on PATH. Run the model spec from the repo root: `lua spec/timers_spec.lua`.
- `lua-language-server` (unsigned) is blocked by Windows Smart App Control on this machine,
  including inside VS Code; if it still won't start, check API calls by hand against
  `types/rs3/` instead.
- `gh` is not installed; use `curl` against api.github.com for GitHub lookups.

## Types
- `types/rs3/` is an unmodified copy of Scyllasis/rs3-plugin-lua `library/` (pinned in
  `types/rs3/README.md`). Never edit it; put missing API in `types/local.d.lua`.
- Source of truth: the official docs (https://developer.runescape.com/rs/), then the
  client-tested notes in UberMouse/rsplugins `docs/api-concepts.md`.

## API gotchas (confirmed)
- No `os`/`io` in the sandbox. Wall clock: `var.VarPlayer.CLOCK_TIME_DATE_MINUTES` (minutes).
- `Event.Logic` runs at 50 Hz. Subscribing the same name twice keeps the *first* callback.
- `rgba` is `0xRRGGBBAA`. Game fonts lack most non-ASCII glyphs; keep UI strings ASCII.
- `audio.Play(Plugin.resources.<name>, params)` loads the resource itself;
  `PluginResource:Load()` returns a status enum, not the resource.
- `ui.InputField:Setup(visibility, filter, maxLength)`: the first argument is
  `ui.TextContentVisibilityMode`.
- A global `PluginShutdown()` must unsubscribe events (directly, not via pcall) and destroy
  everything this plugin put on the shared plugin build layer, or `prl` stacks duplicates.

## Conventions
- `src/timers.lua` stays free of API calls so the spec runs on plain Lua.
- `ponytail:` comments mark behaviour not yet verified in the client.
- Commit only when asked. The repo has no remote yet.
