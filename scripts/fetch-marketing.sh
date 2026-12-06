#!/usr/bin/env bash
set -euo pipefail
mkdir -p public/marketing
curl --fail --location --retry 3 --max-time 30 --silent --show-error 'https://images.pexels.com/photos/8398819/pexels-photo-8398819.jpeg?auto=compress&cs=tinysrgb&w=720' -o public/marketing/portrait-woman.jpg
curl --fail --location --retry 3 --max-time 30 --silent --show-error 'https://images.pexels.com/photos/8374263/pexels-photo-8374263.jpeg?auto=compress&cs=tinysrgb&w=720' -o public/marketing/portrait-man.jpg
for f in public/marketing/*.jpg; do
  test "$(file -b --mime-type "$f")" = image/jpeg
  test "$(wc -c < "$f")" -gt 1000
done
