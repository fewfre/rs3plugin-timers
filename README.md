# Persistent Timers — RuneScape 3 plugin

A port of [fewfre/Alt1Timers](https://github.com/fewfre/Alt1Timers) (a Svelte/TS
web app for the Alt1 Toolkit) to the **official RuneScape 3 Lua plugin API**
(<https://developer.runescape.com/rs/>), with its UI built on
[PrettyUI](https://prettyui.j3.gg/) so it looks native.

**Requires PrettyUI** (Plugin Hub / mod.io id `6398181`), a UI library plugin.
`plugin.json` declares it as a required dependency, so the client loads it first.

## Installing

Not yet published: once moderated, it will be in the Plugin Hub. Until then it
runs as a dev plugin in the plugin beta client. To run it from this repo, test it,
or find your way around the code, see [DEVELOPMENT.md](DEVELOPMENT.md); what has
been checked in the client so far is in [CLIENT_TESTING.md](CLIENT_TESTING.md).

## Using it

### The overlay

A semi-transparent panel listing your timers. Each row has a progress bar, the
name, the countdown ("47h 59:59"; above 48 hours, days and hours such as "3d 1h";
or PAUSED / DONE, or ALARM for a repeating timer with "Show until dismissed" that
went off, until dismissed) and its buttons:

- **Pause / resume**, which becomes restart once the timer is done (restarting also
  stops its alarm). On rows 240 px wide or more, such as the default overlay's,
  restart has a button of its own and pause greys out once the timer is done.
- **The game's speaker icon**, while the timer's alarm keeps playing or it shows
  ALARM: it stops the sound and dismisses the ALARM, without restarting.
- **The action menu**: Restart, Edit, Delete (it asks first), and with more than
  one timer, arrows to reorder: up and down while the overlay shows one timer
  per line, else left and right (the menu stays open under the moved timer). A
  click elsewhere on the overlay closes it.

The countdowns all tick over together, once a second, so the time shown can trail
the real one by up to a second. The progress bars move smoothly between them, and
when timers finish isn't affected.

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
width, and height are saved.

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
  repeats or it shows ALARM, the speaker icon shows (in place of a pill's name, or
  left of a row's countdown) and the click also stops the sound and dismisses it.

### Adding and editing timers

- **Name**: optional; a blank name shows the duration, like "1h 30m".
- **Time** as HH : MM : SS: a blank field is 0, minutes and seconds over 59 carry
  over, and the most is 999:59:59.
- **Repeat**: the timer starts again as soon as it finishes (after its alarm and
  popup), keeping its rhythm across logouts. Not for logout or XP timers, and
  alarms always repeat. A repeating timer never shows as finished, so Pulse and
  the buff bar are greyed out, unless **Show until dismissed** (beside Repeat) is
  ticked: then once it goes off it shows ALARM, in its finished colour (with its
  pulse and buff bar entry), until dismissed, while its next round counts.
- **Popup when finished**, **Pulse when finished**, **Show in buff bar** (Buff or
  Debuff).
- **Alarm**: the game's own sound effects, then its "Voice: ..." lines. Type in
  the box to filter; a sound plays when picked.
- **Repeat sound until dismissed**: the alarm plays again every few seconds (5 to
  start with; the plugin window's Audio section sets it) once the timer finishes,
  until you restart, pause, edit, or delete it, click its speaker button (in
  compact, the timer) or its buff bar entry, close its popup, or click the speaker
  after the plugin window's title. Logout and XP timers also stop it by
  starting over. It doesn't carry over a logout. Those are also what dismiss an
  ALARM, which does carry over one.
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
- A repeating timer or an alarm with **Show until dismissed** does the same when it
  goes off, with ALARM in place of its countdown, until dismissed (above), while its
  next round counts.
- Clicking a buff bar entry stops its timer's repeating sound, and dismisses an
  ALARM (a DONE entry stays until the timer is restarted).
- With **Popup when finished**, a popup lists the timer's name. Names collect as
  more finish; a repeating timer keeps one line however many rounds end, and
  restarting or editing a timer takes its line off. It shows at the top centre of
  the game screen; while the interface is unlocked, drag its title bar to move it
  (the spot is saved). It closes with its X, or after 5 seconds (set in the plugin
  window; 0 keeps it until closed), not counting while the pointer is over it.

### The plugin window

The ribbon icon opens it:

- **Add timer**, and under the caret button beside it, **Add alarm: Daily /
  Weekly**, **Add logout timer**, **Add XP timer**, and **Open stopwatch**. They
  stay showing until you click the caret again.
- **All timers**: a row of icons to restart the finished timers, delete them (it asks
  first), pause every running timer, or resume every paused one. Each is greyed out
  while there's nothing for it to do.
- **Overlay**: show or hide the overlay, its header, and its border (with the border
  off, a faint one still shows while the interface is unlocked or Alt is held over
  the overlay); set its height by hand; pick its layout, Compact, and the list's Max
  columns; set its background opacity (60% by default); "Auto-fit width"; and reset
  its position and size. Auto-fit width, with the overlay shown, fits every card on
  one line (or the fewest lines that fit the screen), or gives a list one column
  per timer, up to Max columns, each wide enough for the longest name.
- **Audio**: how alarms play. **Game volume** (the default), as the game's own
  sound effects; **Full volume**, at the game's master volume; or **Custom volume**,
  at the volume its slider sets. Picking one, or letting go of the slider, plays a
  preview. **Repeat sound every** sets how often a timer with "Repeat sound until
  dismissed" turned on plays its alarm again: 2 to 60 seconds, 5 by default.
- **Popup alerts**: how long popups stay, a test popup, and resetting the popup's
  position.
- **Default timer colours**: the running and finished colours of timers without
  their own, applied when a pick is accepted. Reset puts back the blue and amber.

### Logout and XP timers

- **Logout timer**: starts over whenever you click, press a key, or move the mouse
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

### Stopwatches

**Open stopwatch** opens a stopwatch in its own small window, and you can have as
many open as you like. It shows the time in digital clock digits, as minutes,
seconds, and tenths (00:00.0), with the hours in front once it reaches one.
**Start** and **Stop** run and pause it; while it runs, **Lap** marks a lap, and
while it's stopped, **Reset** takes it back to zero. The last five laps show in a
table under the buttons, newest first, each with its own time and the total.

Open stopwatches are saved, with their laps and where you put them. Unlike timers,
they don't count while you're logged out: logging out pauses them, and they open
again, stopped, at your next login, for you to start again. Closing one discards
it.

### Alarms

An alarm goes off at a time of day instead of after a length: every day, or once a
week on its day. **Add alarm: Daily** starts one at the game's daily reset (00:00
UTC), and **Weekly** at its weekly reset (Wednesday, 00:00 UTC). In the add or edit
window, **Day** sets Every day or one day of the week, and **Time** the time
(HH : MM UTC, 00:00 to 23:59). Times are UTC, the game's time.

- It goes off (alarm, popup, and so on) at its time, then counts down to the next
  one at once (with **Show until dismissed**, showing ALARM until dismissed). Its
  Repeat shows ticked and greyed out, to say it always repeats.
- Pausing it turns it off (and dismisses it): it doesn't go off until it's
  resumed, and then counts down to its next time. It can't be restarted (it
  follows the clock), so its row has no Restart button, and its menu no Restart.
- One that went off while you were logged out goes off once at login, then counts
  down to its next time.
- Its name starts blank: a blank name shows the reset it's at ("Daily reset",
  "Weekly reset"), or else its time, like "Mon 07:05 UTC".

### Saving, and time spent logged out

Timers are saved, in one write with the time of the save, on every change, when
one finishes, and at shutdown (logging out included): a running timer by when it
ends, a paused one by what's left. They keep running while you're logged out: at
login, each running timer has its end less now left, and any that finished
meanwhile alarm then. Until the plugin knows the time, running timers show WAITING.
They never finish early. The time comes from:

- **Your PC's clock**: at once and to the second, with no permission or setting.
  It's only trusted when plausible: no more than 2 minutes off a shown game clock,
  not before the last save, and less than a year after it (how it's read:
  [DEVELOPMENT.md](DEVELOPMENT.md), "How it works").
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
  (the plugin bundles no sound files). New timers default to None, as in Alt1.
  - A timer whose alarm is missing (a name the game no longer has) plays a
    fallback alarm, and its editor shows "Missing: ..." with a note until another
    is picked.
  - The popup is silent, unlike Alt1's OS notification: a timer that should make a
    sound has its own alarm.
  - Custom volume works by setting the game's login screen music volume while the
    plugin runs (only the login screen plays that music), and puts yours back when
    it stops or another choice is picked.
