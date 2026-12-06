#!/usr/bin/env bash
set -euo pipefail
# Ubuntu CI provides ImageMagick. Rasterize the original vector for home-screen installation.
if command -v magick >/dev/null; then tool=magick; else tool=convert; fi
for size in 192 512; do
  "$tool" -background '#FCFCFA' -density 144 public/brand/app-icon.svg -resize "${size}x${size}" "public/brand/app-icon-${size}.png"
done
