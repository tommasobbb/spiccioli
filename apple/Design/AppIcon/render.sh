#!/bin/sh
# Draws the app icon and writes every PNG of AppIcon.appiconset (macOS only: qlmanage, sips, swift; needs Node).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out="$here/../../App/Assets.xcassets/AppIcon.appiconset"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

node "$here/render.mjs" "$tmp" >/dev/null
for name in icon-light icon-dark icon-tinted icon-mac; do
    qlmanage -t -s 1024 -o "$tmp" "$tmp/$name.svg" >/dev/null 2>&1
done
# iOS icons must have no alpha channel.
for variant in light dark tinted; do
    swift "$here/opaque.swift" "$tmp/icon-$variant.svg.png" "$out/icon-$variant.png"
done
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$tmp/icon-mac.svg.png" --out "$out/mac-$size.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) "$tmp/icon-mac.svg.png" --out "$out/mac-$size@2x.png" >/dev/null
done
echo "AppIcon written to $out"
