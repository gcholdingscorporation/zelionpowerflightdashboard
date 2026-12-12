#!/bin/sh
# Rebuild ZelionShow's pictures from ZelionDash's real layout.
#
#   lookalike/make.sh
#
# Renders the dashboard mid-flight at both screen sizes through the same
# pipeline as docs/screens (tools/dump_screen.lua + tools/render_screen.py),
# keeps a full-size copy in lookalike/preview/, and cuts the tiles the widget
# draws into lookalike/WIDGETS/ZelionShow/img/. Needs lua5.4 and Pillow.
set -e
cd "$(dirname "$0")/.."
img=lookalike/WIDGETS/ZelionShow/img
mkdir -p lookalike/preview
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# width height cols rows - must match SETS in main.lua
for spec in "800 480 4 2" "480 320 2 2"; do
  # shellcheck disable=SC2086
  set -- $spec
  lua5.4 lookalike/tools/dump_flying.lua "$1" "$2" > "$tmp/s.txt"
  python3 tools/render_screen.py "$tmp/s.txt" "lookalike/preview/$1x$2.png"
  rm -rf "$img/$1x$2"
  python3 lookalike/tools/tile.py "lookalike/preview/$1x$2.png" "$img/$1x$2" "$3" "$4"
done

# The menu, drawn by the widget's own code over the picture.
for size in "800 480" "480 320"; do
  # shellcheck disable=SC2086
  set -- $size
  for state in open locked; do
    lua5.4 lookalike/tools/preview_menu.lua "$1" "$2" "$state" > "$tmp/m.txt"
    python3 lookalike/tools/preview_menu.py "lookalike/preview/$1x$2.png" \
      "$tmp/m.txt" "lookalike/preview/menu-$state-$1x$2.png"
  done
done
