# Persistent Timers — RuneScape 3 plugin

A port of [fewfre/Alt1Timers](https://github.com/fewfre/Alt1Timers) (a Svelte/TS
web app for the Alt1 Toolkit) to the **official RuneScape 3 Lua plugin API**
(<https://developer.runescape.com/rs/>), with its UI built on
[PrettyUI](https://prettyui.j3.gg/) so it looks native.

**Requires PrettyUI** (Plugin Hub / mod.io id `6398181`), a UI library plugin.
It is declared in `plugin.json` as a required dependency, so the client loads
it first.

## Using it

- **Overlay.** A semi-transparent panel lists your timers. Each row has a
  progress bar, the name, the countdown in the middle (or PAUSED / DONE), a pause/resume
  button (restart once the timer is done), and an action-menu button that opens
  Restart, Edit and Delete (delete asks first), plus up and down arrows to reorder
  when there is more than one timer (the menu stays open under the moved
  timer). A click elsewhere on the overlay closes it. Hold **Alt** and drag
  anywhere on the panel to move it, even with the game interface locked; drag
  its left or right edge to make it wider or narrower. Position and width are
  saved. **+** adds a timer; the eye button hides the overlay. The header (title
  and those two buttons) can be hidden from the plugin window.
- **Add / edit window.** Name (optional; a blank name shows the duration, like
  "1h 30m"), hours and minutes (a blank field is 0; the 0 shows as a placeholder), "Popup when
  finished", "Pulse when finished", and an alarm sound
  (previewed when you pick it). Editing keeps the time already elapsed, and
  restarts a timer that has finished or whose new length is already used up,
  as Alt1 did.
- **Finishing.** The alarm plays, the row turns amber until restarted (with
  "Pulse when finished", its bar slowly brightens and dims, once every 2
  seconds), and with
  "Popup when finished" a popup shows the timer's name (names collect if
  several finish). It starts at the top centre of the game screen; drag its
  title bar to move it (the spot is saved). It closes after 5 seconds by default
  (set in the plugin window; 0 keeps it until closed), not counting while the
  pointer is over it, or with its X.
- **Ribbon icon.** Opens the plugin window: add a timer, show/hide the overlay
  or its header, reset its position and size, and under "Popup alerts" set how
  long popups stay, show a test popup, or reset the popup's position.
- **Saving.** Timers are saved on every change, when one finishes, on shutdown,
  and every 30 s while one is running, with the time of the save. Timers keep
  running while you are logged out: on login they count down the time away,
  and any that finished meanwhile alarm then. Never early:
  - **With chat access allowed** (optional permission `chatAccess`): exact. At
    login, when a timer was running, the plugin adds one line to your chat
    (seen only by you), reads the time from it, and turns it into a summary
    such as "Away 10m 15s: 2 timers counted down, 1 finished."
  - **Without it**: from the game's minute clock, up to a minute late. This
    needs the **game clock shown** (Settings > Interfaces > Game Clock): while
    it's hidden the game doesn't update its time, so time away isn't counted. If
    the clock hasn't changed for over 75 seconds of play (and chat access isn't
    allowed), the overlay shows a warning line until it does.

## Permissions

- **`chatAccess` (optional).** Used only to read the current time at login: the
  plugin adds one local chat line (never sent anywhere), reads its timestamp,
  and rewrites it into the catch-up summary. It reads no other chat. Chat lines
  can't be removed, so the line stays in your chat. The mod.io description has
  to state this.

## Layout

No build step. A plugin is a folder the beta client reads:

```
persistent-timers/
  plugin.json          # manifest: name, version, contact, ribbon icon, PrettyUI dependency
  main.lua             # entry: wiring, actions, Event.Logic loop, PluginShutdown
  src/
    timers.lua         # pure model: tick/pause/restart, edit rules, formatting, parsing
    clock.lua          # pure wall-clock tracking: catch-up for time logged out
    store.lua          # PersistentDB: timer list + overlay settings
    sound.lua          # alarm-sound catalog + audio.Play
    overlay.lua        # always-visible PrettyUI Panel of timer rows
    editor.lua         # PrettyUI add/edit Window
    ribbon.lua         # ribbon window (Event.ContentLayerReady -> SimpleView)
    popup.lua          # movable "timer finished" popup (PrettyUI Window)
    chat_clock.lua     # exact time at login from a chat line (chatAccess)
    textfit.lua        # cut labels to a pixel width with "..."
  resources/*.ogg      # bundled alarms -> Plugin.resources.<name>
  spec/*_spec.lua     # offline tests of src/timers.lua and src/clock.lua
  spec/ui_smoke.lua    # headless run of main.lua against a mocked client + PrettyUI
  types/               # editor-only type stubs (vendored, MIT) + local.d.lua additions
```

The split follows [Chore Tracker](https://github.com/UberMouse/rsplugins): a
pure core (`timers.lua`) with no API calls, tested on plain Lua, and a thin
shell of client-facing modules. Every state change goes through the actions in
`main.lua`.

### Run it in-game
No separate download: the plugin beta is the normal client started with the
beta config (official guide: <https://developer.runescape.com/rs/tutorial/1helloworld.html>).
Fully close the game and the Jagex Launcher, then open the launcher link
`jagex:launch=runescape,args=[configURI=rs-launch://www.runescape.com/jav_config_beta.ws]`.
Use literal `[` `]`: the launcher does not decode `%5B`/`%5D`, and with them it
silently starts the live game. On Windows, run `launch-beta.cmd` (it first checks
the launcher is closed), which does:

```powershell
& "C:\Program Files (x86)\Jagex Launcher\JagexLauncher.exe" --config="jagex:launch=runescape,args=[configURI=rs-launch://www.runescape.com/jav_config_beta.ws]"
```

The first beta launch creates `C:\ProgramData\Jagex\RuneScape-BETA`; click
**Import save** in the lobby. Point `dev_plugins\persistent-timers\` inside it at
this repo with a directory junction (no admin needed), so `prl` picks up edits
without copying:

```powershell
New-Item -ItemType Junction -Path "C:\ProgramData\Jagex\RuneScape-BETA\dev_plugins\persistent-timers" -Target (Get-Location).Path
```

To remove it, delete only the link with `cmd /c rmdir "<junction path>"`. Avoid
`Remove-Item` here: Windows PowerShell 5.1 asks to recurse into a junction,
and saying yes deletes the repo's files. Enable PrettyUI from the Plugin Hub
once so the client downloads it. In the **beta world**, press `ALT+`` ` and:

```
prf                     # refresh the plugin list
pon persistent-timers   # enable
prl persistent-timers   # reload after editing
```

Then submit the folder to [Mod.io](https://mod.io/) for moderation.

### Test the logic locally (no client)
```
lua spec/timers_spec.lua
lua spec/clock_spec.lua
lua spec/ui_smoke.lua
```

## Dev resources (autocomplete + docs)

- **Type stubs:** `types/rs3/` (the RS3 API) and `types/prettyui/` (PrettyUI
  1.2.0), both from [Scyllasis/rs3-plugin-lua](https://github.com/Scyllasis/rs3-plugin-lua)
  (MIT), wired up by `.luarc.json` for the
  [Lua Language Server](https://github.com/LuaLS/vscode-lua). Newer PrettyUI
  APIs used here are declared in `types/local.d.lua`. That VS Code extension
  also has a UI preview that can run PrettyUI from the client's download.
- **PrettyUI docs:** <https://prettyui.j3.gg/>.
- **Example plugins + docs:** [UberMouse/rsplugins](https://github.com/UberMouse/rsplugins)
  (Chore Tracker uses PrettyUI; `docs/api-concepts.md` has client-tested API notes).
- **Offline test kit:** [NodexisLabs/rs3-plugin-testkit](https://github.com/NodexisLabs/rs3-plugin-testkit).

## What was dropped / changed from Alt1

- **Dropped (no RS3 equivalent):** OS title-bar text and cursor tooltip.
  The OS notification is now PrettyUI's in-game achievement popup.
- **Changed:** Alt1 reordered timers by dragging; here, use the arrows in a
  timer's action menu.
- **Not ported yet:** the grid/list layout toggle.
- **Audio:** RS3 audio resources must be **Ogg**. Alt1's preset `.wav` sounds
  are bundled in `resources/` as `.ogg` under their Alt1 names. New timers
  default to None, as in Alt1. Add more by dropping a `.ogg` into `resources/`
  and adding it to `SOUNDS` in `src/sound.lua`.
- **Model:** Alt1 stored `{start,length,paused}` as wall-clock ms. The plugin
  sandbox has no `os` library, so we store `remaining` and decrement it per logic
  tick, plus the wall-clock time of each save. At login the exact time comes from
  a chat line's timestamp (with `chatAccess`); otherwise from the game's
  `var.VarPlayer.CLOCK_TIME_DATE_MINUTES` (whole minutes, only while the game
  clock is shown), with `src/clock.lua` pinning the seconds at the next minute
  change. Either way catch-up errs towards finishing late, never early.

## Known unverified seams (needs the client to confirm)
Seen working in the beta client: the overlay (rows, buttons, action menu, Alt-drag,
resizing, tooltips), the add/edit window, sound previews, finish popups, catch-up
for time logged out from the game clock (with the clock shown) and from chat
timestamps (also with chat timestamps hidden). Not yet confirmed:
- **Loading screens.** Timers count down per `Event.Logic` tick. If ticks pause
  during loading screens, the time lost is only corrected by the game clock's next
  minute change, which needs the clock shown; with only chat access, nothing
  corrects it mid-session. Probably seconds at most.
- **Latest layout tweaks**: the tighter row padding, the "game clock hidden"
  warning line, and the side-only resize grips (top, bottom and corners inert).
- **The no-chat fallback since the chat clock landed**: with `chatAccess` turned
  off (`ppd persistent-timers chatAccess`), no chat line, catch-up from the game
  clock only, and the warning when the clock is hidden.
- Things inferred from PrettyUI 1.3.0's source rather than its docs (the
  `dockResize` handles, `panel.dock.scroll`, `Window.titleDrag`); a PrettyUI
  update could change them. They are declared, marked internal, in
  `types/local.d.lua`.
