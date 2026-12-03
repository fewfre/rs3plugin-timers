# Agent notes — Persistent Timers (RS3 Lua plugin)

Read Rules, Conventions, and Before you finish first: they apply to every change. The
sections after them are reference: look up the one for the area you're touching (Tooling,
Dev plugin tools, Types, AI uploads, PrettyUI, Client API). What the plugin does is in
README.md; how to run it, and every file, in DEVELOPMENT.md.

## Rules
- Commit only when asked, and push only when asked. The remote is `origin`,
  git@github.com:fewfre/rs3plugin-timers.git.
- Never edit `types/rs3/` or `types/prettyui/`: put additions in `types/local.d.lua` (Types).
- Never delete the `dev_plugins` junction recursively: it points at this repo (Tooling).
- Before reading anyone else's code or docs, check its licence: GPL is read-only, and
  plugins with no open-source licence (mod.io-only ones included) are off limits
  (AI uploads).
- Keep Jagex's data out of the repo: the CSV from `tools/sound_names.py`, anything
  extracted from the client's cache, and unzipped copies of PrettyUI.
- Keep UI strings ASCII: game fonts lack most non-ASCII glyphs.
- Write British English, with the Oxford comma ("colour", "centre", "defence"; "red,
  green, and blue"), in UI strings, comments, and docs. API names keep their own spelling
  (`alignHorizontal`, `ACHIEVMENT_SONG_1`).
- Wrap every callback handed to PrettyUI in `app.defer(fn)` (PrettyUI, Callbacks).
- Never touch a component of an unloaded interface, not even to destroy it: it can crash
  the client past any pcall (PrettyUI, Lifecycle).
- `PersistentDB` only in `src/store.lua`, and no API calls in the pure modules
  (Conventions). Store large numbers such as timestamps as strings (Client API, Storage).
- Mark behaviour not yet verified in the client with a `ponytail:` comment, and list it in
  CLIENT_TESTING.md.

## Conventions
- `src/timers.lua`, `src/settings.lua`, `src/time/clock.lua` and `src/ui/colour.lua` make no
  API calls, so the specs run on plain Lua; PersistentDB is only touched in `src/store.lua`.
  State changes go through the actions: the timers' in `src/timer_actions.lua`, the settings'
  (`app.settings`) in `src/settings_actions.lua`.
- `src/` is grouped by feature: `time/` (the clock and its sources; `sync.lua` reads them,
  and main.lua does what the timers do with the time), `triggers/` (what restarts timers),
  `sound/`, and `ui/` (`ui/overlay/` splits the overlay: the panel, its band, its
  contents and cells, its layout arithmetic, notices, menus; `ui/common/` holds the
  generic UI helpers, which know nothing of timers). DEVELOPMENT.md's Layout section
  lists every file.
- Modules `require` the modules they use; `app` (main.lua) carries only the session's
  state, actions, and callbacks, and each module's "app fields used" comment lists what it
  reads.
- What may change under the plugin (PrettyUI internals, undocumented client behaviour)
  fails alone (src/guard.lua). Check an internal is there before using it, and change a
  PrettyUI method only with `guard.replace` (its own takes over if ours fails) or
  `guard.after` (ours is dropped if it fails); where PrettyUI's own would be worse
  (the combo box's slow filter), run ours under `guard.run` with no fallback. main.lua
  runs each part of the tick, each deferred action, and each part of the shutdown with
  `guard.run`, so a failure is logged (once per name and error a load, up to three
  errors a name; published plugins too) and the timers keep counting, saving, and
  playing alarms. The smoke runner fails on any guarded failure, and
  `spec/smoke/guards.lua` breaks internals on purpose.
- Modules stay loaded across main.lua's loads (the smoke test dofiles it again and again):
  keep per-load state in `create()` closures or reset it at load (`sound.reset()`). A cache
  that's refilled before it's read (src/ui/overlay/layout.lua's widths) can stay at module
  level.
- Saved timers are one PersistentDB value, `persistent-timers-saved` = `{ savedAt, timers }`:
  a running timer by its end time (`endsAt`, a string), paused and finished ones by
  `remaining`. Loaded, running timers wait (`Timers.isWaiting`) until the time is known
  (src/time/clock.lua), then `Timers.settle`. Nothing is live yet, so breaking changes to
  saved data need no migration.
- A timer's `kind` (src/timers.lua, "Kinds") says what sort it is: nil for a plain timer,
  or "logout", "xp", or "alarm". What restarts one comes from its kind
  (`Timers.restartOn`), and a kind's own fields (`xpSkill`; `atMinute`, `atDay`) are kept
  only on a timer of that kind. Test the kind, not the presence of a field.

## Before you finish
1. Run the specs from the repo root: `lua spec/run.lua` (it runs `spec/timers_spec.lua`,
   `spec/clock_spec.lua`, and `spec/ui_smoke.lua`). For a UI change, extend the smoke
   checks (and the mock, if the change uses client or PrettyUI behaviour it doesn't model
   yet): Tooling.
2. Run the LuaLS check (Tooling), if Smart App Control lets it run; aim for no problems.
3. Update the docs the change affects (below).

### Docs: what goes where
- `README.md`: for players. What the plugin does and how to use it (the overlay,
  layouts, editor, plugin window, finishing, logout and XP timers, saving),
  permissions, and differences from Alt1. Update it with any change a player would
  notice; keep implementation detail out.
- `DEVELOPMENT.md`: running it in the beta client, the specs, the file Layout (add
  every new or moved file), and "How it works" (saving, the PC clock, alarm buses).
- `CLIENT_TESTING.md`: what's been seen working in the client and what hasn't. Move
  an item to "Seen working" once the user confirms it in the client, and add new
  unverified behaviour (alongside its `ponytail:` comment).
- `tools/README.md`: the tools, and the cache formats they read (game sound IDs).
- `AGENTS.md` (this file): rules, conventions, tooling, and client and PrettyUI behaviour
  found the hard way. Add a finding where an agent would look for it, with how it was
  found and when ("seen in the client, Nov 2026", "dev probe").

## Tooling
- `lua` (5.4) is on PATH. `spec/ui_smoke.lua` runs main.lua headless against a mock of
  the client API and PrettyUI 1.3.x. The mock models client behaviour found the hard way
  (callbacks running as PrettyUI, content-container parents, PrettyUI's shared Logic
  subscriptions); extend it with each UI change. It's `spec/smoke/mock.lua`, and the checks
  are one file per area in `spec/smoke/`, run in order by `spec/ui_smoke.lua` (each its own
  chunk, so none nears Lua's 200-local limit). Add checks to the area's file, a new area as
  a file listed in the runner, and helpers several areas need at the end of the mock.
- `lua-language-server` ships with the VS Code extension
  (`~\.vscode\extensions\sumneko.lua-*\server\bin\`); it's unsigned, so it only runs while
  Windows Smart App Control is off. Check the whole project from the repo root with
  `lua-language-server --check=. --checklevel=Information --check_format=json --check_out_path=<file>`;
  aim for no problems.
- `gh` is not installed; use `curl` against api.github.com for GitHub lookups.
- `C:\ProgramData\Jagex\RuneScape-BETA\dev_plugins\persistent-timers` is a junction to this
  repo: edits are live after `prl`. Never delete it recursively.
- The beta client: DEVELOPMENT.md, "Run it in-game", has the steps. What trips it up:
  - `tools/launch-beta.cmd` passes the beta config with literal brackets: `%5B`/`%5D`
    aren't decoded and silently launch live. The launcher log,
    `%LOCALAPPDATA%\Jagex Launcher\logs\host.developer.<date>.log`, shows the arguments
    passed.
  - On this machine Smart App Control blocks the beta client
    (`C:\ProgramData\Jagex\launcher\BETA\rs2client.exe`, signed "Client Code Sign", not
    Jagex Limited): the loading screen flashes and closes. Check the
    CodeIntegrity/Operational event log (ids 3033/3077) before debugging anything else.
    Turn it off while testing, in Windows Security > App & browser control (it can be
    turned back on).

## Dev plugin tools
A plugin loaded from `dev_plugins` (src/dev.lua) gets these; a published one doesn't.
- The plugin window's Dev section:
  - "Chat access" (on by default): ticked, src/time/chat_clock.lua grants `chatAccess` at
    every load and at once, though plugin.json doesn't list it; unticked, it revokes it
    (`ppd`), to test without chat. Ticking it while timers wait for the time stands in for
    allowing it in the Plugin Hub mid-session.
  - "Use PC clock" (on by default): the PC's clock always wins, so to test the other time
    sources, untick it; the next load (`prl`) skips it, and the time comes from the chat
    line or the game clock.
  - "Reset all settings": deletes the saved settings, so every one is back
    at its default, as after a fresh install. Timers and the two checkboxes above are kept.
  - "Crash client": crashes the game client (src/dev.lua's `crashClient`: sounds that
    crashed it once, then stylesheet keys of 2^31 or more), so PluginShutdown doesn't
    run: to test what a crash leaves, such as the login music volume "Custom volume"
    holds (the next load puts it back if the option is still at the alarms' level).
  - "Stopwatch at 59:50": opens a stopwatch, stopped, 10 seconds short of an hour, to
    see the time grow to H:MM:SS.t.
- "Test: missing sound (dev only)" in the alarm list, a name the game doesn't have: pick it
  and save to see the missing-alarm handling (the editor's note, the fallback sound).
- Developer console lines (src/dev.lua's `dev.log`; the client prefixes each with the
  plugin's name): its load and shutdown, "chat access: granted" or "not granted" at load
  and whenever it changes, and "PC clock not used: ..." with the reason whenever it isn't.

## Types
- `types/rs3/` is an unmodified copy of Scyllasis/rs3-plugin-lua, and `types/prettyui/` of
  PrettyUI's official LuaLS addon (1.4.0; classes `PrettyUI.X`), each pinned in its README.
  Never edit them: put missing API, fixes, and the PrettyUI internals we use in
  `types/local.d.lua`, where what was found in the source or the client wins over the
  definitions.
- Sources of truth: the official docs (https://developer.runescape.com/rs/), then the
  client-tested notes in UberMouse/rsplugins `docs/api-concepts.md`. For PrettyUI: its
  source, then its docs (`docs/content/` in its repo, also https://prettyui.j3.gg/), then
  the definitions (generated, with gaps: `NewComponent` and the other functions exported
  straight from a module come out as empty classes).
- PrettyUI's source: https://github.com/PrettyRS/prettyui (BSD-3-Clause), with tags and
  release zips per version; releases also carry the LuaLS addon
  (`PrettyUI-luals-addon-<tag>.zip`). The client runs what mod.io serves, cached as
  `C:\ProgramData\Jagex\RuneScape-BETA\plugins\6398181\6398181.zip`: 1.3.3 as of Nov 2026,
  which has no tag (it's between 1.3.0 and 1.4.0; its `plugin.json` gives the version).
  1.4.0 was tagged on 24 Nov 2026 and submitted for review, not yet served. Unzip copies
  outside the repo.
- Other RS3 stubs (MIT), compared with `types/rs3` in Nov 2026:
  FriendlyDevelopment/runescape-api-stubs and TMHSDigital/RS3-Developer-Tools
  (`packages/luals-stubs`, regenerated weekly from the docs; its `api-changes.md` logs API
  doc changes). Both type-check this plugin as cleanly, but neither has hover
  descriptions, so `types/rs3` stays. FriendlyDevelopment's `consts/` lists every `id.*`
  and `var.*` name with its number (`Sound.lua`, `Sprite.lua`, `Font.lua`,
  `Component.lua`, `VarPlayer.lua`, ...; 53 MB, last updated 21 Oct 2026): to check a name,
  clone it outside the repo and grep it, rather than adding it to `.luarc.json` (it slows
  LuaLS a lot). Names the game added since are only in the client's cache (Client API,
  "`id` and game names").

## AI uploads (Jagex's rule)
- Jagex's plugin guidelines ("AI restrictions",
  https://developer.runescape.com/rs/submission/guidelines.html#ai-restrictions): never give
  an AI model code or documentation you aren't licensed to, and reading it into this
  conversation counts. Other developers' plugins and their docs need the author's
  permission, which an open-source licence gives.
- Allowed: Jagex's own docs and examples, and code under an open-source licence: MIT, BSD,
  or Apache (read and reuse, keeping the notice), GPL (read only: copying its code would put
  ours under the GPL). This covers PrettyUI (BSD-3-Clause: its repo, release zips, the
  client's cached copy of the same code, and its docs, which live in the repo), `types/rs3`
  (Scyllasis/rs3-plugin-lua, MIT) and UberMouse/rsplugins (MIT). Check a repo's licence
  first (`curl` api.github.com/repos/<owner>/<repo>/license); "Other" or none means not
  allowed.
- Not allowed without the author's permission: any plugin without such a licence, or only
  on mod.io (Menu Entry Swapper and Farming Timer, for example). Take colours and styles
  from the game itself, or from allowed plugins.
- AI-assisted code is otherwise fine with Jagex, provided the user has reviewed and
  understands it, and it stays readable and well commented.

## PrettyUI
Global `prettyui`, loaded via plugin.json `requiredDependencies` (mod.io 6398181).

### Lifecycle
- Give every root (Window, Panel, SimpleView, standalone SpriteButton) `categoryID = "auto"`.
  Build native children under PrettyUI hosts with `prettyui.NewComponent(ui.X, parent)`.
- No API clears a window's content: rebuild it (destroy, then create) instead.
- A panel has no `SetContentHeight` (only its content owners have one): pass
  `contentHeight` in the options.
- Destroy standalone SpriteButtons and `Tooltip.attach` handles yourself; hosts clean up
  what their `Add...` helpers created.
- Close a Window from its own buttons with `Close()` (with `destroyOnClose`). Defer anything
  that destroys a button's own parent to the next tick (the overlay's `invalidate()`).
- When rebuilding a Panel inside an `Event.Logic` tick, create the new one before destroying
  the old. PrettyUI drops its shared Logic subscriptions (resize handles, Alt-drag poller)
  when its last Panel goes and re-adds them for the next, and a subscription dropped and
  re-added under one name in the same dispatch is lost (rsplugins "Dispatch edge cases"):
  the resize edges stop showing and Alt-drag stops.
- Never touch a component of an unloaded interface, not even to destroy it: that can crash
  the client, past any pcall. Logging out unloads the game's interfaces before
  `PluginShutdown`. PrettyUI's own Destroy methods check `GetInterface` first; BuffBar's
  removeBuff/removeDebuff don't, so src/ui/buff_bar.lua checks the bar's interface (by
  number, `id.Component` value >> 16) before removing an entry, and otherwise just forgets
  it.

### Callbacks
- Callbacks PrettyUI fires (button actions, `onChange`, `onConfirm`, `onPositionChange`) run
  as the PrettyUI plugin (errors say `in PrettyUI(-1)`): our globals such as `prettyui` are
  nil, and `PersistentDB` writes fail with "missing local plugin information". Wrap every
  callback handed to PrettyUI in `app.defer(fn)`, which runs it on our next `Event.Logic`
  tick. A callback that only touches locals (Window `onClose`, Confirm `onCancel`) can stay
  direct.

### Controls
- `AddSprite` (PrettyUI 1.3.0's Sprite) sets `root.sprite`, which the client doesn't draw:
  set `root.spriteID` too (src/ui/common/info_icon.lua does).
- A Slider places its handle from its track's width when made, before the client has
  sized a full-width track, and again only when its value changes: at its max the handle
  didn't show. src/ui/plugin_window.lua sets each slider to another value and back a tick
  after building (seen in the client, Nov 2026).
- A SpriteButton (anything with a tooltip) needs a PrettyUI content container as its parent
  (`panel.content`, `window.content`), not a native layer made with `NewComponent`: its
  tooltip builds a container there, and PrettyUI errors "this parent cannot host a content
  container".
- A ColourPicker (`AddColourPicker`) opens its picker window on the outermost parent (the
  plugin layer); destroying the host window destroys the picker and that window too (1.3.0
  source: a Window destroys every control it added).

### BuffBar
- `prettyui.BuffBar` is one module shared by every plugin using PrettyUI: remove only your
  own handles (src/ui/buff_bar.lua); `BuffBar.Shutdown()` would remove every plugin's
  entries. Its handles can change only an entry's label (text and colour), icon, tooltip,
  and visibility; the font, border, and background are set when adding.
  src/ui/buff_bar.lua pulses the background through the internal entry lookup the handle
  methods use, guarded: without it, no pulse there.
- Pass `categoryID = "auto"` in BuffBar's `addBuff`/`addDebuff` options too (read via
  `Components.policyOf` in its source; its docs don't list it): without it the entry takes
  the legacy allocation, and PrettyUI logs its "legacy category allocation" notice to the
  console (seen in the client, Nov 2026). The smoke mock's BuffBar checks for it.
- Icons are `id.Sprite` names (Client API, "`id` and game names").
- An entry has no click option and its parts are click-through, but in 1.3.3 the
  layer its tooltip hangs on (`entry.tooltipTarget`, internal) takes the mouse: an
  `ONCLICK` hook there fires, and the game under the entry doesn't get the click,
  with or without the hook (seen in the client, Dec 2026). 1.4.0 sets that layer
  `clickthrough = true` in `setTooltip`, keeping its hover; src/ui/buff_bar.lua
  sets it back while a click would dismiss the entry (read from the 1.4.0 source,
  Dec 2026).

## Client API (confirmed)

### Sandbox and lifecycle
- No `os`/`io` in the sandbox: both globals are nil (probed in the client, Nov 2026).
- The client's `require` gives nil for a module that returns a function (seen in the
  client, Nov 2026): return a table.
- Never pass a client function straight to `pcall` (`pcall(Event.Logic.Unsubscribe, name)`):
  called so, it has no Lua caller, so the client can't tell whose call it is (PrettyUI
  1.3.3's `src/core/components.lua` says so of `log`, read Dec 2026), and Unsubscribe
  passed so aborted the client on self-reload (rsplugins). Call it from a Lua function
  instead (`pcall(function() ... end)`), as src/guard.lua's callers do. Keep our own
  Unsubscribe calls outside pcall altogether: only that form is confirmed safe.
- A global `PluginShutdown()` must unsubscribe events (directly, not via pcall) and destroy
  everything this plugin put on the shared plugin build layer, or `prl` stacks duplicates.
- Logging out to the lobby stops the plugin, calling `PluginShutdown()`, which runs to the
  end, so the save completes. After logging back in it stays disabled until re-enabled in
  the Plugin Hub (or with `prl`), then loads fresh (seen in the client, Nov 2026).
- `Event.Logic` runs at 50 Hz and keeps real time: exactly 3,000 ticks per game-clock minute
  through loading screens, lag, high graphics settings, and the game minimised (counted with
  temporary dev logging, Nov 2026); `Event.Draw`'s `timeDeltaSecs` summed to the same 60 s.
  Subscribing the same name twice keeps the *first* callback.
- While the game's developer console is open, no hover cursor changes anywhere (resize
  edges, buttons): close it before checking a cursor (seen in the client, Nov 2026).

### Time
- To the second, without permissions: `math.randomseed()` with no arguments returns the
  Unix time under Lua 5.4 (not 5.5), seen in the client (Nov 2026). Its sources, limits,
  side effects, and moderation risk are in src/time/system_clock.lua's header; the checks
  on the value are `Clock.plausibleNow` (src/time/clock.lua). `os.time()` is tried first,
  in case the client ever offers it (the smoke mock hides `os`, as the client does).
- The game clock: `var.VarPlayer.CLOCK_TIME_DATE_MINUTES` (whole minutes). It only
  updates while the game clock is shown (Settings > Interfaces > Game Clock): hidden, it
  keeps an old minute across sessions; shown again, it's current at once, not only at
  the next minute change (seen in the client, Nov 2026).
- Key events' `timestamp` (ms) isn't wall time: it read about 7.7 days, a steady ms clock
  with another start (probably the PC's uptime).
- No other variable gives the time to better than the minute. FriendlyDevelopment's name
  lists (62,360 VarPlayer, 7,802 VarClient) have only past dates, RuneDays, and minute
  counters. The cache's var name table (js5-67.jcache entry 61, the sound names' format;
  VarPlayer names) has `LOBBY_DATE_MINUTES`, `LOBBYSCREEN_CURRENT_MINUTE`,
  `LOBBY_RUNEDAY`, and `CLOCKCORRECT`, but in game all read 0 (the lobby ones are probably
  set only in the lobby, where plugins don't run), and `LOGIN_LOGOUT_TIMER` stays at 61
  (dev probe, Nov 2026). The API has no RuneDate either.
- Chat timestamps give the exact time, with `chatAccess` (Chat, below).

### Storage
- `PersistentDB` stores numbers as 32-bit floats (34.86 reads back as 34.86000061035156).
  Near today's Unix time that's 128-s steps, so store large numbers such as timestamps as
  strings. A whole number may come back as a float too (425.0; the smoke mock gives them
  back so): check one with `math.tointeger`, not `math.type(v) == "integer"`.
- The beta client's PersistentDB is SQLite: `C:\ProgramData\Jagex\RuneScape-BETA\plugins\PluginData.db`,
  table `DataStore (PluginID, Key, Type, Value)`. Open it read-only (`?mode=ro`) to see what
  the plugin stored.

### `id` and game names
- The `id` global can't list names. Its namespaces (Achievement ... Sound, Music,
  VarPlayer: 34 of them, Nov 2026) are tables holding only `FromID` (a function) and
  `assetTypeID`; names such as `id.Sound.ARCH_INFO_POPUP` resolve on lookup, and an
  unknown name gives no usable number (checked in the client, Nov 2026).
- The names and numbers are in the client's cache instead (tools/README.md, "Game sound
  IDs"): `js5-67.jcache` entry 64 for sounds (`tools/sound_names.py` lists them; keep the
  CSV out of the repo), 49 for sprites (`id.Sprite`, such as BuffBar icons) and 90 for
  fonts (`id.Font`), all in the same format.
- Don't walk `id` from a plugin: two dev probes that did, in batches, saving checkpoints
  to PluginData.db, were each followed by a client crash, the second after the probe had
  finished; the cause is unknown. It wasn't `log(...)`, which both called: `log` writes to
  the developer console without a crash for one line, 100 lines in one tick, one
  10,000-character line, and 1,000 lines over 10 s (dev probe, Nov 2026).

### Audio
- Alarms are game sounds only: `audio.Play(id.Sound[name])` (it takes a number), no
  params (proven with ARCH_INFO_POPUP). No bundled sound files (custom resources get extra
  review in moderation).
- `audio.SoundPlaybackParams`' `volume` doesn't scale game sounds: under 1 (0.99, 0.5, 0.1)
  is silent, and 1 to 255 all sound the same (checked in the client, Nov 2026), also with
  `type = SCRIPT` and `delayTick = 0` set explicitly, as Event Sound Library (Rcm37) does
  for its volume slider (dev test, Nov 2026). Jagex's docs give `volume` as a 0 to 1
  fraction, with examples on plugin resources: it probably scales only those (untested;
  Event Sound Library plays its own .ogg files).
- `audioBus` does work for game sounds. The buses are a fixed list (no custom bus), and
  they're how the plugin window's Audio choice sets the level (src/sound/controller.lua,
  dev probe on ARCH_INFO_POPUP, Nov 2026):
  - MASTER plays them past the game's effects and voice sliders and its mute, louder than
    SFX at 100%.
  - MUSIC_LOGIN (3; the stubs misspell it MUSIC_LOGIC) plays game sounds in game at the
    client option `game.options.VolumeLoginMusic` (0 to 255, read/write; Jagex's own docs
    example sets it), past the effects slider and the game's mute, a little quieter than
    MASTER at 255. Only the login screen plays music on it, so "Custom volume" holds that
    option at its slider's level while the plugin runs and puts the player's value back.
    A client crash ("Crash client") left the option at the player's own value, not the
    alarms' level (seen in the client, Nov 2026): the client seems to save it only on a
    clean exit.
  - VOICEOVER and DIALOG_SUB played at normal level; SFX_SUB and the animation sub-buses
    quieter; MUSIC, AMBIENT, MUSIC_SUB, and the three location buses nothing (their sliders
    may have been at 0).
- Spatial sound (`emitterShape` SPHERE_NO_PANNING, `origin` in fine units, 512 a tile,
  from `Player.GetEntity().position`) gets quieter with distance from the player or
  camera, out to `maxDistance` (beyond it `audio.Play` returns nil).
- `audio.Play(id.Music.ACHIEVMENT_SONG_1)` (8293, the game's spelling) played nothing on
  the default bus; the music sliders may have been at 0.
- For plugin resources, should they come back:
  `audio.Play(Plugin.resources.<name>, params)` loads the resource itself;
  `PluginResource:Load()` returns a status enum, not the resource.

### Player activity and XP
- Player activity (src/triggers/activity.lua; dev probe, Nov 2026): `Event.KeyDown` fires
  for key presses, also while typing in chat; `Event.MiniMenuEntrySelected` for clicks that
  do something, plain left-clicks included ("Walk here"); there's no other click event.
  `Mouse.GetPosition` changes as the cursor moves within the game window, also while it
  isn't focused; camera drags and clicks on empty interface space show up only as that.
- The game's idle logout (the wiki: clicks, cursor movement within the window even
  unfocused, and keys while focused reset it) came 903 s after the last cursor movement,
  with `var.VarPlayer.LOGOUT_TIMER_MINUTES` = 15 (5, +5 for members, +5 with a Jagex
  Account). It and `LOGIN_LOGOUT_TIMER` (61, meaning unknown) read 0 once logging out has
  begun, so read the length while logged in.
- XP gains (src/triggers/xp.lua): `Event.SkillTransmit` fires as XP is gained, with the
  skill's `oldXP` and `newXP`; the XP timer counts `newXP > oldXP` (seen in the client,
  Nov 2026). Whether it fires for every skill at login is unknown.

### Chat
- The chat fallback is DORMANT: plugin.json doesn't request `chatAccess`, since the PC's
  clock gives the time. `ChatClock.OFFERED` (src/time/chat_clock.lua) mirrors plugin.json
  and gates the copy suggesting chat; that file's header says how to bring it back, and
  every use of chat access is marked DORMANT.
- With `chatAccess`, `Event.ChatMessage.timestamp` is the real time in Unix seconds, also
  for the plugin's own `Chat.AddMessage` lines, which come back one logic tick later as
  `chatType` 33 (PLUGIN), and also with chat timestamps hidden in the game's settings.
  Writing `event.chatMessage` in the handler changes the line before it's drawn; blanking
  it leaves an empty line (with its time prefix). Lines can't be removed.
- For a dev plugin, `ppe` typed in the console didn't grant the permission, but
  `ExecuteConsoleCommand("ppr <plugin>")` then `("ppe <plugin> chatAccess")` from the
  plugin's load did, and `prl` clears it again (seen in the client, Nov 2026).

### UI
- `rgba` is `0xRRGGBBAA`. Game fonts lack most non-ASCII glyphs; keep UI strings ASCII.
- `ui.InputField:Setup(visibility, filter, maxLength)`: the first argument is
  `ui.TextContentVisibilityMode`. Its `text.alignHorizontal` centres the placeholder
  (`emptyText`) but not the typed value or caret, which stay left (seen in the client,
  Nov 2026), and no stylesheet centres it (below). Centring the value by hand (margins
  updated as it's typed) is glitchy; the game's own centred inputs do it some other way.
- Stylesheets (dev probe, Nov 2026): `ui.StyleValue` keys are 32-bit hashes of property
  names (`input.content.margin.bottom` = 2547175058), resolved on lookup like `id`: walking
  it gave one example name per category. About half are 2^31 or above, which crash
  `GetValue`. None of the 11 readable ones are set on `INPUT_DEFAULT` (117, parent 55),
  `INPUT_SEARCHBOX_24PX` (399) or the `BP3_TEXT_WHITE_NOTOSANS[_CENTRE]_*` sheets.
  The sheets themselves are in the cache, `js5-60.jcache`, one entry per sheet ID: a
  big-endian i16 parent (-1 for none), a u16 count, then per property a type byte (0), the
  u32 hash, and an i32 value (all 235 parse so, Nov 2026). The BP3 text sheets are empty
  there. The input sheets set only a sprite, margins, and sizes, with no alignment;
  checkbox alignment is key 528560253 (-1 left, 0, 1 right: `CHECKBOX_DEFAULT_*_ALIGNED`).
