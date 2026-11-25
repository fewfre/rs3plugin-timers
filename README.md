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
  progress bar, the name, the countdown in the middle ("47h 59:59", or days and hours
  such as "3d 1h" above 48 hours; or PAUSED / DONE), a pause/resume
  button (restart once the timer is done), and an action-menu button that opens
  Restart, Edit and Delete (delete asks first), plus up and down arrows to reorder
  when there is more than one timer (the menu stays open under the moved
  timer). A click elsewhere on the overlay closes it. Like the game's own
  interfaces, it follows the game's interface lock: while unlocked, drag its
  header to move it, and drag its left or right edge to make it wider or
  narrower; while locked, it can't be resized or dragged by its header.
  Alt-drag (PrettyUI's) moves it either way. With
  the header hidden, unlocking shows a thin brown bar inside its top edge, with
  a border under it, as the game's own interfaces do, to drag it by; the
  game's little X over its top-right corner hides the overlay, like the header's hide
  button. The header
  stays in place while the timers under it scroll (the mouse wheel works
  anywhere over them). The overlay grows to fit its timers (also while you drag its width), up to the height of
  the game window, then scrolls; or, with "Manual overlay height" in the
  plugin window, drag its top or bottom edge to set the height. Position, width
  and that height are saved. **+** adds a timer; the eye button hides the overlay; the layout button
  (a list or grid icon, its tooltip describing each layout) opens a menu of the
  layouts and the Compact checkbox. The header (title and those buttons) can be hidden from the plugin
  window. The overlay is at least 180 px wide, and up to the width of the screen.
- **Overlay layouts** (plugin window, or the header's layout button): **List**
  (the rows above, in up to 10 side-by-side columns (Max columns, in the plugin window; 10 by default, so more show as the overlay widens),
  sharing the width evenly and filled down each column (the first ones may be a
  timer longer: 4 timers in 3 columns are 2, 1 and 1), never more columns than
  timers; fewer show while the overlay is too narrow for them, as a column
  is never under 160 px, or 110 px compact) and **Cards** (side by side, name over countdown, with the
  pause / restart button beside the name and the menu button below it; each as
  wide as its name needs, 110 to 220 px, and never wider than the overlay; they wrap onto new lines, so the overlay's
  width sets how many fit per line). **Compact** makes either
  smaller, without buttons: shorter list rows (name, countdown at the right), or
  small card pills with just the name over the progress fill, each as wide as
  its name needs (up to 140 px; longer names are cut), as many per line as fit. Hover one for the details,
  click it for the action menu, which then also has Pause / Resume.
- **Add / edit window.** Name (optional; a blank name shows the duration, like
  "1h 30m"), hours and minutes (a blank field is 0; the 0 shows as a placeholder), "Popup when
  finished", "Pulse when finished", and an alarm sound
  (previewed when you pick it): the game's own sound effects and voice lines
  (sound effects, then "Voice: ..." lines; type in the box to filter). Editing keeps the time already elapsed, and
  restarts a timer that has finished or whose new length is already used up,
  as Alt1 did.
- **Finishing.** The alarm plays, the row turns amber until restarted (with
  "Pulse when finished", its bar slowly brightens and dims, once every 2
  seconds), and with
  "Popup when finished" a popup shows the timer's name (names collect if
  several finish). It starts at the top centre of the game screen; drag its
  title bar to move it while the game's interface is unlocked (the spot is
  saved). It closes after 5 seconds by default
  (set in the plugin window; 0 keeps it until closed), not counting while the
  pointer is over it, or with its X.
- **Ribbon icon.** Opens the plugin window: add a timer, show/hide the overlay
  or its header or border (off, a faint border still shows while the interface is
  unlocked or Alt is held over the overlay), set its height by hand, pick its layout (and Compact) and the list's max columns, set its background
  opacity (60% by default), fit its width to the timers ("Auto-fit width": every card
  on one line, or over the fewest lines that fit the screen; a list, one column per
  timer up to Max columns, each wide enough for the longest name in full; with the
  overlay shown), reset its position and size, and under "Popup alerts" set how
  long popups stay, show a test popup, or reset the popup's position.
- **Saving.** Timers are saved on every change, when one finishes, and on
  shutdown (logging out included): a running timer by the time it ends, a paused
  one by what's left, with the time of the save, all in one write. Timers keep
  running while you are logged out: at login, running timers show WAITING until
  the plugin knows the time, then what's left is their end less now, and any
  that finished meanwhile alarm then. Never early. The time comes from:
  - **Chat access** (optional permission `chatAccess`): exact. At login, when a
    timer was running, the plugin adds one line to your chat (seen only by you),
    reads the time from it, and turns it into a summary such as "Away 10m 15s:
    2 timers counted down, 1 finished."
  - **The game clock** (Settings > Interfaces > Game Clock), shown: at once, up
    to a minute late. While it's hidden the game doesn't update its time, and a
    reading from before the last save shows it's hidden. A reading in the save's
    own minute can't tell, so timers wait for the next minute (up to a minute,
    unless chat gives the time first).
  - **Neither**: the overlay says "Time unknown: show the game clock" and running
    timers wait until it's shown. If the clock stops changing for over 75
    seconds of play (and chat access isn't allowed), the overlay shows a warning
    line: at the next login, timers will wait until it's shown.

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
    clock.lua          # pure wall-clock tracking: the time, once known
    store.lua          # PersistentDB: timer list + overlay settings
    sound.lua          # alarm-sound lookup + audio.Play
    sound_list.lua     # the alarm sounds offered, and the fallbacks (data only)
    overlay.lua        # always-visible PrettyUI Panel of timer rows
    editor.lua         # PrettyUI add/edit Window
    ribbon.lua         # ribbon window (Event.ContentLayerReady -> SimpleView)
    popup.lua          # movable "timer finished" popup (PrettyUI Window)
    chat_clock.lua     # exact time at login from a chat line (chatAccess)
    dev.lua            # tells a dev plugin from a published one
    textfit.lua        # cut labels to a pixel width with "..."
    info_icon.lua      # the game's info icon after a control, carrying its tooltip
  spec/*_spec.lua     # offline tests of src/timers.lua and src/clock.lua
  spec/ui_smoke.lua    # headless run of main.lua against a mocked client + PrettyUI
  types/               # editor-only type stubs (vendored, MIT) + local.d.lua additions
  tools/sound_names.py # lists the game's sound names and numbers from the local cache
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
  The OS notification is now an in-game popup (a movable PrettyUI window) listing
  the timers that finished.
- **Changed:** Alt1 reordered timers by dragging; here, use the arrows in a
  timer's action menu.
- **Changed:** Alt1's grid/list toggle became two overlay layouts: list (rows,
  in up to ten columns) and cards (wrapping, like a grid), each
  with a compact version without buttons.
- **Audio:** Alt1's preset sounds (Reception Bell, Notification 1-3, ...) are
  not included: the alarms are the game's own sounds and voice lines, played by
  name (below), so the plugin bundles no sound files. Jagex's plugin guidelines
  put "custom resources like images or sounds" under extra review. New timers
  default to None, as in Alt1. Add more by name to `SOUNDS` in `src/sound_list.lua`.
  A timer whose alarm is gone (dropped from that list, or a name the game no
  longer has) plays the first of `FALLBACK_SOUNDS` (same file) the game still has
  (Achievement, Info popup, Gem challenge win) instead, and its editor shows
  "Missing: ..." selected, with a note, until another is picked. The popup is
  silent, unlike Alt1's OS notification: a timer that should make a sound has
  its own alarm. Alarms follow the game's Sound effects and Voice over sliders,
  or, with "Use master volume" in the plugin window, play on the
  master channel past them (louder than those channels even at 100%). There is
  no volume slider: the client doesn't scale game sounds by volume.
- **Model:** Alt1 stored `{start,length,paused}` as wall-clock ms. The plugin
  sandbox has no `os` library, so the time is only known from a chat line's
  timestamp (with `chatAccess`) or the game's `var.VarPlayer.CLOCK_TIME_DATE_MINUTES`
  (whole minutes, only while the game clock is shown; `src/clock.lua` pins the
  seconds at the next minute change). A running timer is stored by its end time;
  in a session `remaining` counts down per logic tick (Event.Logic keeps real
  time). Either way timers err towards finishing late, never early.

## Game sound IDs

`audio.Play` takes a built-in sound number. The API can't list them: every
namespace of the `id` global (`id.Sound`, `id.Music`, ...) is a table holding only
`FromID` and `assetTypeID`, and names such as `id.Sound.ARCH_INFO_POPUP` resolve
only when looked up. The docs and wikis don't list RS3 sound numbers either (the
Old School wiki's list doesn't match RS3).

The names are in the client's local cache:
- `C:\ProgramData\Jagex\RuneScape-BETA\js5-67.jcache` (the beta client's cache;
  the live client's wasn't checked) is SQLite: table `cache (KEY, DATA, VERSION, CRC)`. Its
  keys look like `assetTypeID`s: entry **64** is `id.Sound`'s name table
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
- Voice lines are sounds too, named after what is said (`..._HURRY_UP_1`).

`python -I tools/sound_names.py out.csv` writes the list as `id,name`. It is
Jagex's data, so keep the CSV out of the repo. `src/sound_list.lua` lists game sounds
by **name** and looks the number up in `id.Sound` when playing, so renumbering in
a game update can't make it play the wrong sound; a name the client doesn't know
plays the fallback sound instead (see Audio above). Use the list to find names (voice lines are named after what is
said).

## Known unverified seams (needs the client to confirm)
Seen working in the beta client: the overlay (rows, buttons, action menu, Alt-drag,
resizing, tooltips), the list and cards layouts and their compact versions, the add/edit window, the game-sound alarms
(looked up by name) and the missing-sound fallback, finish popups, catch-up
for time logged out from the game clock (with the clock shown) and from chat
timestamps (also with chat timestamps hidden). Not yet confirmed:
- **Loading screens.** Timers count down per `Event.Logic` tick. If ticks pause
  during loading screens, the time lost is only corrected by the game clock's next
  minute change, which needs the clock shown; with only chat access, nothing
  corrects it mid-session. Probably seconds at most.
- **Latest layout tweaks**: the tighter row padding and the "game clock hidden"
  warning line.
- **PrettyUI 1.4.0 on the world map**: it hides its components there. The overlay's
  drag layer and the thin bar's X (ours, not PrettyUI's) hide when the panel's root
  or its parent is hidden; how 1.4.0 hides them is unknown until it's out.
- **The no-chat fallback since the chat clock landed**: with `chatAccess` turned
  off (`ppd persistent-timers chatAccess`), no chat line, catch-up from the game
  clock only, and the warning when the clock is hidden.
- Things inferred from PrettyUI 1.3.0's source rather than its docs (the
  `dockResize` handles, `panel.dock.scroll` (with its `scrollbarVisible` and the
  `_onScrollWheel` handler wheel turns are forwarded to), `panel.dock.container` and
  the frame sprites (`panel.dock.top` ... `bottomRight`, hidden with the border),
  `panel.dockDragLayer` (Alt over the overlay shows the hidden border),
  `panel.dockBounds`, `Window.titleDrag`, the combo box's
  `dropdown._onEntryClick`, `_Filter`, `_Open`, `_Close` and
  `dropdown._RebuildRows`); a PrettyUI
  update could change them. They are declared, marked internal, in
  `types/local.d.lua`.
