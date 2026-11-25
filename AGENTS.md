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
  repo: edits are live after `prl`. Never delete it recursively. Logging out to the lobby
  stops it, calling `PluginShutdown()` (which runs to the end, so the save completes): after
  logging back in it's disabled, and comes back only when re-enabled in the Plugin Hub (or
  with `prl`), freshly loaded (seen in the client, Nov 2026). A dev plugin logs its load and
  shutdown to the developer console (src/dev.lua's `dev.log`; the client prefixes each
  line with the plugin's name).
- The beta client's PersistentDB is SQLite: `C:\ProgramData\Jagex\RuneScape-BETA\plugins\PluginData.db`,
  table `DataStore (PluginID, Key, Type, Value)`. Open it read-only (`?mode=ro`) to see what the
  plugin stored.
- The `id` global can't list names. Its namespaces (Achievement ... Sound, Music, VarPlayer:
  34 of them, Nov 2026) are tables holding only `FromID` (a function) and `assetTypeID`; names
  such as `id.Sound.ARCH_INFO_POPUP` resolve on lookup; an unknown name gives no usable number
  (checked in the client, Nov 2026). `audio.Play` takes a numeric ID. The
  sound names and numbers are in the client's cache instead: README "Game sound IDs", and
  `tools/sound_names.py` to list them (keep the CSV out of the repo). Seen with a dev probe
  that walked `id` in batches, saving checkpoints (they reached PluginData.db). Both dump attempts were followed by a
  client crash, the second after the probe had finished; the cause is unknown. It wasn't
  `log(...)`, which both probes had called: `log` writes to the developer console without a
  crash for one line, 100 lines in one tick, one 10,000-character line and 1,000 lines over
  10 s (checked with a dev probe in the client, Nov 2026).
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
- `AddSprite` (PrettyUI 1.3.0's Sprite) sets `root.sprite`, which the client doesn't draw:
  set `root.spriteID` too (src/info_icon.lua does; the icons showed once it did).
- A SpriteButton (anything with a tooltip) needs a PrettyUI content container as its parent
  (`panel.content`, `window.content`), not a native layer made with `NewComponent`: its tooltip
  builds a container there and PrettyUI errors "this parent cannot host a content container".

## API gotchas (confirmed)
- No `os`/`io` in the sandbox: both globals are nil (probed in the client, Nov 2026). Wall clock: `var.VarPlayer.CLOCK_TIME_DATE_MINUTES` (whole
  minutes). It only updates while the game clock is shown (Settings > Interfaces > Game
  Clock): hidden, it keeps an old minute across sessions; shown again, it's current at once,
  not only at the next minute change (seen in the client, Nov 2026).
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
- While the game's developer console is open, no hover cursor changes anywhere (resize
  edges, buttons): close it before checking a cursor (seen in the client, Nov 2026).
- `Event.Logic` runs at 50 Hz and keeps real time: exactly 3,000 ticks per game-clock minute
  through loading screens, lag, high graphics settings and the game minimised (counted with
  temporary dev logging, Nov 2026); `Event.Draw`'s `timeDeltaSecs` summed to the same 60 s.
  Subscribing the same name twice keeps the *first* callback.
- `rgba` is `0xRRGGBBAA`. Game fonts lack most non-ASCII glyphs; keep UI strings ASCII.
- Alarms are game sounds only: `audio.Play(id.Sound[name])`, no params (proven with
  ARCH_INFO_POPUP). No bundled sound files (custom resources get extra review in moderation).
  With `audio.SoundPlaybackParams`, `audioBus` works for game sounds (MASTER plays them
  past the game's effects/voice sliders, louder than SFX at 100%), but `volume` doesn't
  scale them: under 1 (0.99, 0.5, 0.1) is silent, and 1 to 255 all sound the same (checked
  in the client, Nov 2026). So no volume slider of our own for game sounds; the plugin
  window's "Use master volume" (master bus on/off) is the only level control.
  A dev plugin lists "Test: missing sound (dev only)", a name the game doesn't have: pick it
  and save to see the missing-alarm handling (editor note, fallback sound). Its plugin window
  also has "Reset all settings" (Dev section, at the bottom): it deletes the saved settings
  so every one is back at its default, as after a fresh install; timers are kept. For
  plugin resources, should they come back: `audio.Play(Plugin.resources.<name>, params)` loads
  the resource itself; `PluginResource:Load()` returns a status enum, not the resource.
- `ui.InputField:Setup(visibility, filter, maxLength)`: the first argument is
  `ui.TextContentVisibilityMode`.
- A global `PluginShutdown()` must unsubscribe events (directly, not via pcall) and destroy
  everything this plugin put on the shared plugin build layer, or `prl` stacks duplicates.

## Conventions
- `src/timers.lua` and `src/clock.lua` stay free of API calls so the spec runs on plain Lua; PersistentDB is
  only touched in `src/store.lua`. State changes go through the actions in `main.lua`.
- `ponytail:` comments mark behaviour not yet verified in the client.
- Saved timers are one PersistentDB value, `persistent-timers-saved` = `{ savedAt, timers }`:
  a running timer by its end time (`endsAt`, a string), paused and finished ones by
  `remaining`. Loaded, running timers wait (`Timers.isWaiting`) until the time is known
  (src/clock.lua), then `Timers.settle`. Nothing is live yet, so breaking changes to saved
  data need no migration (the earlier `persistent-timers` / `-clock` keys aren't read).
- Commit only when asked. The repo has no remote yet.
