# Agent notes — Persistent Timers (RS3 Lua plugin)

## Tooling
- `lua` (5.4) is on PATH. Run the specs from the repo root:
  `lua spec/timers_spec.lua` and `lua spec/clock_spec.lua`. `lua spec/ui_smoke.lua` runs
  main.lua headless against a mock of the client API and PrettyUI 1.3.0, which models
  the client behaviour found the hard way (callbacks running as PrettyUI, content-container
  parents, PrettyUI's shared Logic subscriptions); extend it with each UI change.
- `lua-language-server` (unsigned) only runs while Windows Smart App Control is off. It ships
  with the VS Code extension (`~\.vscode\extensions\sumneko.lua-*\server\bin\`). Check the
  whole project from the repo root with
  `lua-language-server --check=. --checklevel=Information --check_format=json --check_out_path=<file>`;
  aim for no problems.
- `gh` is not installed; use `curl` against api.github.com for GitHub lookups.
- `C:\ProgramData\Jagex\RuneScape-BETA\dev_plugins\persistent-timers` is a junction to this
  repo: edits are live after `prl`. Never delete it recursively.
- Beta client: no download. `launch-beta.cmd` starts the Jagex Launcher with
  `--config="jagex:launch=runescape,args=[configURI=rs-launch://www.runescape.com/jav_config_beta.ws]"`
  (literal brackets; `%5B`/`%5D` are not decoded and silently launch live). Launcher log:
  `%LOCALAPPDATA%\Jagex Launcher\logs\host.developer.<date>.log` shows the arguments passed.
- On this machine Smart App Control blocks the beta client
  (`C:\ProgramData\Jagex\launcher\BETA\rs2client.exe`, signed "Client Code Sign", not Jagex
  Limited): the loading screen flashes and closes. Check the CodeIntegrity/Operational event log
  (ids 3033/3077) before debugging anything else. Since a Windows update it can be toggled off
  and back on in Windows Security > App & browser control; turn it off while testing.

## Types
- `types/rs3/` and `types/prettyui/` are unmodified copies from Scyllasis/rs3-plugin-lua
  (pinned in their READMEs). Never edit them; put missing API in `types/local.d.lua`.
- Source of truth: the official docs (https://developer.runescape.com/rs/), then the
  client-tested notes in UberMouse/rsplugins `docs/api-concepts.md`. For PrettyUI, the real
  source wins: the client caches it as `C:\ProgramData\Jagex\RuneScape-BETA\plugins\6398181\6398181.zip`
  (1.3.0 as of Nov 2026); unzip a copy outside the repo and read it. Its docs
  (https://prettyui.j3.gg/) come next; the 1.2.0 stubs are older and wrong in places
  (e.g. they give `Panel` a `SetContentHeight`; only its content owners have one, so pass
  `contentHeight` in the options).

## PrettyUI
- Global `prettyui`, loaded via plugin.json `requiredDependencies` (mod.io 6398181).
- Give every root (Window, Panel, SimpleView, standalone SpriteButton) `categoryID = "auto"`.
  Build native children under PrettyUI hosts with `prettyui.NewComponent(ui.X, parent)`.
- No API clears a window's content: rebuild (destroy + recreate) instead.
- Destroy standalone SpriteButtons and `Tooltip.attach` handles yourself; hosts clean up
  what their `Add...` helpers created.
- Close a Window from its own buttons with `Close()` (with `destroyOnClose`). Defer anything
  that destroys a button's own parent to the next tick (overlay `invalidate()`).
- Callbacks PrettyUI fires (button actions, `onChange`, `onConfirm`, `onPositionChange`) run
  as the PrettyUI plugin (errors say `in PrettyUI(-1)`): our globals such as `prettyui` are nil
  and `PersistentDB` writes fail with "missing local plugin information". Wrap every callback
  handed to PrettyUI in `app.defer(fn)`, which runs it on our next `Event.Logic` tick.
  A callback that only touches locals (Window `onClose`, Confirm `onCancel`) can stay direct.
- When rebuilding a Panel inside an `Event.Logic` tick, create the new one before destroying
  the old. PrettyUI drops its shared Logic subscriptions (resize handles, Alt-drag poller)
  when its last Panel goes and re-adds them for the next; dropped and re-added under one name
  in the same dispatch, a subscription is lost (rsplugins "Dispatch edge cases"): the resize
  edges stop showing and Alt-drag stops.
- A SpriteButton (anything with a tooltip) needs a PrettyUI content container as its parent
  (`panel.content`, `window.content`), not a native layer made with `NewComponent`: its tooltip
  builds a container there and PrettyUI errors "this parent cannot host a content container".

## API gotchas (confirmed)
- No `os`/`io` in the sandbox. Wall clock: `var.VarPlayer.CLOCK_TIME_DATE_MINUTES` (whole
  minutes). It only updates while the game clock is shown (Settings > Interfaces > Game
  Clock): hidden, it keeps an old minute across sessions (seen in the client, Nov 2026).
- Chat (needs `chatAccess`): `Event.ChatMessage.timestamp` is the real time in Unix seconds,
  also for the plugin's own `Chat.AddMessage` lines, which come back one logic tick later
  as `chatType` 33 (PLUGIN). The timestamp is there even with chat timestamps hidden in the
  game's settings (checked in the client). Writing `event.chatMessage` in the handler changes the line
  before it's drawn; blanking it leaves an empty line (with its time prefix). Lines
  can't be removed. For a dev plugin, `ppe` typed in the console didn't grant the
  permission; `ExecuteConsoleCommand("ppr <plugin>")` then `("ppe <plugin> chatAccess")`
  from the plugin's load did (src/chat_clock.lua does this only for dev plugins, once per
  install, so a later `ppd persistent-timers chatAccess` sticks for testing without chat).
- `PersistentDB` stores numbers as 32-bit floats (34.86 reads back as 34.86000061035156).
  Near today's Unix time that's 128-s steps, so store large numbers such as timestamps as
  strings.
- `Event.Logic` runs at 50 Hz. Subscribing the same name twice keeps the *first* callback.
- `rgba` is `0xRRGGBBAA`. Game fonts lack most non-ASCII glyphs; keep UI strings ASCII.
- `audio.Play(Plugin.resources.<name>, params)` loads the resource itself;
  `PluginResource:Load()` returns a status enum, not the resource.
- `ui.InputField:Setup(visibility, filter, maxLength)`: the first argument is
  `ui.TextContentVisibilityMode`.
- A global `PluginShutdown()` must unsubscribe events (directly, not via pcall) and destroy
  everything this plugin put on the shared plugin build layer, or `prl` stacks duplicates.

## Conventions
- `src/timers.lua` and `src/clock.lua` stay free of API calls so the spec runs on plain Lua; PersistentDB is
  only touched in `src/store.lua`. State changes go through the actions in `main.lua`.
- `ponytail:` comments mark behaviour not yet verified in the client.
- Commit only when asked. The repo has no remote yet.
