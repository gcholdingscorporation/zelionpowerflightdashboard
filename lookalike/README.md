# ZelionShow — a picture of ZelionDash in flight

A separate EdgeTX widget that looks like ZelionDash mid-flight on an M7R and
does nothing else. It reads no telemetry, no switches and no sensors: the
screen is a set of PNG tiles cut from ZelionDash's real layout, with made-up
numbers. Use it for a display radio, photos or a stand.

It is **not** part of the ZelionDash release. The release zip is built from
`dist/WIDGETS` only, and nothing here is under `dist/`.

![ZelionShow on a TX16S](preview/800x480.png)

## Install

Copy `lookalike/WIDGETS/ZelionShow` to `/WIDGETS/ZelionShow` on the SD card,
then add the **ZelionShow** widget to a screen with the **Full Screen** layout
(top bar and sliders off). Turn on **App mode** for that screen if your EdgeTX
has it: one long press then goes straight to full screen with no menu.

## The menu and the lock

In full screen, tap the screen (or press the wheel) to open the menu:

| Button | What it does |
|---|---|
| LOCK SCREEN | Taps and keys stop doing anything, including opening this menu. |
| UNLOCK SCREEN | Back to normal. |
| CLOSE | Closes the menu. |

While locked, hold a finger on the **top-left corner for 2 seconds** to bring
the menu back.

What EdgeTX allows (read in the v2.12.0 source, not yet tried on a radio):

- In full screen, SYS, MDL, TELE, PAGE, short RTN and the wheel all go to the
  widget, so no radio menu opens from them, locked or not.
- **Holding RTN always leaves full screen.** That is EdgeTX's own code and a
  widget cannot stop it. Leaving full screen clears the lock.
- A widget cannot put itself into full screen. App mode is the shortest way in.
- Outside full screen the radio owns every touch and key.

## Changing the picture

`lookalike/make.sh` re-renders the pictures from the current ZelionDash layout
and re-cuts the tiles. The numbers are in `lookalike/tools/dump_flying.lua`.

For a pixel-exact copy with the radio's own fonts, take a screenshot of the
real ZelionDash on the radio, convert it to PNG, and cut it:

```sh
python3 lookalike/tools/tile.py shot.png lookalike/WIDGETS/ZelionShow/img/800x480 4 2
```

Tiles stay under 320×180 pixels each. A larger PNG once drew as corrupted
scanlines on a TX16S Mk3, so the screen is never loaded as one 800×480 file.

## Tests

```sh
lua5.4 lookalike/tests/run.lua
```
