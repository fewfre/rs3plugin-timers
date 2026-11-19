# Persistent Timers — RuneScape 3 plugin

A port of [fewfre/Alt1Timers](https://github.com/fewfre/Alt1Timers) (a Svelte/TS
web app for the Alt1 Toolkit) to the **official RuneScape 3 Lua plugin API**
(<https://developer.runescape.com/rs/>). An always-visible overlay shows your
countdown timers; a **Manage** panel adds a timer (duration, notify-on-finish,
alarm). A finished timer plays its sound, turns its row amber until restarted,
and, if "notify" is on, flashes the row red for 3 s first. Timers are saved on
every change, when they finish, on shutdown, and every 30 s while one is running.

## What the RS3 plugin format is

No build step, no Java/Maven. A plugin is a folder the beta client reads:

```
persistent-timers/
  plugin.json        # manifest: name, version, contactEmailAddress, flags
  main.lua           # entry point, executed when the plugin is enabled
  src/
    timers.lua       # pure timer model + math (require'd by main.lua)
    management_panel.lua  # add/edit/delete UI panel
    timer_ui.lua     # always-visible overlay rows + refresh + finish flash
    sound.lua        # alarm-sound catalog + playback
  resources/
    alarm2.ogg       # bundled alarms (.ogg) -> Plugin.resources.<name>
    bell.ogg         # all preset sounds are .ogg; new timers default to None
    elevator.ogg     # add more by dropping a .ogg + a SOUNDS entry
    ...
  types/rs3/         # Lua type defs for editor autocomplete (vendored, MIT)
  spec/timers_spec.lua  # offline self-check of the timer logic
```

- **Language:** Lua 5.4. Modules load with `require("path")` (relative, cached).
- **Manifest** (`plugin.json`): `name`, `version`, `contactEmailAddress` are
  required; `hasRibbonIcon`/`hasSettingsIcon` add a UI surface (built on
  `Event.ContentLayerReady`/`SettingsLayerReady`; not used yet); permissions are
  only `httpAccess`/`chatAccess`/`trackingAccess` (this plugin needs none).
- **API** is Lua globals: `Event` (e.g. `Event.Logic` @ 50 Hz), `ui`
  (`ui.Panel.new(parent)`, `ui.Text`, `ui.Button`… with `.content`/`.label`),
  `PersistentDB` (structured tables — the localStorage replacement),
  `audio.Play(Plugin.resources.alarm2, params)` (Play loads the resource;
  `:Load()` only returns a status enum), `id.Component.*`/`id.Font.*`.
  A global `PluginShutdown()` runs on disable/reload; it unsubscribes, saves,
  and destroys this plugin's components on the shared build layer.

### Run it in-game
Drop the folder at `dev_plugins/persistent-timers/` (e.g. `…/Jagex/RuneScape-BETA/`).
In the **beta world**, press `ALT+`` ` and:

```
prf                     # refresh the plugin list
pon persistent-timers   # enable
prl persistent-timers   # reload after editing
```

Then submit the folder to [Mod.io](https://mod.io/) for moderation.

### Test the logic locally (no client)
```
brew install lua        # Lua 5.5 is fine
lua spec/timers_spec.lua
```
The pure model (`timers.lua`) has no API deps, so it runs anywhere. The UI/audio/
DB layer can be driven offline with
[NodexisLabs/rs3-plugin-testkit](https://github.com/NodexisLabs/rs3-plugin-testkit)
(its `rs3test run` mocks the whole plugin API).

## Dev resources (autocomplete + docs)

- **Type defs / autocomplete:** the vendored `types/rs3/` (the `library/` of
  [Scyllasis/rs3-plugin-lua](https://github.com/Scyllasis/rs3-plugin-lua), MIT;
  see `types/rs3/README.md`) + `.luarc.json` wire up
  [Lua Language Server](https://github.com/LuaLS/vscode-lua) for completion,
  hover (with links to the official docs) and type checking. Installing that
  VS Code extension also adds a UI preview, plugin checks and deploy.
  For full `id.*` resource-id completion, add
  [FriendlyDevelopment/runescape-api-stubs](https://github.com/FriendlyDevelopment/runescape-api-stubs)
  (its `consts/Component.lua` lists every `id.Component.*`).
- **Example plugins + docs:** [UberMouse/rsplugins](https://github.com/UberMouse/rsplugins)
  (extensive `docs/`; `docs/api-concepts.md` has client-tested API notes), [markconigliaro1/runescape-plugins](https://github.com/markconigliaro1/runescape-plugins).
- **Offline test kit:** [NodexisLabs/rs3-plugin-testkit](https://github.com/NodexisLabs/rs3-plugin-testkit).

## What was dropped / changed from Alt1

- **Dropped (no RS3 equivalent):** OS title-bar text, cursor tooltip, OS
  notification. "Notify on finish" is now a 3 s red row flash.
- **Audio:** RS3 audio resources must be **Ogg**. The original's preset `.wav`
  sounds are now bundled in `resources/` as `.ogg` (`alarm2`, `bell`, `elevator`,
  `notification1`–`3`, `nuclear`, `oilrig`) and wired into the add/edit combo.
  New timers default to None (`Timers.DEFAULT_SOUND = ""`), as in Alt1; drop
  more `.ogg` files into `resources/` and add them to `SOUNDS`.
- **Model:** Alt1 stored `{start,length,paused}` as wall-clock ms, so timers kept
  running while it was closed. The plugin sandbox has no `os` library, so we store
  a frozen `remaining` and decrement per logic tick (pause freezes it): timers
  only run while logged in. (A minute-resolution wall clock exists —
  `var.VarPlayer.CLOCK_TIME_DATE_MINUTES` — if offline catch-up is wanted.) `titleBar`/
  `cursorTooltip` are gone; `notificationOn`→`notify` (visual); `sound` is a
  resource key.

## Known unverified seams (needs the client to confirm)
Marked `ponytail:` in the code:
- `ui.InputField` text read (`form.name.content`) — unverified; a blank name falls
  back to the duration ("1h 30m"), as Alt1 shows it.
- `ui.ComboField.selectedLabel` read — unverified; an unreadable selection keeps the
  timer's current sound (None for a new timer).
- `config.Font.MUSEO_SANS_13PT_BOLD:GetStringWidth` for truncating long names;
  falls back to a character cap.
- `Text.rgba` (0xRRGGBBAA) for the flash color, and exact panel layout coordinates.
- Button labels are plain ASCII (`||`, `>`, `R`, `E`, `X`): game fonts lack most
  Unicode symbols. To be replaced with sprite buttons in the UI rework.
- `Event.Logic` drives the countdown; it ticks while in-game (not in menus/closed).
