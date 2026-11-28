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
  button (restart once the timer is done, which also stops its alarm; on a row
  240 px wide or more, such as the default overlay's, restart is a button of its
  own beside it, and pause is greyed out once the timer is done), and while
  its alarm keeps playing the game's speaker icon just left of it (Stop sound:
  silences it without restarting; the countdown moves left if it must, to clear
  it), and an action-menu button that opens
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
  sharing the width evenly and filled left to right along each line, then the
  next (once the columns are full, adding a timer never moves the others),
  never more columns than timers; fewer show while the overlay is too narrow for them, as a column
  is never under 160 px, or 110 px compact) and **Cards** (side by side, name over countdown, with the
  pause / restart button beside the name and the menu button below it, with the
  speaker button left of the menu button while its alarm keeps playing (the card
  keeps its width: a repeating timer's long countdown is cut meanwhile); each as
  wide as its name needs, 110 to 220 px, and never wider than the overlay; they wrap onto new lines, so the overlay's
  width sets how many fit per line). **Compact** makes either
  smaller, without buttons: shorter list rows (name, countdown at the right), or
  small card pills with just the name over the progress fill, each as wide as
  its name needs (up to 140 px; longer names are cut), as many per line as fit. Hover one for the details
  (name, time left, and while it runs when it ends, such as "ends 14:32 UTC", once
  the time is known), click it for the action menu, which then also has Pause / Resume
  (while its alarm keeps playing, the click also stops it, as its tooltip says; the
  game's speaker icon shows meanwhile, in the middle of a pill instead of its name,
  or just left of a row's countdown).
- **Add / edit window.** Name (optional; a blank name shows the duration, like
  "1h 30m"), the time as HH : MM : SS (a blank field is 0, showing its HH, MM or SS placeholder; minutes and
  seconds over 59 carry over, and the most is 999:59:59), "Repeat" (not for a
  logout or XP timer: it starts again as soon as it finishes, after its alarm
  and popup, keeping its rhythm across logouts; ticked, it greys out Pulse and the
  buff bar, which a repeating timer never uses), "Popup when
  finished", "Pulse when finished", "Show in buff bar" (Buff or Debuff shows next
  to it while ticked), an alarm sound
  (previewed when you pick it): the game's own sound effects and voice lines
  (sound effects, then "Voice: ..." lines; type in the box to filter), "Repeat
  sound until dismissed" (the alarm again every 5 seconds once finished, until you restart,
  pause, edit or delete the timer, click its speaker button (or, compact, the
  timer), close its popup, or click the speaker after the plugin window's title; a
  logout or XP timer also stops it by starting over; not kept past logout), and the
  bar's colours while running and once finished (each a colour picker; Default
  puts both back to the defaults, which follow the plugin window's). Editing
  keeps the time already elapsed, as Alt1 did, and a running timer whose new
  length is already used up finishes there and then (alarm and popup as
  usual); a finished timer stays finished, unless the edit turns Repeat on,
  which starts it.
- **Finishing.** The alarm plays, the row turns amber (or the timer's own
  finished colour, or the plugin window's default) until restarted (with "Pulse when finished", its bar slowly
  brightens and dims, once every 2 seconds; a bright colour dims a little
  instead; all pulsing timers keep in step), with "Show in buff bar" a timer
  icon labelled DONE shows in the game's buff or debuff bar (its name in the
  tooltip; a buff's border is the finished colour, a debuff's always red; the
  label's font follows the buff icon size; with "Pulse when finished" a faint
  wash of the finished colour behind the icon pulses with the bar) until
  restarted, and with
  "Popup when finished" a popup shows the timer's name (names collect if
  several finish; a repeating timer keeps one line however many rounds end
  while it's up, and restarting or editing a timer takes its line off). It starts at the top centre of the game screen; drag its
  title bar to move it while the game's interface is unlocked (the spot is
  saved). It closes after 5 seconds by default
  (set in the plugin window; 0 keeps it until closed), not counting while the
  pointer is over it, or with its X.
- **Ribbon icon.** Opens the plugin window: add a timer, a logout timer or an XP timer, show/hide the overlay
  or its header or border (off, a faint border still shows while the interface is
  unlocked or Alt is held over the overlay), set its height by hand, pick its layout (and Compact) and the list's max columns, set its background
  opacity (60% by default), fit its width to the timers ("Auto-fit width": every card
  on one line, or over the fewest lines that fit the screen; a list, one column per
  timer up to Max columns, each wide enough for the longest name in full; with the
  overlay shown), reset its position and size, and under "Popup alerts" set how
  long popups stay, show a test popup, or reset the popup's position. Under
  "Default timer colours", set the running and finished colours of timers
  without their own (applied as a pick is accepted; Reset puts back the blue
  and amber).
- **Logout timer.** "Add logout timer" (in the plugin window, under the caret button beside
  "Add timer") adds a timer that starts
  over whenever you click, press a key, or move the mouse over the game, and
  finishes a minute before the game logs you out for being idle (the game's idle
  logout is 5 to 15 minutes, read from the game, so the timer is 4 to 14; 4 if it
  can't be read). It opens in the add window, filled in, so you can pick how it
  tells you (alarm, popup, ...); "Add timer" adds it. It starts over at login, since logging
  in resets the game's idle timer. The game doesn't log you out in combat, so it may
  go off while you're still fighting.
- **XP timer.** "Add XP timer" (below "Add logout timer") adds a timer that
  starts over whenever you gain XP in any skill, so it goes off once you've gone
  its length (2 minutes to start with) without any: AFK skilling that stopped, say.
  It opens in the add window like the logout timer, and starts over at login too.
- **Saving.** Timers are saved on every change, when one finishes, and on
  shutdown (logging out included): a running timer by the time it ends, a paused
  one by what's left, with the time of the save, all in one write. Timers keep
  running while you are logged out: at login, what's left of a running timer is
  its end less now, and any that finished meanwhile alarm then (until the plugin
  knows the time, running timers show WAITING). Never early. The time comes from:
  - **Your PC's clock**, at once and to the second, with no permission or setting.
    The plugin sandbox has no `os.time`, but Lua 5.4's `math.randomseed()`, called
    with no arguments, reseeds Lua's random numbers from the C clock (`time(NULL)`)
    and returns that seed, the Unix time. This is how the reference Lua works
    (lmathlib.c, the same since Lua 5.4.0), but the Lua manual promises only "a weak
    attempt for randomness", not the time, and Lua 5.5 hashes it. So the plugin
    reads it once at load, only under Lua 5.4 (the client runs 5.4.8), and uses it
    only if it's a plausible time (`os.time()` comes first, should the client ever
    offer it: no reseed, and it would survive Lua 5.5): no more than 2 minutes
    behind the game clock, or ahead of it when the clock is current, or before
    the last save, and no more than a year after it; otherwise the sources below
    (a save from a PC clock that was ahead, since corrected: the game clock's next
    minute change, and timers err late once). If the game clock isn't sent yet at
    load, the read waits for it, up to a second. The `_VERSION`
    check is what guards against Lua 5.5; the value checks are a backstop. Seen in the client (Nov
    2026): it matched a chat line's timestamp to the second. Side effects: it
    reseeds `math.random` once per load (randomness unchanged; only a plugin
    replaying a fixed seed would notice), and it's only as right as the PC's clock,
    like the chat timestamp (only the time between a save and the next load
    matters, so a steady error does nothing; a clock changed while logged out moves
    timers by as much).
  - **Chat access** (permission `chatAccess`): **dormant, not offered.** plugin.json
    doesn't ask for it, so the Plugin Hub doesn't show it; the code stays as a
    fallback in case the PC's clock can't be used in production (a Lua 5.5 client,
    a changed sandbox, moderation refusing it), and src/time/chat_clock.lua
    says how to bring it back. Offered, it's exact: at login, when a timer was
    running and the PC's clock couldn't be used, the plugin adds one line to your
    chat (seen only by you), reads the time from it, and turns it into a summary
    such as "Away 10m 15s: 2 timers counted down, 1 finished." Allowed while
    timers still wait for the time, the line goes out then.
  - **The game clock** (Settings > Interfaces > Game Clock), shown: at once, up
    to a minute late; the timers that waited catch up on that minute when it next
    changes (timers started or restarted meanwhile don't, and until then their end
    times, saved or in tooltips, are the latest they can be). While it's hidden the game doesn't update its time, and a
    reading from before the last save shows it's hidden. A reading in the save's
    own minute can't tell, so timers wait for the next minute (up to a minute,
    unless chat gives the time first).
  - **None of these**: the overlay says "Time unknown: show the game clock" (with
    chat access offered: "Time unknown: show clock / allow chat") and running
    timers wait until the clock is shown. If the clock stops changing for over 75
    seconds of play (and neither the PC's clock nor chat access gives the time),
    the overlay shows a warning line: at the next login, timers will wait until
    it's shown.

## Permissions

None. plugin.json asks for no permissions.

- **`chatAccess`: dormant, not requested** (Nov 2026; see "Chat access" above).
  Should it come back (src/time/chat_clock.lua says how), as an optional
  permission it would be used only at login when the PC's clock can't be used
  (or when allowed later, while timers wait for the time): the plugin adds one
  local chat line (never sent anywhere), reads its timestamp, and rewrites it
  into the catch-up summary. It reads no other chat. Chat lines can't be
  removed, so the line stays in your chat. The mod.io description would then
  have to state this.

## Layout

No build step. A plugin is a folder the beta client reads:

```
persistent-timers/
  plugin.json            # manifest: name, version, contact, ribbon icon, PrettyUI dependency
  main.lua               # entry: wiring, the timers' actions, Event.Logic loop, PluginShutdown
  src/
    timers.lua           # pure model: tick/pause/restart, edit rules, formatting, parsing
    settings.lua         # pure: the settings' defaults and what's valid
    settings_actions.lua # the actions that change the settings
    store.lua            # PersistentDB: timer list + settings
    dev.lua              # tells a dev plugin from a published one
    time/                # the wall-clock time:
      clock.lua          #   pure tracking: the time, once known
      sync.lua           #   reads it from the sources below (and the game clock) into clock.lua
      system_clock.lua   #   the time at load from the PC's clock (Lua's math.randomseed())
      chat_clock.lua     #   exact time at login from a chat line (chatAccess; dormant)
    triggers/            # what restarts timers:
      activity.lua       #   player activity (keys, clicks, mouse) and the idle logout length
      xp.lua             #   XP gains (Event.SkillTransmit), for the XP timer
    sound/
      controller.lua     # alarm-sound lookup, audio.Play, previews, repeating alarms
      list.lua           # the alarm sounds offered, and the fallbacks (data only)
    ui/
      overlay/           # the always-visible PrettyUI Panel of timers:
        overlay.lua      #   building it, dragging, resizing, refreshing
        cells.lua        #   one timer's cell: built, placed, kept up to date
        components.lua   #   the native parts and labels both build with
        layout.lua       #   its layouts, how cells fit a width, and "Auto-fit width"
        notices.lua      #   the notice line (the time unknown, the game clock hidden)
        menus.lua        #   a timer's action menu, and the layout menu
      editor.lua         # PrettyUI add/edit Window
      plugin_window.lua  # the plugin window, from the ribbon icon (ContentLayerReady -> SimpleView)
      popup.lua          # movable "timer finished" popup (PrettyUI Window)
      buff_bar.lua       # finished timers in the game's buff/debuff bars (PrettyUI BuffBar)
      colour.lua         # bar colours and the finished-timer pulse (pure)
      interface.lua      # whether a game interface is still loaded
      textfit.lua        # cut labels to a pixel width with "..."
      info_icon.lua      # the game's info icon after a control, carrying its tooltip
  spec/*_spec.lua        # offline tests of the pure modules (timers, settings and colours; the clock)
  spec/ui_smoke.lua      # headless run of main.lua against a mocked client + PrettyUI:
  spec/smoke/            #   the mock (mock.lua) and the checks, one file per area
  types/                 # editor-only type stubs (vendored, MIT) + local.d.lua additions
  tools/sound_names.py   # lists the game's sound names and numbers from the local cache
  tools/launch-beta.cmd  # starts the beta client through the Jagex Launcher
```

The split follows [Chore Tracker](https://github.com/UberMouse/rsplugins): a
pure core (`timers.lua`, `settings.lua`, `time/clock.lua`, `ui/colour.lua`) with
no API calls, tested on plain Lua, and a thin shell of client-facing modules.
Every state change goes through an action: the timers' in `main.lua`, the
settings' in `src/settings_actions.lua`.

### Run it in-game
No separate download: the plugin beta is the normal client started with the
beta config (official guide: <https://developer.runescape.com/rs/tutorial/1helloworld.html>).
Fully close the game and the Jagex Launcher, then open the launcher link
`jagex:launch=runescape,args=[configURI=rs-launch://www.runescape.com/jav_config_beta.ws]`.
Use literal `[` `]`: the launcher does not decode `%5B`/`%5D`, and with them it
silently starts the live game. On Windows, run `tools/launch-beta.cmd` (it first checks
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

- **Type stubs:** `types/rs3/` (the RS3 API, from
  [Scyllasis/rs3-plugin-lua](https://github.com/Scyllasis/rs3-plugin-lua), MIT) and
  `types/prettyui/` (PrettyUI's official LuaLS definitions, 1.4.0, BSD-3-Clause),
  wired up by `.luarc.json` for the
  [Lua Language Server](https://github.com/LuaLS/vscode-lua). What they lack, and
  the PrettyUI internals used here, are declared in `types/local.d.lua`.
- **PrettyUI:** source at [PrettyRS/prettyui](https://github.com/PrettyRS/prettyui)
  (BSD-3-Clause), docs at <https://prettyui.j3.gg/>.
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
  default to None, as in Alt1. Add more by name to `SOUNDS` in `src/sound/list.lua`.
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
  sandbox has no `os` library, so the time is known from the PC's clock through
  Lua's `math.randomseed()` (above), else a chat line's timestamp (with
  `chatAccess`, dormant) or the game's `var.VarPlayer.CLOCK_TIME_DATE_MINUTES`
  (whole minutes, only while the game clock is shown; `src/time/clock.lua` pins the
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
Jagex's data, so keep the CSV out of the repo. `src/sound/list.lua` lists game sounds
by **name** and looks the number up in `id.Sound` when playing, so renumbering in
a game update can't make it play the wrong sound; a name the client doesn't know
plays the fallback sound instead (see Audio above). Use the list to find names (voice lines are named after what is
said).

## Known unverified seams (needs the client to confirm)
Seen working in the beta client: the overlay (rows, buttons, action menu, Alt-drag,
resizing, tooltips), the list and cards layouts and their compact versions, the add/edit window, the game-sound alarms
(looked up by name) and the missing-sound fallback, finish popups, timers' own
bar colours and their in-step pulse (not yet the plugin window's default
colours), buff bar entries (font per icon size,
background pulse, removal on restart or delete, switching interface mode and
hopping worlds with one showing, logging out with one showing:
see src/ui/buff_bar.lua on the crash that guards against), catch-up
for time logged out from the game clock (with the clock shown) and from chat
timestamps (also with chat timestamps hidden), repeating timers (Repeat, and
turning it on for a finished one), "Repeat sound until dismissed" with its ways
to stop (the speaker buttons on rows and cards, the compact marker and click, the
popup's X, the plugin window's speaker),
and wide rows' own Restart button. Not yet confirmed:
- **Loading screens.** Timers count down per `Event.Logic` tick. If ticks pause
  during loading screens, the time lost is only corrected by the game clock's next
  minute change, which needs the clock shown; with only chat access, nothing
  corrects it mid-session. Probably seconds at most.
- **Latest layout tweaks**: the tighter row padding and the "game clock hidden"
  warning line.
- **PrettyUI 1.4.0** (tagged 24 Nov 2026, in review; the client has 1.3.3). From its
  source: on the world map it hides every top-level component it built, the panel and
  our drag layer and the thin bar's X included (all made through PrettyUI), and the
  overlay also hides those two with the panel. Its titles and text now wrap, which
  may change the plugin window's and the edit window's layout. Windows now snap to
  screen edges and other windows when dragged (the editor and the finish popup).
  None of it seen in the client yet.
- **Classic UI mode**: PrettyUI 1.3.2+ ignores the game's interface lock there, and
  1.4.0 locks its components there unless its own "Unlock PrettyUI in classic UI
  mode" setting is on (Alt-drag and resizing included). The overlay's header drag,
  thin bar and resize edges follow the game's lock in either mode. Not tested.
- **The logout timer** as a whole (what it sees of your activity was checked in
  the client with a probe; see src/triggers/activity.lua).
- **The XP timer** beyond its restart (gaining XP resets it in the client): whether
  Event.SkillTransmit fires for every skill at login (src/triggers/xp.lua).
- **End times** in compact tooltips ("ends 14:32 UTC"): only run headless so far
  (spec/ui_smoke.lua).
- **Chat access allowed in the Plugin Hub mid-session** (dormant: only should it
  be offered again; while timers wait for the time): whether the client grants it
  without a reload. Granted from a dev
  plugin's "Chat access" checkbox (Dev section) instead, the line goes out and
  the timers settle (seen in the client, Nov 2026).
- **The no-chat fallback since the chat clock landed**: with "Use PC clock" and
  "Chat access" both unticked (the latter revokes `chatAccess` with `ppd`), no
  chat line, catch-up from the game clock only, and the warning when the clock is
  hidden.
- Things inferred from PrettyUI's source (1.3.x; each also found in 1.4.0) rather than its docs (the
  `dockResize` handles, `panel.dock.scroll` (with its `scrollbarVisible` and the
  `_onScrollWheel` handler wheel turns are forwarded to), `panel.dock.container` and
  the frame sprites (`panel.dock.top` ... `bottomRight`, hidden with the border),
  `panel.dockDragLayer` (Alt over the overlay shows the hidden border),
  `panel.dockBounds`, `Window.titleDrag`, the combo box's
  `dropdown._onEntryClick`, `_Filter`, `_Open`, `_Close` and
  `dropdown._RebuildRows`, and a BuffBar entry's background through
  `handle._bar.entriesByID[handle._id]`, as PrettyUI's own handle methods find it);
  a PrettyUI update could change them. They are declared, marked internal, in
  `types/local.d.lua` (except the BuffBar entry, read through checks in
  src/ui/buff_bar.lua: without it the buff bar entry doesn't pulse).
