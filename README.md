# ZelionDash

An RC helicopter telemetry dashboard widget for EdgeTX, targeting Rotorflight
electric setups on the RadioMaster TX16S Mk3 and TX15.

**Status: flying.** Verified on a TX16S Mk3 and a TX15, across three
helicopters — a 200-size OMPHOBBY OSF03 on 3S, a Rotorflight OMPHOBBY M7R on
12S, and an OMP M4 Max on 6S: sensor binding, arming from ARM flags, a switch
and the rotor, alerts firing in the air, the flight log, the aircraft profile
auto-detecting on all three, and RF Tool reading the flight controller's own
totals.

![ZelionDash on a TX16S Mk3](docs/screens/tx16s-dashboard.png)

More screens, including the TX15, are in [docs/screens.md](docs/screens.md).

## Requirements

- EdgeTX 2.11 or newer
- A full-screen widget slot

Target screen sizes:

| Size | Radio | Density class |
|---|---|---|
| 800×480 | RadioMaster TX16S Mk3 | roomy |
| 480×320 | RadioMaster TX15 | tight |
| 480×272 | other colour radios | tight |

The two primary targets are different shapes, not one layout scaled: width
differs by a factor of 0.60 but height by 0.67, and the smaller screen has
about 40% of the drawing area. Panels therefore *rearrange* between density
classes rather than shrinking uniformly — text cannot scale continuously,
since EdgeTX offers only a handful of fixed font sizes.

Layout adapts to whatever `LCD_W`/`LCD_H` the radio reports, so an untested
size still lands in the nearest sensible density class.

## Installing

Copy the built widget onto the radio's storage:

```
/WIDGETS/ZelionDash/main.lua
```

The file to copy is `dist/WIDGETS/ZelionDash/main.lua`. Then add ZelionDash to
a full-screen widget slot on the radio.

The release zip carries a second file, `sensors.cfg.example`, into the same
folder. It is the documented reference for every overridable role and setting,
and it does nothing where it lands — the widget reads `sensors.cfg`, not
`sensors.cfg.example`. To use it, copy it to `sensors.cfg` and uncomment what
you need. It is shipped under that name deliberately: a live `sensors.cfg`
inside the download would overwrite your own overrides on every upgrade,
silently, because merging a folder onto a card does not ask.

If you would rather read a finished one than a blank one,
[`docs/GCsensor.cfg`](docs/GCsensor.cfg) is the maintainer's own file: four
helicopters, each scoped as narrowly as it can be, with reserve percentages
measured off real landings rather than chosen. None of it applies to your
aircraft — it is there to show what the settings look like in use.

### Updating: delete the .luac

**When you replace `main.lua` with a newer one, delete `main.luac` from the
same folder.**

EdgeTX compiles a script to bytecode on first run and caches it beside the
source. On every later load it compares the two timestamps and runs the
`.luac` unless the `.lua` is strictly newer
(`luaLoadScriptFileToState`, radio/src/lua/interface.cpp). A file copied over
USB carries whatever timestamp the copy gave it, and the radio's clock and the
computer's rarely agree — so a genuinely newer script can easily look older
than the bytecode the radio built from its predecessor, and the update
silently does nothing. The widget keeps running the old code, with the old
bugs, and nothing anywhere says why.

Deleting the `.luac` removes the choice. The radio recompiles on the next
boot, which costs about a second, once.

## What it shows

A single screen, no modes. Battery state and headspeed carry the two hero
tiles; cell voltage sits above the fuel gauge on the left; governor, current,
ESC temperature and BEC sit right of centre. The critical values are pinned
left, on the assumption you fly off a neck strap and glance down-left.

There is one screen and it is built once. A separate splash used to stand in
before the pack was plugged in, on the reasoning that a grid of dashes looks
broken — but the dashboard already tells "no sensor" apart from "reading zero",
and the real layout says more: you can see the widget is alive, laid out, and
waiting on named values. Removing it also removed the only screen-to-screen
transition, which is where an emergency-mode reboot used to live.

The header carries the model name, the flight timer in the middle, and — when
the model sends Rotorflight's `PID#` and `RTE#` sensors (95 and 96) — the PID
and rate banks the flight controller is flying, `PID 2 / RTE 1` (`P2 / R1` on a
TX15). A bank switched by mistake is otherwise invisible until the heli flies
differently. With either sensor missing the space stays empty.

A mid-flight telemetry dropout blanks the live value but keeps the session
peak — blanking everything at exactly the wrong moment would be worse than
showing a reading that has stopped moving.

## Aircraft profile

The **Profile** option in the widget settings says what class of helicopter
this is:

| Choice | For |
|---|---|
| Auto *(default)* | works it out from pack voltage |
| Rotorflight | 6S 1800 mAh and up |
| OMPHOBBY OSF03 | 200-size, 2S–3S |

It is a drop-down of names (EdgeTX's `CHOICE` option type). Before 1.17.0 it
was a number box, 0 to 2. **Upgrading resets it to Auto once**: EdgeTX throws
away a stored option whose type has changed, so an old number can never be read
as the wrong profile, but a pilot who had set one needs to pick it again. The
resolved name is shown on the sensor map, along with whether it was set or
detected.

Telemetry can tell the dashboard that the current is 300 A. It cannot tell it
whether that is a Tuesday or a bad frame — that depends entirely on the
aircraft. So a profile carries only the things the widget genuinely cannot
detect and that change what it does:

- **What readings are plausible**, so a corrupt frame is rejected instead of
  becoming a session peak and going into the flight log.
- **What headspeed counts as flying.** A 700 idles well below 250 rpm; a
  200-size flies at around 5000, so 250 rpm there is still spooling up.
- **The ESC temperature alert.** 110 °C on a big ESC, 90 °C on a small one in
  a tight canopy.

Cell voltage is deliberately *not* in there: a LiPo cell is in trouble at
3.40 V whether it is one of two or one of fourteen.

**Auto** goes on pack voltage — 6S is 18 V flat and 3S is 12.6 V full, so
nothing lands in the gap. It watches for three seconds and decides on the
*highest* reading seen, because a pack coming up can read too low but never too
high. It then holds, so a pack sagging across the boundary can't reclassify the
aircraft mid-flight, and it re-decides when you change model.

**It also notices when it got it wrong.** A profile that keeps rejecting
readings the role itself accepts is a wrong profile, so after two seconds of
that it drops the decision and detects again. The sensor map then shows `auto*`
rather than `auto`, because a stretch of readings that went missing deserves an
explanation.

That path exists because it happened: a 12S M7R came up reading low for a
moment, latched as a 200-size, and spent the flight rejecting its own pack
voltage and capacity as out of range — the windows doing exactly their job,
aimed at the wrong aircraft.

Note the split is really by size and pack rather than by firmware — Rotorflight
runs 200-size helis too. A Rotorflight 200 wants OMPHOBBY OSF03, and Auto
picks that correctly.

Anything you set in `sensors.cfg` beats the profile.

## Sensor diagnostics

![The sensor map](docs/screens/tx16s-sensormap.png)

After a landing the sensor map also carries a **last-flight recap** under
`-- LAST FLIGHT --`: when it landed, the pack number, flight time, top
headspeed and tail speed, lowest cell and pack voltage, peak and average
current, peak power, hottest ESC, mAh used and what was left, lowest BEC,
worst link quality and the pack's IR. Only the readings the model actually
sends are listed. It stays until the next flight lands — the main screen's
MIN/MAX figures reset when you arm again, and this is the copy that does not.

Turn on **Show Sensor Map** in the widget settings. It lists every telemetry **role** the dashboard knows
about, which sensor on your model got bound to it, and how that binding
happened:

| Column | Meaning |
|---|---|
| Role | What the dashboard needs (Headspeed, ESC temp, …) |
| Sensor | Which of your telemetry sensors filled it |
| `cfg` | You named it explicitly in `sensors.cfg` |
| `auto` | Matched a known sensor name |
| `guess` | Inferred from the sensor's unit — **worth checking** |
| `off` | You switched it off in `sensors.cfg` |
| Value | Live reading, or why there isn't one |

Roles the dashboard considers important are shown in bold, and turn amber when
unbound. Use the scroll wheel to page through the list on the smaller screen.

This is the first place to look when a panel reads `--`.

**Roles that bound to nothing fold into one counted line**, so everything that
did bind fits on the first page. The names are still listed — nothing is
hidden. Two things never fold: an *important* role that is unbound keeps its
own amber row, because that is a warning and a warning inside a list is a
warning nobody reads; and a role you set to `off` in `sensors.cfg` stays put,
because that is a decision you made rather than a gap.

**Values carry their units**, and coded values carry their names — `Governor`
reads `4 ACTIVE`, not `4`. This is the screen that exists to catch a binding
that grabbed the wrong sensor, and `42 V` beside `Current` says so where a bare
`42` says nothing.

**The header names the build**, so "did I copy the new file across?" is a
question you can answer by looking.

**A `CONFIG` row appears when a `sensors.cfg` exists**, naming the sections
that actually applied to this model and how many overrides they carried. It
turns amber reading `no section for this model` when the file exists but none
of it reached the model you are flying — which is silent otherwise, because the
overrides simply never happen and the roles fall back to guessing. Section
headers are **EdgeTX model names, not aircraft names**: a section named for the
helicopter rather than for the model it flies on matches nothing.

**The flight log row counts the file**, not this session — `2 in log`. The row
above it carries the flight controller's own lifetime total, so when the two
agree, nothing was lost. The log keeps the most recent 200 flights; the flight
controller's total never rolls, so on a well-used aircraft they will eventually
part company.

A `guess` that picked the wrong sensor is corrected in `sensors.cfg`, either by
naming the right one or with `role = off` when there is no right one. Naming a
sensor the radio does not have will not do it — an unknown name falls through
to the same guess.

## Alerts

**Audio + Vibe Alerts** is on by default. Four conditions fire:

| | Fires at | Clears at | Says |
|---|---|---|---|
| Cell voltage | 3.40 V | 3.50 V | speaks the reading |
| ESC temperature | 110 °C | 102 °C | speaks the reading |
| Governor fault | THR-OFF, LOST-HS, AUTOROT | recovery | buzz only |
| Link | link quality 30% | 45% | buzz only |

Readings are spoken through the radio's own number vocabulary, so there is no
sound file to install and you hear them in whatever language the radio is set
to. A sounding alert also names itself in the bottom strip, since the radio
may be muted.

Alerts clear at a different value from the one that triggers them, repeat on a
timer rather than on every frame, and stay silent for the first four seconds
of telemetry. Those three rules are what stop a cell sagging across the line
under load from alarming on every rotor beat.

They sound while another screen is in front, and the **Hold Switch** silences
them — **but only once the rotor has stopped.** A hold switch flicked by
mistake in the air would otherwise mute a low-cell or a hot-ESC call for the
rest of the flight. Proof comes from, in order: headspeed below the flying
threshold; failing that, the governor reading OFF or IDLE; failing that, the
flight controller's own ARM flag. With none of those the hold is refused and
the bottom strip says `HOLD IGNORED: NO ROTOR DATA`; with the head still
turning it says `HOLD IGNORED: ROTOR TURNING`. A model with no telemetry at all
is granted the hold, since there is nothing to alarm on.

With the hold switch on, the governor alert also stops treating `THR-OFF` and
`AUTOROT` as faults — those are what a deliberate cut looks like — so a landing
does not buzz while the head spools down. `LOST-HS` still alarms.

### Why it will not arm

If the flight controller refuses to arm, the bottom strip names the reason, for
example `NO ARM: THROTTLE, GOVERNOR`. It appears only while the arm switch is
on and arming is refused — Rotorflight's own "the pilot tried" flag — so it is
never a standing message on the ground. The reason comes from the `ARMD`
telemetry sensor (Rotorflight sensor 91, *Arming Disable Flags*) when the model
sends it; otherwise from RF Tool, asked about once a second while disarmed and
only when its queue is idle. With neither, nothing is shown.

**ENTER on the sensor map** sounds one on demand — that is the pre-flight
check that the volume is up and the haptic is on. It speaks the live cell
voltage, so it also confirms the right sensor is bound.

This used to be a widget option called Test Alert. EdgeTX 2.11 allows ten
options per widget and this one wanted eleven, so the least valuable slot paid
for the pack number. A press is the better home in any case: a toggle that
fires on its rising edge is a control whose position means nothing, and it
took two bugs to make it behave like a button.

Thresholds are configurable; see `docs/sensors.cfg.example`.

## When the pack goes away

A connector that lets go in flight does not stop the telemetry. The flight
controller keeps talking on the ESC's capacitors, or on a backup buffer, and
the voltage walks down under it — 3.9 V per cell, then 3.3, then 2.4, then
nothing. Every one of those is a number a real cell could show.

Left alone, the dashboard recorded them as the flight's minimum and read them
out as a flat battery. Both are wrong, and the second is worse than silence:
it is the one alarm that matters saying something untrue.

What gives a collapse away is not the size of any single step. It is that it
never stops. Sag stops, and then recovers, because the pilot eases off. So a
reading that is still falling is **shown but not trusted** — the tile stays
live, because that is what a dashboard is for, while the flight's minimum and
the low-cell alarm wait for the fall to stop. That wait is a fraction of a
second of real sag, and forever for a decay.

When the fall does not stop, **MAIN POWER LOST** sounds instead of the low-cell
alarm, repeating every six seconds and reading out the BEC voltage where the
aircraft has one — the buffer, counted down out loud. It is a flight alarm
only: pulling the pack on the bench looks identical and is not an emergency.

## Is this pack actually charged?

Once per pack, on the ground, eight seconds after telemetry settles, the widget
compares cell voltage against `cellFull` and says so if the pack is short. A
half pack flies exactly like a full one for the first minute, which is the
whole problem with finding out later.

It is asked once and answered once, whichever way it goes. Plugging in the next
pack asks again.

## ESC faults

The ESC usually knows before you do. Rotorflight publishes two sensors carrying
that knowledge — `Esc#`, the vendor signature, and `EscF`, the ESC's own status
word — and the widget reads them when they are present.

**They are off by default.** Add `Esc#` and `EscF` to the CRSF telemetry list on
the flight controller, and an `-- ESC --` row appears on the sensor map naming
the vendor and what it is reporting. A decoded fault also sounds an alert.

**Three vendors are decoded**: HobbyWing V5, Scorpion and OpenYGE. Those are the
three whose bit layouts Rotorflight documents in `esc_sensor.c`; the firmware
itself never interprets the status word, it passes each vendor's bytes through
untouched.

**Every other ESC shows its code and raises no alarm**, and that restraint is
deliberate. Treating any non-zero status as a fault would appear to cover all
sixteen vendors and is wrong on the first one you try: OpenYGE keeps the *motor
state* in the low nibble, so a perfectly healthy ESC reports `0x0E` for the
whole flight. A rule like that does not degrade gracefully on an unknown ESC —
it invents a fault every time you fly.

A vendor gets added when its layout can be read from somewhere authoritative,
not when a plausible guess is available. If your ESC shows a code here, the row
names the vendor whose documentation would be needed.

**On an undecoded ESC — OMPHOBBY included — the row appears and the alert never
fires.** That is the feature working, not failing: the widget will tell you what
your ESC said and will not pretend to know what it meant.

## Pack health

A pack announces that it is finished long before its capacity does. What goes
first is internal resistance: the same punch sags further every month, and by
the time the mAh figure has visibly dropped the pack has been unpleasant to fly
for a while.

Each flight logs one figure, `ir_mohm` — milliohms per cell, so a 3S micro and a
12S 700 are directly comparable. Watch it climb across flights on the same pack.

It is **measured**, not estimated from the columns beside it. A cell under load
reads `V_open − I × R`, so cell voltage against current is a straight line whose
slope is the resistance. The widget fits that line over three-second windows —
short enough that the pack does not measurably deplete inside one — and takes
the median across a flight's windows.

Dividing the flight's voltage sag by its peak current looks like the same number
and is not: those are the extremes of the *whole flight* and need not have
happened at the same moment. Against 47 real flights that shortcut gave a
believable 3.5 mΩ on a 12S pack and a 4× spread of nonsense on a 3S micro — it
looked right on the aircraft that happened to suit it.

The figure is blank unless at least five windows agreed on it, the current
actually moved during them, and the result was physically possible. A steady
hover measures nothing, and says so rather than inventing a number. "Moved"
means 8 A on anything that pulls 27 A or more; below that it scales to 30% of
the flight's peak current, never under 3 A, so a 2S micro gets a reading too.

**After landing, the bottom-left of the screen shows it**, until the next
flight arms:

```
PACK 4  IR 2.4 mOhm  LAST 1.9  HIGH OF 4
```

`LAST` is that pack's previous reading from the flight log — same model slot,
same **Pack** number, same aircraft — and appears once the row is written,
after the chime. No `PACK` when the Pack option is 0, and no `LAST` on a pack's
first logged flight.

`HIGH OF 4` is where the pack sits among the packs flown on the same aircraft
**today**, counted from the highest resistance: `HIGH` when it is the highest,
`#2 OF 4` when one other is higher, and so on. It needs two other packs flown
today with a reading, because against one the order is a coin toss. A pack
flown twice today counts once, as its latest reading. Rows dated 1970 — a
radio whose clock was never set — are never ranked.

**`RISING`, in amber, takes the place of the ranking** when the pack reads
well above its own history:

```
PACK 4  IR 2.6 mOhm  LAST 1.9  RISING
```

It compares only against the same pack's earlier flights that were **no
harder than this one** — an average current at most 1.2× this flight's —
because a gentle flight reads higher and would otherwise look like a tired
pack. It needs at least two such flights, takes the median of the last six,
and fires when this reading is 1.3× that or more. Run over a real log of 75
readings, it fired once: an M2 V3 pack that went from 8.2 and 7.2 to 14.0.

Same-day, because the figure drifts with temperature and the day while the
order of packs holds: one aircraft's whole set can read higher together on a
cool morning. Checked against a charger's IR test on five 12S packs, the widget
put them in the same order, reading about 1.8× lower in absolute terms.

It is a prompt, not a verdict — there is deliberately no "replace this pack".
No pack in the logs this was built from has failed yet, so there is nothing to
say where such a line would sit. Two things move a pack's figure that are not the
pack: a gentle flight reads higher than a hard one (fewer big current swings
to fit), and a worn plug counts as resistance. And it is only as good as the
**Pack** number — set it before each flight.

## Time remaining

Set **Time Timer** in the widget settings to 1, 2 or 3 and ZelionDash drives
that EdgeTX timer with the predicted seconds of flight left. 0 is off.

Only the timer's *running value* is written. Its name, countdown voice, minute
calls and haptic stay yours, configured on the timer page — so the radio
announces the countdown in your own language, with your cadence, and the number
shows up on the header bar and every telemetry screen rather than only here.

Voltage is a late signal on an electric heli: sag under load dominates, so the
cell alert fires when you are already most of the way through the pack.
Consumed capacity is the early, linear one.

**It does not need to know your pack size.** Capacity used is a real number of
mAh and battery percent is the fraction still in there, so the remainder
follows from the two — 580 mAh gone with 42% showing implies 420 mAh left. That
matters when the same radio flies a 400 mAh 2S and a 12S 700: a pack size
configured once is a pack size that is wrong next time you change battery.

**Pick a timer you are not already using.** Only the running value is written,
so the timer's own settings survive — but the number becomes this estimate, and
a timer you had counting down from 5:00 stops being that timer. The sensor map's
`flight` row shows which one is being driven (`FLYING, from telemetry -> T3`),
so a wrong choice is visible on the ground rather than in the air.

The estimate reaches zero at a reserve rather than at a flat pack. Default 20%;
change it with `reservePct` in `sensors.cfg`.

The reserve can belong to one helicopter rather than to the radio. Written in
`[battery]` it applies everywhere, which is usually what a pack setting means;
written in a model, `[cells:N]` or craft section it applies to that aircraft
only, resolving down the same chain as the sensor bindings with the most
specific winning. This matters on a mixed fleet: measured against where a pilot
actually lands, the same 3.80 V rested cell is about 45% on a 6S 2200 and about
41% on a 2S micro, so one radio-wide figure is short on one helicopter or early
on the other. The other `[battery]` settings scope the same way.

The countdown **survives a landing**. Land with pack left, launch again, and it
carries on from where it stopped rather than starting over — because EdgeTX
announces a threshold as a timer walks down through it and will not speak one
it has already passed. Rebuilding the estimate from scratch made the timer jump
back up, and the second flight of a pack counted down in silence.

A **pack change** wipes it, detected two ways: the flight controller's consumed
figure opening lower than the last flight closed at, and a pack reading over
95%, which cannot be the one you just landed on. With no estimate the timer is
written as **zero** rather than left alone — leaving it alone leaves the
previous pack's number sitting there looking live.

It refuses to answer rather than guess — in the first seconds of a flight,
off a pack too full for the arithmetic to mean anything, or with no capacity or
percent sensor. The `flight` row on the sensor map says which. It also only
ever falls: an estimate that climbs while you fly reads as broken, and EdgeTX
announces a countdown by watching thresholds, so a value drifting back up over
60 would say "one minute" twice.

## Flight log

**Log Flights** is on by default. One CSV line per flight, written once, when
the flight ends:

```
date,time,model,seconds,max_rpm,min_cell,min_pack,max_amps,max_esc_c,used_mah,end_pct,start_pack,start_cell,avg_amps,min_lq,ir_mohm,pack,end_pack,end_cell,craft
2026-08-05,14:14:09,>Rotorflight,245,1850,3.58,44.10,88.0,71,1240,22,50.20,4.18,44.6,88,3.4,2,45.40,3.78,GOBLIN 700
```

### `model` is the radio; `craft` is the helicopter; `cells` tells the rest apart

`model` is the EdgeTX model slot. `craft` is what the **flight controller**
calls the aircraft, read from RF Tool, and it is blank when there is no RF Tool
or no link.

They are the same thing only on a radio that keeps one model per aircraft. A
radio set up with one model and the configuration held on the flight
controllers — deliberately, so that several model slots cannot drift apart —
has a constant `model` and a `craft` that changes with whatever is powered up.
There, `craft` is the only column that says which helicopter flew.

Both are recorded. `model` has meant "the radio's model slot" for every row
already written, and quietly redefining a column is how a log stops being
comparable with itself.

Not every flight controller publishes a name. Rotorflight does; OMPHOBBY's
OSF03 has no provision for one, so those aircraft arrive anonymous — and on one
model slot, anonymous means indistinguishable. What they do bring is a **cell
count**, logged as `cells`, and a fleet whose unnamed aircraft differ in cells
is separable by it. Name them in `sensors.cfg`:

```ini
[cells:3]
craftName = Omphobby M2 V3

[cells:2]
craftName = Omphobby M1 V3
```

That name goes into `craft` exactly as a reported one would. Where both exist
the **reported name wins** — a name is a fact and a cell count is an inference,
which is what separates two aircraft that share a cell count but report
different names.

A pack's identity is `craft` (or `model`, where nothing names it) plus `pack`.
So on a one-model radio, give every physical pack a number that is unique
across the whole fleet rather than restarting at 1 per aircraft.

### The row is written 45 seconds after you land

`end_pack` and `end_cell` are the **rested** voltages after the flight, and a
pack straight off a hard one reads low and climbs for a minute. Read at the
landing they would not be rested voltages at all, so the record is formatted
when the rotor stops and held back until the pack has recovered.

**A three-note chime says the row is on the card.** That is the point of it:
this is the one place the widget trades reliability for data, and a radio
switched off inside that window loses the flight. Everything else is handled —
telemetry dropping, the pack being unplugged, the next flight starting — but a
power switch cannot be caught. The sensor map shows `HOLDING - keep power on`
while it waits.

The tone is synthesised rather than played from a file, for the same reason
nothing else here ships a `.wav`: which system sounds exist depends on the
firmware build and the installed language pack, and a confirmation that is
silent on somebody's radio is worse than none.

When the row has to go early — the pack unplugged, the next flight started —
the flight is still written in full and those two columns are left **blank**.
A voltage read seconds after a landing is several hundredths below a settled
one and indistinguishable from it in the column, and this column exists to
calibrate the reserve against a voltage.

`ir_mohm` is the pack's measured internal resistance — see **Pack resistance**
below. `pack` is which pack was fitted, from the **Pack** widget option, and it
is blank when you have not said. Together with `model` it is a pack's identity:
pack 2 on the M7R and pack 2 on the micro are two different packs, and nothing
in telemetry can tell any of them apart. Five packs were flown on one afternoon
and the log could not attribute a single flight, which makes a resistance trend
an average over whichever packs happened to fly that day.

`start_pack`, `start_cell`, `avg_amps` and `min_lq` are collected rather than
displayed. `start_pack` and
`start_cell` are the **resting** voltages, sampled while disarmed and frozen at
arm — not read at the moment of arming, because with rotor-based arming the
head is already turning by then and a voltage under load is the one thing
they'd be useless as. Together with `avg_amps` they are what a pack-health
trend would eventually be built from; `min_lq` is the worst link quality of the
flight, which is otherwise thrown away every time you land.

Nothing reads them yet. They are here because they cannot be recovered
afterwards: a flight flown before the column existed is a row that will always
be blank, and a trend needs flights behind it before it is worth building on.

Columns are only ever appended, never reordered or removed, and a log written
by an earlier build is widened in place rather than abandoned.

It lands at **`/LOGS/zeliondash.csv`**, next to EdgeTX's own telemetry logs,
opens in any spreadsheet, and keeps the most recent 200 flights. That location
survives reinstalling the widget, which the widget's own folder does not.

If `/LOGS/` cannot be written it falls back to the widget folder rather than
losing the flight. Either way the sensor map's `-- FLIGHT LOG --` line shows
the path actually in use.

Note that "SD card" is the wrong word for any of this: EdgeTX presents one path
namespace whether the radio's storage is a card or internal flash, and a Lua
script cannot tell the difference. To get the file off, put the radio into USB
storage mode, or browse to it on the radio itself. A missing reading is left blank rather than
written as zero, because a column of zeroes that were really "no sensor"
averages into a lie.

Anything under 20 seconds is not logged — that is a spool-up test, not a
flight.

### If a switch is round the wrong way

EdgeTX reports a two-position switch as `-1024` and `+1024`, and nothing in the
value says which end you call "armed" — that depends on how the switch is
mounted. The widget assumes the positive end. If yours is the other way round,
turn on **Arm Invert** (or **Hold Invert**) in the widget settings.

Both are worth getting right, and both fail silently:

- A reversed **arm** switch reads as armed whenever you think it's off. It runs
  the flight timer on the bench, and logs a "flight" the moment you switch off.
- A reversed **hold** switch silences the alerts and freezes the peaks for the
  entire flight, while looking exactly like a working one.

The sensor map shows `arm source switch (inv)` when the arm switch is
inverted, so the two cases don't look identical.

A flight starts and ends from the flight controller's ARM flags where they
exist. Where they do not, ZelionDash falls back to the **Arm Switch** option
if you have set one, and failing that to the rotor itself: above 250 rpm is a
flight, and it ends five seconds after the head drops below 100. That last
fallback is what makes the log, the flight timer and the session peaks work on
a non-Rotorflight stack.

### A row that is not readable is moved, not deleted

The log rewrites the whole file on every flight, so a radio that loses power
mid-rewrite can leave fragments of the old bytes in the middle of it. One such
row is enough to stop a spreadsheet opening the file.

Those rows are moved to `zeliondash.bad.csv` beside the log, and the move
happens **before** the log is rewritten without them — if that file cannot be
written, the row stays exactly where it is. Nothing is deleted: a row that
looks like garbage is still the only trace of that flight, and which trade to
make with it is yours rather than the widget's. The sensor map says when rows
have been set aside and names the file holding them.

Only a control character marks a row as unreadable, because that is the whole
signature of an interrupted write. Width does not: columns are only ever
appended, so a record written by an older build is narrower than today's header
and is still that flight.

### A log the widget cannot read is left alone

Editing the log in a spreadsheet is fine. A byte-order mark (Excel's "CSV
UTF-8"), quotes around the column names, stray spaces and Windows line endings
are all read as the same header.

If the first line is still not a header ZelionDash wrote, or the file is too
big to read whole (over 64 KB, which a healthy 200-flight log never is), the
log is **not rewritten**. The flight goes into `zeliondash.held.csv` beside it,
and the sensor map's FLIGHT LOG row says why. Fix the log, then copy any held
rows back into it by hand.

Every rewrite also leaves the previous version beside the log as
`zeliondash.csv.bak`, so the last landing can always be undone. A
`zeliondash.bad.csv` past 32 KB is renamed to `zeliondash.bad.1.csv` (then `.2`
and so on) and a fresh one started.

## Rotorflight RF Tool integration (optional)

If Rotorflight's **RF Tool** widget is installed, ZelionDash uses it for three
things telemetry alone cannot provide:

- **Flight count and total airtime from the flight controller itself**, rather
  than a counter kept on the radio's storage. The FC's numbers match what
  Configurator reports and don't diverge when you fly the same heli with a
  second radio. Requires MSP API 12.9 or newer.
- **Flight controller connection state**, shown in the footer (`RF2 LINKED` or
  `RF2 DISCONNECTED`) and on the sensor map. This is RF Tool's handshake with
  the flight controller, not the radio link, so it never sounds the link
  alert: that comes from link quality alone. A flight controller that is not
  Rotorflight reads `RF2 DISCONNECTED` while flying perfectly well.
- **Why arming is refused**, when the model does not send the `ARMD` sensor —
  see [Why it will not arm](#why-it-will-not-arm).

This is entirely optional — with RF Tool absent the dashboard is fully
functional and says nothing about it. Flight controller data is requested only
when the link connects and after each landing, never per frame, so it costs
almost no telemetry bandwidth.

## Configuring sensor names

Sensor discovery is automatic and usually needs no configuration. If your model
publishes a sensor under an unusual name, override it in:

```
/WIDGETS/ZelionDash/sensors.cfg
```

```ini
# Applies to all models
[*]
escTemperature = Tesc

# Just this model, matched against the model name in EdgeTX
[Goblin 700]
escTemperature = Tmp1
headspeed      = MyRPM
```

A model's own section wins over `[*]`. Section names are case-insensitive.
Unknown role names are reported at the bottom of the diagnostics screen rather
than silently ignored, so a typo is visible. See `docs/sensors.cfg.example` for
the full list of role names.

A missing config file is entirely normal — everything auto-detects.

### The radio allows 60 telemetry sensors per model

That is EdgeTX's cap, not the widget's, and it is worth knowing because a model
that has reached it stops accepting new ones — quietly, at the point where you
are re-discovering telemetry and expecting the list to grow. Rotorflight
publishes a lot of sensors, so a full list is closer than it sounds.

The widget reads all 60 slots, so nothing on the radio is out of its reach, and
binding a sensor by name does not walk the list at all. The cap only bites when
the sensor you wanted was never created. If a role stays unbound and the
diagnostics screen shows nothing to bind it to, the fix is on the radio rather
than in `sensors.cfg`: delete the sensors you do not use and re-discover.

## Development

Requires Lua 5.4 on the desktop (`apt install lua5.4`).

```sh
lua5.4 tools/build.lua    # src/*.lua  ->  dist/WIDGETS/ZelionDash/main.lua
lua5.4 tests/run.lua      # run the test suite
tools/make_screens.sh     # redraw docs/screens/*.png from the code
```

The screenshots are generated, not photographed: `tools/dump_screen.lua` builds
a real screen through the widget's own layout against the LVGL mock and dumps
every object, and `tools/render_screen.py` draws that dump at true resolution
with EdgeTX's own font line heights. Rerun it after any layout change, or the
pictures in this README start lying. Needs `python3` with Pillow.

### Layout

```
src/       widget sources, one file per layer
tools/     build script, desktop EdgeTX mock, module loader
tests/     test suite (runs against both src/ and the built artifact)
dist/      the deployable widget - copy this to the radio
docs/      a ready-to-install sensors.cfg, and the full reference
```

`src/` is modular for development; `tools/build.lua` concatenates it into a
single `main.lua` for the radio, because EdgeTX's multi-file loading is fiddly
enough that every widget of this size ships as one file.

### Architecture

Seven layers, each talking only to its neighbours:

1. **Host adapter** (`host.lua`) — the only code that touches EdgeTX directly.
   Absorbs firmware differences, and lets everything above it run on a desktop
   against `tools/mock_edgetx.lua`.
2. **Sensor resolver** (`roles.lua`, `config.lua`, `sensors.lua`) — binds
   abstract roles to whatever sensors this model actually has.
3. **State model** (`state.lua`) — current values, session extremes, validity,
   arm detection, flight timing.
4. **Alert engine** (`alerts.lua`) — decides when a condition is worth
   interrupting the pilot for. Hysteresis, repeat timers and a settle window,
   because the only way an alert system fails in practice is by becoming noise.
5. **Layout engine** (`layout.lua`, `theme.lua`) — screen geometry as pure
   arithmetic. Two density classes rather than one scaled layout, because the
   targets are different shapes and EdgeTX fonts do not scale continuously.
6. **Renderer** (`dashboard.lua`) — retained-mode LVGL. Objects are created
   once; each frame writes only the properties whose values changed.
7. **Persistence** (`flightlog.lua`) — one CSV line per flight, written once at
   landing. Flight count also comes from the flight controller when RF Tool is
   available.

Two rules run through all of it:

- **A missing sensor and a sensor reading zero must never look the same.**
  Every value carries a validity flag, and readings outside a plausible range
  are rejected rather than displayed.
- **Fail loud, not silent.** An unresolvable sensor, a bad config line, or a
  failed write is shown on screen rather than swallowed. Harder than it sounds:
  three separate silent failures cost one flight record between them, and each
  only became visible once the previous was fixed.

## See also

**[ZelionPerf](https://github.com/gcholdingscorporation/zelionperf)** — a
frame-rate analyser for the EdgeTX UI, which began here and now lives in its
own repository. If this dashboard, or any other widget, is costing you frames,
that is the tool that will tell you so and measure what removing it buys.

## Credits and references

No code from any project below is used here. Everything was written from
scratch; these are the sources the behaviour was checked against, which is a
different and — for a widget that runs unattended with a helicopter in the air
— more important kind of debt.

### Dashboards that shaped the design

- **KRC Dashboard** — Ben Ke and Thanh Tieu, adapted by Bert Krammer. The
  prior art for a full-screen heli telemetry widget on EdgeTX.
- **StacyDash** — Kyle Stacy. The session min/max convention throughout this
  dashboard is StacyDash's idea: a peak that happened while you were looking at
  the helicopter is still on the screen when you look down.
- **KSE Dashboards** — Kyle Stacy. Five ideas in 1.17.0 came from comparing
  against it: a hold switch that wants proof the rotor has stopped, a
  last-flight recap, the PID and rate banks in the header, the profile as a
  drop-down, and naming why arming is refused. Ideas only; no code was copied.

### EdgeTX

Read from the [EdgeTX source](https://github.com/EdgeTX/edgetx) at v2.11,
because the Lua API reference does not go deep enough in the places that
actually broke things:

- `radio/src/lua/api_model.cpp` — `model.setTimer`'s real field list, and the
  fact that its `value` field writes `timersStates[idx].val`, the *running*
  value. That single detail is what makes an EdgeTX timer drivable from a
  script, and it is what the time-remaining feature is built on.
- `radio/src/gui/colorlcd/fonts.h`, `radio/src/fonts/CMakeLists.txt` — font
  flags are an **enumerated index, not a bitfield**. `XXLSIZE + BOLD` is index
  7, past the end of a 7-entry table, and puts the radio into emergency mode.
- `radio/src/fonts/lvgl/{lrg,std,sml}/lv_font_en_*.c` — the real line heights
  per font set, which `tools/render_screen.py` draws with so the generated
  screenshots are the size the radio actually produces.
- The `string` library is registered as a plain table with no metatable, so
  `s:gsub(...)` raises on the radio while working everywhere else. There is a
  build-time scan for it in `tests/test_build.lua` because nothing else catches
  it.
- FatFs result codes behind `mkdir` (0 OK, 6 invalid path, 8 exists), and
  `io.open` raising rather than returning nil for a path inside a directory
  that does not exist.

### Rotorflight

Read from the [Rotorflight source](https://github.com/rotorflight):

- `src/main/sensors/smartfuel.c` — the Smart Fuel state-of-charge modes
  (OFF / VOLTAGE / CURRENT / COMBINED) and the sigmoid used in VOLTAGE mode.
  The widget's own fallback curve is deliberately the same one, so the number
  reads the same whether the flight controller computed it or the widget did.
- Governor state codes 0–9 (`OFF`, `IDLE`, `SPOOLUP`, `RECOVERY`, `ACTIVE`,
  `THR-OFF`, `LOST-HS`, `AUTOROT`, `BAILOUT`, `BYPASS`).
- The CRSF custom telemetry sensor set, including `Bat%` at sensor id 0x1014,
  `ARMD` (91), `PID#` (95) and `RTE#` (96). The profile numbers are sent
  1-based, as Configurator shows them.
- `src/main/fc/runtime_config.c` — the arming-disable flag names, bits 0–26,
  and `ARMSWITCH` (bit 26) meaning the switch is on while arming is refused.
- **RF Tool** and its `rf2` global — `registerWidget`, `useApi`, `apiVersion`,
  `modelName` — with `MSP_FLIGHT_STATS` requiring MSP API 12.09 or newer.
  Rotorflight's own `RfStats` example widget is the model for how a third-party
  widget is expected to register.

### Protocol

- **CRSF / ExpressLRS** telemetry frame and sensor naming conventions, which
  are what the role resolver's candidate names are drawn from.

## Licence

[MIT](LICENSE). Use it, change it, ship it — the widget is written from scratch
and carries no third-party code, so nothing here is copyleft by inheritance.

The **Zelion Power** name and the logo files under `assets/` and
`dist/WIDGETS/ZelionDash/` are brand marks rather than code, and the licence
above is not permission to use them to identify your own work. Fork the widget
freely; swap the branding if you publish the fork.
