# Persistent Timers — RuneScape 3 plugin

A port of [fewfre/Alt1Timers](https://github.com/fewfre/Alt1Timers) (a Svelte/TS
web app for the Alt1 Toolkit) to the **official RuneScape 3 Lua plugin API**
(<https://developer.runescape.com/rs/>), with its UI built on
[PrettyUI](https://prettyui.j3.gg/) so it looks native.

**Requires PrettyUI** (Plugin Hub / mod.io id `6398181`), a UI library plugin.
`plugin.json` declares it as a required dependency, so the client loads it first.

## Using it

### The overlay

A semi-transparent panel listing your timers. Each row has a progress bar, the
name, the countdown ("47h 59:59"; above 48 hours, days and hours such as "3d 1h";
or PAUSED / DONE) and its buttons:

- **Pause / resume**, which becomes restart once the timer is done (restarting also
  stops its alarm). On rows 240 px wide or more, such as the default overlay's,
  restart has a button of its own and pause greys out once the timer is done.
- **The game's speaker icon**, while the timer's alarm keeps playing: it stops the
  sound without restarting.
- **The action menu**: Restart, Edit, Delete (it asks first), and with more than
  one timer, arrows to reorder: up and down while the overlay shows one timer
  per line, else left and right (the menu stays open under the moved timer). A
  click elsewhere on the overlay closes it.

The header holds **+** (add a timer), the eye (hide the overlay) and the layout
button, which opens a menu of the layouts and Compact. The plugin window can hide
the header.

Like the game's own interfaces, the overlay follows the interface lock: while
unlocked, drag its header to move it and its left or right edge to resize it.
Alt-drag (PrettyUI's) moves it either way. With the header hidden, unlocking shows
a thin brown bar inside its top edge to drag it by, with the game's X to hide it.

It grows with its timers up to the game window's height, then scrolls under the
header (the mouse wheel works anywhere over the timers). With "Manual overlay
height" in the plugin window, drag its top or bottom edge to set the height
instead. It's 180 px wide at least, and at most the screen's width. Its position,
width and height are saved.

### Layouts

Picked in the plugin window or from the header's layout button.

- **List**: rows, in side-by-side columns sharing the width (up to Max columns in
  the plugin window, 10 by default). Timers fill each line left to right, then the
  next, so once the columns are full, adding a timer never moves the others. There
  are never more columns than timers, and fewer while the overlay is too narrow
  (a column is at least 160 px, 110 px compact).
- **Cards**: name over countdown, with pause / restart beside the name and the
  menu button below it (and the speaker left of it while the alarm repeats). Each
  card is as wide as its name needs, 110 to 220 px and never wider than the
  overlay, and they wrap onto new lines.
- **Compact**, for either layout: smaller and without buttons. List rows show the
  name and countdown; cards become pills with the name over the progress fill (up
  to 140 px; longer names are cut). Hover a timer for its details (name, time left
  and, while it runs and once the time is known, when it ends: "ends 14:32 UTC");
  click it for the action menu, which then also has Pause / Resume. While its alarm
  repeats, the speaker icon shows (in place of a pill's name, or left of a row's
  countdown) and the click also stops the sound.

### Adding and editing timers

- **Name**: optional; a blank name shows the duration, like "1h 30m".
- **Time** as HH : MM : SS: a blank field is 0, minutes and seconds over 59 carry
  over, and the most is 999:59:59.
- **Repeat**: the timer starts again as soon as it finishes (after its alarm and
  popup), keeping its rhythm across logouts. Not for logout or XP timers. It greys
  out Pulse and the buff bar, which a repeating timer never uses.
- **Popup when finished**, **Pulse when finished**, **Show in buff bar** (Buff or
  Debuff).
- **Alarm**: the game's own sound effects, then its "Voice: ..." lines. Type in
  the box to filter; a sound plays when picked.
- **Repeat sound until dismissed**: the alarm plays again every 5 seconds once the
  timer finishes, until you restart, pause, edit or delete it, click its speaker
  button (in compact, the timer), close its popup, or click the speaker after the
  plugin window's title. Logout and XP timers also stop it by starting over. It
  doesn't carry over a logout.
- **Bar colours**, running and finished: colour pickers. Default puts both back
  to the plugin window's defaults.

Saving a logout or XP timer starts it over (a paused one stays paused). Editing
any other keeps the time already elapsed, as Alt1 did. A running timer whose new length is already used up
finishes at once (alarm and popup as usual); a finished timer stays finished,
unless the edit turns Repeat on, which starts it.

### When a timer finishes

- Its alarm plays.
- Its bar turns amber (or its own finished colour, or the plugin window's default)
  until restarted. With Pulse, the bar brightens and dims once every 2 seconds (a
  bright colour dims a little instead), every pulsing timer in step.
- With **Show in buff bar**, a timer icon labelled DONE shows in the game's buff or
  debuff bar until restarted, with the timer's name in its tooltip. A buff's border
  is the finished colour, a debuff's always red. The label's font follows the
  game's buff icon size, and with Pulse a faint wash of the finished colour pulses
  behind the icon.
- With **Popup when finished**, a popup lists the timer's name. Names collect as
  more finish; a repeating timer keeps one line however many rounds end, and
  restarting or editing a timer takes its line off. It shows at the top centre of
  the game screen; while the interface is unlocked, drag its title bar to move it
  (the spot is saved). It closes with its X, or after 5 seconds (set in the plugin
  window; 0 keeps it until closed), not counting while the pointer is over it.

### The plugin window

The ribbon icon opens it:

- **Add timer**, and under the caret button beside it, **Add logout timer** and
  **Add XP timer**.
- **Overlay**: show or hide the overlay, its header and its border (with the border
  off, a faint one still shows while the interface is unlocked or Alt is held over
  the overlay); set its height by hand; pick its layout, Compact and the list's Max
  columns; set its background opacity (60% by default); "Auto-fit width"; and reset
  its position and size. Auto-fit width, with the overlay shown, fits every card on
  one line (or the fewest lines that fit the screen), or gives a list one column
  per timer, up to Max columns, each wide enough for the longest name.
- **Audio**: how alarms play. **Game volume** (the default), as the game's own
  sound effects; **Full volume**, at the game's master volume; or **Custom volume**,
  at the volume its slider sets. Picking one, or letting go of the slider, plays a
  preview.
- **Popup alerts**: how long popups stay, a test popup, and resetting the popup's
  position.
- **Default timer colours**: the running and finished colours of timers without
  their own, applied when a pick is accepted. Reset puts back the blue and amber.

### Logout and XP timers

- **Logout timer**: starts over whenever you click, press a key or move the mouse
  over the game, and finishes a minute before the game logs you out for being idle.
  The idle logout is 5 to 15 minutes, read from the game, so the timer is 4 to 14
  (4 if it can't be read). It starts over at login, which resets the game's idle
  timer. The game doesn't log you out in combat, so it may go off while you're
  still fighting.
- **XP timer**: starts over whenever you gain XP, so it goes off once you've gone
  its length (30 seconds to start with) without any: AFK skilling that stopped, say.
  Its Skill list (in the add or edit window, each skill with its icon) picks the
  skill that counts, or Any skill, so combat XP doesn't keep a "fletching stopped"
  timer going.

Both open in the add window, filled in, so you can pick how they tell you, and
both start over at login.

### Saving, and time spent logged out

Timers are saved, in one write with the time of the save, on every change, when
one finishes, and at shutdown (logging out included): a running timer by when it
ends, a paused one by what's left. They keep running while you're logged out: at
login, each running timer has its end less now left, and any that finished
meanwhile alarm then. Until the plugin knows the time, running timers show WAITING.
They never finish early. The time comes from:

- **Your PC's clock**: at once and to the second, with no permission or setting.
   The plugin sandbox has no `os.time`, but Lua 5.4's `math.randomseed()`, called
   with no arguments, reseeds Lua's random numbers from the C clock and returns the
  Unix time. The plugin reads it once per load, only under Lua 5.4 (the client
  runs 5.4.8), and only trusts a plausible time: no more than 2 minutes off a shown
  game clock, not before the last save, and less than a year after it. In the
  client it matched a chat line's timestamp to the second (Nov 2026). Its sources,
  limits and side effects are in `src/time/system_clock.lua`'s header.
- **The game clock** (Settings > Interfaces > Game Clock), while shown: at once,
  up to a minute late. Timers that waited catch up on that minute when it next
  changes; until then, their end times (saved, and in tooltips) err late. While
  the clock is hidden the game doesn't update its time: a reading from before the
  last save shows it's hidden, and one in the save's own minute can't tell, so
  timers wait for the next minute change.
- **A chat line** (permission `chatAccess`): **dormant.** `plugin.json` doesn't
  request it, so the Plugin Hub doesn't offer it. The code stays as a fallback
  should the PC's clock become unusable (a Lua 5.5 client, a changed sandbox,
  moderation), and `src/time/chat_clock.lua` says how to bring it back. Offered,
  it's exact: at login, with a timer running and no PC clock, the plugin adds one
  line to your chat (seen only by you), reads the time from it, and rewrites it as
  a summary such as "Away 10m 15s: 2 timers counted down, 1 finished."

With none of these, the overlay says "Time unknown: show the game clock" and
running timers wait until it's shown. If the clock stops changing for over 75
seconds of play (with no other source), the overlay warns that timers will wait at
the next login until it's shown.

## Permissions

None: `plugin.json` asks for no permissions.

`chatAccess` is dormant (see the chat line above). Should it come back, as an
optional permission, it would be used only at login when the PC's clock can't be,
or once allowed later while timers wait for the time. The plugin adds one local
chat line (never sent anywhere), reads its timestamp, and rewrites it into the
summary. It reads no other chat. Chat lines can't be removed, so the line stays in
your chat. The mod.io description would then have to say so.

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
    dev.lua              # dev plugins: detection, console logging, Crash client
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
      overlay/             # the always-visible PrettyUI Panel of timers:
        overlay.lua        #   building it, dragging, resizing, refreshing
        cells.lua          #   one timer's cell: built, placed, kept up to date
        components.lua     #   the native parts and labels both build with
        layout.lua         #   its layouts, how cells fit a width, and "Auto-fit width"
        notices.lua        #   the notice line (the time unknown, the game clock hidden)
        menus.lua          #   a timer's action menu, and the layout menu
        resize_handles.lua #   width-only resizing (PrettyUI's resize handles, changed)
      editor.lua           # PrettyUI add/edit Window
      fancy_combo_box.lua  # PrettyUI's combo box with our list fixes (filtering, closing, icons)
      delayed_tooltip.lua  # PrettyUI tooltips that wait a moment before showing
      plugin_window.lua    # the plugin window, from the ribbon icon (ContentLayerReady -> SimpleView)
      popup.lua            # movable "timer finished" popup (PrettyUI Window)
      buff_bar.lua         # finished timers in the game's buff/debuff bars (PrettyUI BuffBar)
      colour.lua           # bar colours and the finished-timer pulse (pure)
      interface.lua        # whether a game interface is still loaded
      textfit.lua          # cut labels to a pixel width with "..."
      info_icon.lua        # the game's info icon after a control, carrying its tooltip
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

There's no separate download: the plugin beta is the normal client started with
the beta config (official guide:
<https://developer.runescape.com/rs/tutorial/1helloworld.html>). Fully close the
game and the Jagex Launcher, then open the launcher link
`jagex:launch=runescape,args=[configURI=rs-launch://www.runescape.com/jav_config_beta.ws]`.
Use literal `[` `]`: the launcher doesn't decode `%5B`/`%5D`, and with them it
silently starts the live game. On Windows, `tools/launch-beta.cmd` checks the
launcher is closed, then runs:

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
`Remove-Item` here: Windows PowerShell 5.1 offers to recurse into a junction, and
saying yes deletes the repo's files. Enable PrettyUI from the Plugin Hub once so
the client downloads it. In the **beta world**, press `ALT+`` ` and:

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

## Differences from the Alt1 version

- **No OS title-bar text or cursor tooltip** (RS3 has no equivalent). The OS
  notification is an in-game popup (a movable PrettyUI window) listing the timers
  that finished.
- **Reordering** uses the arrows in a timer's action menu, not dragging.
- **Layouts**: Alt1's grid/list toggle is two layouts, list (rows, in up to ten
  columns) and cards (wrapping, like a grid), each with a compact version without
  buttons.
- **Sounds**: Alt1's preset sounds (Reception Bell, Notification 1-3, ...) aren't
  included. The alarms are the game's own sounds and voice lines, played by name
  (below), so the plugin bundles no sound files: Jagex's plugin guidelines put
  "custom resources like images or sounds" under extra review. New timers default
  to None, as in Alt1. Add more by name to `SOUNDS` in `src/sound/list.lua`.
  - A timer whose alarm is missing (taken out of that list, or a name the game no
    longer has) plays the first of `FALLBACK_SOUNDS` (same file) the game still has,
    and its editor shows "Missing: ..." with a note until another is picked.
  - The popup is silent, unlike Alt1's OS notification: a timer that should make a
    sound has its own alarm.
  - The client doesn't scale game sounds by a volume of their own, so each Audio
    choice is a channel. Game volume follows the game's Sound Effects volume and
    its mute. Full volume plays on the master channel, past both (louder than
    effects even at 100%). Custom volume plays on the login music channel, also
    past both, at the game's login screen music volume, which the plugin sets from
    its slider while it runs (only the login screen plays that music) and puts back
    when it stops or another choice is picked. Even at 100% it's a little quieter
    than Full volume. The player's value is also saved while held, with the level
    set, in case a crash leaves the option at that level: the next run puts it back
    then, and leaves any other value (one set on the login screen since) alone. In
    the crash tried, the client had kept the player's own value.
- **Model**: Alt1 stored `{start,length,paused}` as wall-clock ms. With no `os`
  library in the sandbox, a running timer is stored by its end time, and in a
  session `remaining` counts down per `Event.Logic` tick (which keeps real time);
  the time comes from the sources above. Timers err towards finishing late, never
  early.

## Game sound IDs

`audio.Play` takes a built-in sound number. The API can't list them: every
namespace of the `id` global (`id.Sound`, `id.Music`, ...) is a table holding only
`FromID` and `assetTypeID`, and names such as `id.Sound.ARCH_INFO_POPUP` resolve
only when looked up. The docs and wikis don't list RS3 sound numbers either (the
Old School wiki's list doesn't match RS3).

The names are in the client's local cache:
- `C:\ProgramData\Jagex\RuneScape-BETA\js5-67.jcache` (the beta client's cache;
  the live client's wasn't checked) is SQLite: table `cache (KEY, DATA, VERSION, CRC)`.
  Its keys look like `assetTypeID`s: entry **64** is `id.Sound`'s name table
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

`python -I tools/sound_names.py out.csv` writes the list as `id,name`. It's
Jagex's data, so keep the CSV out of the repo. Use it to find names: voice lines
are sounds too, named after what is said (`..._HURRY_UP_1`). `src/sound/list.lua`
lists sounds by **name** and looks the number up in `id.Sound` when playing, so a
game update that renumbers them can't make it play the wrong sound; a name the
client doesn't know plays the fallback instead (see Sounds above).

## Not yet confirmed in the client

Seen working in the beta client:
- the overlay (rows, buttons, action menu, Alt-drag, resizing, tooltips), the list
  and cards layouts and their compact versions, and wide rows' own Restart button;
- the add/edit window, the game-sound alarms (looked up by name) and the
  missing-sound fallback, and finish popups;
- timers' own bar colours and their in-step pulse (not yet the plugin window's
  default colours);
- buff bar entries: the font per icon size, the background pulse, removal on restart
  or delete, and switching interface mode, hopping worlds or logging out with one
  showing (src/ui/buff_bar.lua says what guards the logout);
- catch-up for time logged out, from the game clock (shown) and from chat
  timestamps (also with chat timestamps hidden);
- repeating timers (Repeat, and turning it on for a finished one), and "Repeat
  sound until dismissed" with its ways to stop (the speaker buttons on rows and
  cards, the compact marker and click, the popup's X, the plugin window's speaker).

Not yet confirmed:
- **Loading screens.** Timers count down per `Event.Logic` tick. If ticks pause
  during loading screens, the time lost is only corrected by the game clock's next
  minute change, which needs the clock shown; with only chat access, nothing
  corrects it mid-session. Probably seconds at most.
- **The row padding** and the "game clock hidden" notice line.
- **PrettyUI 1.4.0** (tagged 24 Nov 2026, in review; the client has 1.3.3). From
  its source: on the world map it hides every top-level component it built,
  including the panel, our drag layer and the thin bar's X, and the overlay also
  hides those two with the panel. It wraps titles and text, which may change the
  plugin window's and the edit window's layout, and snaps dragged windows (the
  editor and the finish popup) to screen edges and other windows.
- **Classic UI mode.** PrettyUI 1.3.2+ ignores the game's interface lock there,
  and 1.4.0 locks its components there unless its own "Unlock PrettyUI in classic
  UI mode" setting is on (Alt-drag and resizing included). The overlay's header
  drag, thin bar and resize edges follow the game's lock in either mode.
- **The logout timer** as a whole (what it sees of your activity was checked in
  the client with a probe; see src/triggers/activity.lua).
- **The XP timer** beyond its restart (gaining XP resets it in the client, any
  skill or a picked one): whether Event.SkillTransmit fires for every skill at
  login, and that its `skill` is the docs' SkillType number for every skill, not
  only the few tried (src/triggers/xp.lua).
- **End times** in compact tooltips ("ends 14:32 UTC"): only run headless so far
  (spec/ui_smoke.lua).
- **Chat access allowed in the Plugin Hub mid-session** (only should it be offered
  again; while timers wait for the time): whether the client grants it without a
  reload. Granted from a dev plugin's "Chat access" checkbox instead, the line goes
  out and the timers settle (seen in the client, Nov 2026).
- **The game clock alone**: with "Use PC clock" and "Chat access" both unticked
  (the latter revokes `chatAccess` with `ppd`), no chat line, catch-up from the
  game clock only, and the notice when the clock is hidden.
- **PrettyUI internals**, read from its source (1.3.x; each also in 1.4.0) rather
  than its docs, so an update could change them: the `dockResize` handles
  (src/ui/overlay/resize_handles.lua), `Tooltip.attach`'s hover handlers
  (src/ui/delayed_tooltip.lua),
  `panel.dock.scroll` (its `scrollbarVisible`, and the `_onScrollWheel` handler
  wheel turns are forwarded to), `panel.dock.container`, the frame sprites
  (`panel.dock.top` ... `bottomRight`, hidden with the border),
  `panel.dockDragLayer` (Alt over the overlay shows the hidden border),
  `panel.dockBounds`, `Window.titleDrag`, the combo box's `dropdown._onEntryClick`,
  `_Filter`, `_Open`, `_Close`, `_pendingInputContents`, `dropdown._RebuildRows`
  and `dropdown.entriesByID` (the skill list's icons) with its window's `overlays`,
  and a BuffBar entry's background through `handle._bar.entriesByID[handle._id]`,
  as PrettyUI's own handle methods find it. The panel and window ones are
  declared, marked internal, in `types/local.d.lua`; the combo box's are read
  through checks in src/ui/fancy_combo_box.lua (without them, the lists work as
  PrettyUI's own), and the BuffBar entry through checks in src/ui/buff_bar.lua
  (without it, the buff bar entry doesn't pulse).
