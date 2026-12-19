Five additions, each one an idea from comparing ZelionDash with Kyle Stacy's
KSE Dashboards. Ideas only — no code was copied. Everything from 1.16.0 is still
there.

## The Hold Switch wants proof the rotor has stopped

Before, flicking the hold switch silenced every alarm and froze the MIN/MAX
figures, even in the air. Now the hold is only granted when the rotor is shown
to be stopped: headspeed below the flying threshold, or failing that the
governor at OFF or IDLE, or failing that the flight controller's ARM flag.
Refused, the bottom strip says why: `HOLD IGNORED: ROTOR TURNING` or
`HOLD IGNORED: NO ROTOR DATA`. A model with no telemetry at all still gets the
hold.

With the hold switch on, `THR-OFF` and `AUTOROT` no longer sound the governor
alert, since they are what a deliberate cut looks like. `LOST-HS` still does.

## Last-flight recap

After a landing the sensor map lists the flight under `-- LAST FLIGHT --`:
time, pack, headspeed and tail max, lowest cell and pack, peak and average
amps, peak watts, hottest ESC, mAh and % left, lowest BEC, worst LQ and IR. It
stays until the next landing.

## PID and rate banks in the header

`PID 2 / RTE 1` beside the timer (`P2 / R1` on a TX15), from Rotorflight
sensors `PID#` (95) and `RTE#` (96). Turn them on in Rotorflight's telemetry
sensor list if your model does not already send them.

## Profile is a drop-down

Auto / Rotorflight / OMPHOBBY OSF03 by name, instead of 0 / 1 / 2.
**After upgrading, the Profile setting reads Auto once.** If you had set it by
hand, set it again.

## Why it will not arm

With the arm switch on and the flight controller refusing, the bottom strip
names the reason, e.g. `NO ARM: THROTTLE, GOVERNOR`. It reads Rotorflight's
`ARMD` sensor (91) when the model sends it, or asks RF Tool once a second while
disarmed if it is installed.

## Also

- The sensor map's waiting line during the 45-second landing hold is now
  `HOLDING - keep power on`, short enough not to be cut off.
- The timer in the header is centred in a fixed box.

## Install

`ZelionDash-1.17.0.zip`, `WIDGETS` folder onto the card, **delete `main.luac`**.

`sensors.cfg` is yours and is never shipped; the reference config is in the zip
as `sensors.cfg.example`.
