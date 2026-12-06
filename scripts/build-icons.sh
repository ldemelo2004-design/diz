#!/usr/bin/env bash
set -euo pipefail
for size in 192 512; do
  rsvg-convert -w "$size" -h "$size" public/brand/app-icon.svg -o "public/brand/app-icon-$size.png"
  test -s "public/brand/app-icon-$size.png"
done
