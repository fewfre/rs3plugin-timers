# Developing Persistent Timers

How to run the plugin from this repo, test it, and find your way around the code.
The game's sound names and the beta launcher script are in
[tools/README.md](tools/README.md); what has and hasn't been checked in the client
is in [CLIENT_TESTING.md](CLIENT_TESTING.md).

## Run it in-game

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

To publish, commit, then build the zip with `python -I tools/package.py`: it
writes `dist/persistent-timers-<version>.zip` (the version from `plugin.json`),
holding only what the client loads (the tracked `plugin.json`, `main.lua`,
`LICENSE`, and `src/`), and refuses while any of those has uncommitted changes.
Submit that to [Mod.io](https://mod.io/) for moderation, and tag the commit
(`git tag v<version>`) so a bug report can be matched to its code.

## Test the logic locally (no client)

```
lua spec/run.lua
```

It runs `spec/timers_spec.lua`, `spec/clock_spec.lua`, and `spec/ui_smoke.lua`,
each in its own process (they can be run alone too), and exits non-zero if any
fails. The first two test the pure modules; `ui_smoke.lua` runs `main.lua`
headless against a mock of the client API and PrettyUI (`spec/smoke/mock.lua`), with the
checks in one file per area in `spec/smoke/`.

## Layout

The beta client reads the folder as it is (no build step); only the mod.io upload
is zipped, by `tools/package.py`. The folder:

```
persistent-timers/
  plugin.json            # manifest: name, version, contact, ribbon icon, PrettyUI dependency
  main.lua               # entry: wiring, what the timers do with the time, Event.Logic loop, PluginShutdown
  src/
    timers.lua           # pure model: tick/pause/restart, edit rules, formatting, parsing
    settings.lua         # pure: the settings' defaults and what's valid
    timer_actions.lua    # the actions that change the timers, a timer finishing, dismissing
    settings_actions.lua # the actions that change the settings
    store.lua            # PersistentDB: timer list + settings + open stopwatches
    dev.lua              # dev plugins: detection, console logging, Crash client
    guard.lua            # one failing part (a changed PrettyUI internal) doesn't stop the rest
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
        overlay.lua        #   the panel: building it, its height, resizing, its frame, menus, its tick
        band.lua           #   the header or thin bar along its top, and dragging the overlay by it
        contents.lua       #   what scrolls: the cells, the notice line, the empty text, the click catcher
        cells.lua          #   one timer's cell: built, placed, kept up to date
        components.lua     #   the native parts and labels both build with
        layout.lua         #   its layouts, how cells fit a width, and "Auto-fit width"
        notices.lua        #   the notice line (the time unknown, the game clock hidden)
        menus.lua          #   a timer's action menu, and the layout menu
        resize_handles.lua #   width-only resizing (PrettyUI's resize handles, changed)
      editor.lua           # PrettyUI add/edit Window
      plugin_window.lua    # the plugin window, from the ribbon icon (ContentLayerReady -> SimpleView)
      popup.lua            # movable "timer finished" popup (PrettyUI Window)
      stopwatch.lua        # stopwatches, each in its own PrettyUI Window (not saved)
      buff_bar.lua         # finished timers in the game's buff/debuff bars (PrettyUI BuffBar)
      colour.lua           # bar colours and the finished-timer pulse (pure)
      common/              # generic UI helpers, nothing timer-specific:
        textfit.lua        #   cut labels to a pixel width with "..."
        seven_segment.lua  #   a digital clock's seven-segment digits, from rectangles
        info_icon.lua      #   the game's info icon after a control, carrying its tooltip
        hint.lua           #   descriptions under controls, in the game's secondary grey
        fancy_combo_box.lua #  PrettyUI's combo box with our list fixes (filtering, closing, icons)
        delayed_tooltip.lua #  PrettyUI tooltips that wait a moment before showing
        interface.lua      #   whether a game interface is still loaded
  spec/run.lua           # runs every spec
  spec/*_spec.lua        # offline tests of the pure modules (timers, settings and colours; the clock)
  spec/ui_smoke.lua      # headless run of main.lua against a mocked client + PrettyUI:
  spec/smoke/            #   the mock (mock.lua) and the checks, one file per area
  types/                 # editor-only type stubs (vendored, MIT) + local.d.lua additions
  tools/                 # the release zip, sound names from the local cache, the beta launcher (tools/README.md)
```

The split follows [Chore Tracker](https://github.com/UberMouse/rsplugins): a
pure core (`timers.lua`, `settings.lua`, `time/clock.lua`, `ui/colour.lua`) with
no API calls, tested on plain Lua, and a thin shell of client-facing modules.
Every state change goes through an action: the timers' in `src/timer_actions.lua`,
the settings' in `src/settings_actions.lua`.

## How it works

- **Saved timers**: Alt1 stored `{start,length,paused}` as wall-clock ms. With no
  `os` library in the sandbox, a running timer is stored by its end time, and in a
  session `remaining` counts down per `Event.Logic` tick (which keeps real time).
  Timers err towards finishing late, never early.
- **Alarms** (a time of day, UTC) are repeating timers a day or a week long, placed
  to end at their time (`Timers.align`, from the clock's `wall`, which is never
  ahead of the real time) whenever they're added, edited, resumed, or loaded. From
  then on they count down and save like any repeating timer, so their rounds stay
  on their time. Until the time is known they wait (`aligning`); a saved end time is
  then only when one was due, so `Timers.settle` can tell it went off while away.
  The sandbox can't give the player's time zone, so they're UTC only.
- **Show until dismissed**: a repeating timer (or alarm) with `untilDismissed` that
  goes off is `wentOff` (saved) until dismissed (src/timer_actions.lua's `dismiss`: the ways that
  stop a repeated sound), and meanwhile shows ALARM, pulses, and shows in the buff
  bar as a finished timer does (`Timers.isAlerting`).
- **The PC's clock**: the sandbox has no `os.time`, but Lua 5.4's
  `math.randomseed()`, called with no arguments, reseeds Lua's random numbers from
  the C clock and returns the Unix time. The plugin reads it once per load, only
  under Lua 5.4 (the client runs 5.4.8), and only trusts a plausible time: no more
  than 2 minutes off a shown game clock, not before the last save, and less than a
  year after it. In the client it matched a chat line's timestamp to the second
  (Nov 2026). Its sources, limits, and side effects are in
  `src/time/system_clock.lua`'s header.
- **Alarm volume**: the client doesn't scale game sounds by a volume of their own,
  so each Audio choice is a bus. Game volume is the SFX bus, following the game's
  Sound Effects volume and its mute. Full volume plays on the master bus, past both
  (louder than effects even at 100%). Custom volume plays on the login music bus,
  also past both, at the game's login screen music volume, which the plugin sets
  from its slider while it runs (only the login screen plays that music) and puts
  back when it stops or another choice is picked. Even at 100% it's a little
  quieter than Full volume. The player's value is also saved while held, with the
  level set, in case a crash leaves the option at that level: the next run puts it
  back then, and leaves any other value (one set on the login screen since) alone.
  In the crash tried, the client had kept the player's own value.
  `src/sound/controller.lua` has the details.
- **Alarm sounds** are listed by name in `src/sound/list.lua` (`SOUNDS`, and
  `FALLBACK_SOUNDS` for a timer whose alarm is missing); add more by name there.
  The plugin bundles no sound files: Jagex's plugin guidelines put "custom
  resources like images or sounds" under extra review. To find names, see
  [tools/README.md](tools/README.md).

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
- **Agent notes:** [AGENTS.md](AGENTS.md) collects the client and PrettyUI
  behaviour found the hard way, and the project's conventions.
