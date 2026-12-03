# What's been checked in the client

What has been seen working in the beta client, and what has only run headless
(`spec/ui_smoke.lua`) or been read from source. In the code, `ponytail:` comments
mark behaviour not yet verified in the client.

## Seen working in the beta client

- the overlay (rows, buttons, action menu, Alt-drag, resizing, tooltips), the list
  and cards layouts and their compact versions, and wide rows' own Restart button;
- the add/edit window, the game-sound alarms (looked up by name) and the
  missing-sound fallback, and finish popups;
- timers' own bar colours and their in-step pulse (not yet the plugin window's
  default colours);
- buff bar entries: the font per icon size, the background pulse, removal on restart
  or delete, and switching interface mode, hopping worlds, or logging out with one
  showing (src/ui/buff_bar.lua says what guards the logout);
- catch-up for time logged out, from the game clock (shown) and from chat
  timestamps (also with chat timestamps hidden);
- repeating timers (Repeat, and turning it on for a finished one), and "Repeat
  sound until dismissed" with its ways to stop (the speaker buttons on rows and
  cards, the compact marker and click, the popup's X, the plugin window's speaker);
- alarms (Dec 2026): the plugin window's "Add alarm: Daily / Weekly" row; the add
  window (Day and Time labelled on their left, "UTC" after the time, Repeat ticked
  and greyed out, no Pulse, buff bar, or finished colour, the name blank with the
  reset's name as its placeholder); daily and weekly ones going off at their time;
  a weekly one's day and time surviving a reload; one missed while logged out
  going off at login; pausing and resuming one; and a wide row's buttons lining up
  with other rows', Restart's place left empty;
- the plugin window's caret row staying open after a pick (Add alarm, Add logout
  timer, Add XP timer), as a collapsible section (Dec 2026);
- the plugin window's All timers row: its icons line up with the label, fit the
  window's width, and the X reads as delete; and its actions (Restart finished,
  Delete finished, Pause all, Resume all) and their greying out (Dec 2026);
- the edit window's descriptions of alarms, logout, and XP timers, in the plugin
  window's grey (Dec 2026);
- Show until dismissed: its checkbox beside Repeat and the greying, and ALARM until
  dismissed, with its colours, pulse, Dismiss button, and DONE buff bar entry. An
  ALARM label in the buff bar overflowed its icon, so the entry stays DONE (Dec 2026);
- clicking a buff bar entry dismisses it; on PrettyUI 1.3.3, an entry takes the
  click only while there's something to dismiss, and otherwise lets it through to
  the game (Dec 2026);
- the plugin window's "Repeat sound every" slider, and the edit window's "Repeat
  sound until dismissed" tooltip showing its value. An edit window already open
  keeps the value it opened with (Dec 2026);
- the overlay's countdowns ticking over together, once a second, and a 30 s
  timer's bar moving smoothly in between, with no slowdown with 8 timers
  (Dec 2026);
- stopwatches: Start / Stop and Lap / Reset changing their labels in place, the
  window growing for laps, and several open at once; the seven-segment time, its
  size and smaller tenth, centred in its row (with hours too), the faint unlit
  segments, and the digits all one width and height, at their larger size, with
  45-degree ends and a one-pixel gap between every pair of segments; and the lap
  table, with its header, right-aligned times, and stripes under the text; and
  each new one opening clear of the open ones; logging out with one running,
  with no crash or console error; and saved: opened again, stopped, with their
  times, laps, and positions, after logging out and back in and after a `prl`
  (Dec 2026).

## Not yet confirmed

- **Loading screens.** Timers count down per `Event.Logic` tick. If ticks pause
  during loading screens, the time lost is only corrected by the game clock's next
  minute change, which needs the clock shown; with only chat access, nothing
  corrects it mid-session. Probably seconds at most.
- **The row padding** and the "game clock hidden" notice line.
- **Many timers** (a stress test): the bars are written every other tick
  (src/ui/overlay/overlay.lua's ANIMATE_EVERY) as they move, so dozens of short
  timers mean dozens of writes a tick. 8 showed no slowdown (Dec 2026).
- **PrettyUI 1.4.0** (tagged 24 Nov 2026, in review; the client has 1.3.3). From
  its source: on the world map it hides every top-level component it built,
  including the panel, our drag layer, and the thin bar's X, and the overlay also
  hides those two with the panel. It wraps titles and text, which may change the
  plugin window's and the edit window's layout, and snaps dragged windows (the
  editor and the finish popup) to screen edges and other windows. It makes a buff
  bar entry's tooltip layer click-through, where our dismiss click is hooked, so
  the plugin makes it take clicks only while there's something to dismiss (seen
  working on 1.3.3): check that clicking still dismisses on 1.4.0.
- **Classic UI mode.** PrettyUI 1.3.2+ ignores the game's interface lock there,
  and 1.4.0 locks its components there unless its own "Unlock PrettyUI in classic
  UI mode" setting is on (Alt-drag and resizing included). The overlay's header
  drag, thin bar, and resize edges follow the game's lock in either mode.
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
- **Failing parts** (src/guard.lua): only run headless, by breaking PrettyUI internals
  on purpose (spec/smoke/guards.lua). In the client, nothing has failed yet, so none
  of the fallbacks has been seen: the combo box filter stopping where it failed,
  PrettyUI's own resize handles taking over, the band drawn over the cells, or a
  failed overlay build cleaned up and tried again. Nor whether a published plugin's
  failure lines (`dev.warn`) show in a player's developer console.
- **The game clock alone**: with "Use PC clock" and "Chat access" both unticked
  (the latter revokes `chatAccess` with `ppd`), no chat line, catch-up from the
  game clock only, and the notice when the clock is hidden.
- **PrettyUI internals**, read from its source (1.3.x; each also in 1.4.0) rather
  than its docs, so an update could change them: the `dockResize` handles
  (src/ui/overlay/resize_handles.lua), `Tooltip.attach`'s hover handlers
  (src/ui/common/delayed_tooltip.lua),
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
  through checks in src/ui/common/fancy_combo_box.lua (without them, the lists work as
  PrettyUI's own), and the BuffBar entry through checks in src/ui/buff_bar.lua
  (without it, the buff bar entry doesn't pulse).
