A lighter widget. Nothing on the screen changes, nothing in the flight log
changes, and every feature from 1.15.0 is still there: the IR line, the landing
band, the link fix, the log safety from 1.14.1 and the SCREEN diagnostic.

## Less for the radio to load

`main.lua` is 130 KB instead of 306 KB. The comments that explain the code live
in the source on GitHub; the radio threw them away when it compiled the file
anyway, after reading every byte of them off the card. The build checks that the
shipped file compiles to exactly the same program as the commented one before it
will write it.

## Less work per frame

Measured on a desktop copy of the radio's Lua, with a real config, a 200-flight
log and a 44-sensor model, against EdgeTX's limit of 20,000 instructions for
one widget call:

| | 1.15.0 | 1.16.0 |
|---|---|---|
| Average frame in flight | 3,560 | 2,670 |
| Heaviest frame in flight | 9,900 | 6,100 |
| Heaviest frame just after the screen is built | 10,750 | 6,400 |
| Typical frame on the ground | 1,750 | 500 |
| Opening the sensor map | 12,500 | 12,500 |

How:

- **The sensor search and the sensor reading no longer share a frame.** The
  search for new sensors runs once a second at power-on, then every 15 seconds,
  and it used to land on top of a full reading of every sensor.
- **The screen is redrawn only when something new arrived.** Readings come in
  every 100 ms and the radio refreshes every 50 ms, so every other redraw was
  drawing the same screen again.
- **Six slow-moving readings are taken every half second instead of every
  100 ms:** ESC and MCU temperature, transmitter battery, cell count, ESC
  vendor and battery profile. Voltage, current, headspeed, BEC, arm state, ESC
  faults, link quality and RSSI are still read every time.

What you might notice: an ESC temperature can show up to half a second later
than before. Nothing else.

Screen speed (frames per second) is set by EdgeTX, not by the widget, so don't
expect it to change. What changes is how much of the radio's time the widget
uses.

## Install

`ZelionDash-1.16.0.zip`, `WIDGETS` folder onto the card, **delete `main.luac`**.

`sensors.cfg` is yours and is never shipped; the reference config is in the zip
as `sensors.cfg.example`.
