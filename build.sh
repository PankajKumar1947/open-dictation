#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
arch="$(uname -m)"
scripts/tinyasr.sh lib "$arch"
case "$arch" in arm64|aarch64) triple="aarch64-apple-darwin" ;; *) triple="$arch-apple-darwin" ;; esac
scripts/tinyasr.sh models
lib="$PWD/.build/vendor/tinyasr/lib/$triple/libtinyasr.a"
app=OpenDictation.app/Contents
# Keep the existing binary and its macOS privacy grants on no-op builds.
binary="$app/MacOS/OpenDictation"
if [[ -x "$binary" && -z "${CODE_SIGN_IDENTITY:-}" ]] && codesign --verify --strict OpenDictation.app 2>/dev/null; then
  changed=false
  for input in Sources/*.swift Info.plist scripts/icon.swift Vendor/tinyasr/include/tinyasr.h "$lib"; do
    if [[ "$input" -nt "$binary" ]]; then changed=true; break; fi
  done
  if [[ "$changed" == false && "${FORCE_REBUILD:-0}" != 1 ]] \
    && [[ -f "$app/Resources/Models/silero_vad.onnx" ]]; then
    echo "OpenDictation is up to date."
    exit 0
  fi
fi
mkdir -p "$app"/{MacOS,Resources/Models} .build/AppIcon.iconset
cp Info.plist "$app/"
cp Vendor/tinyasr/LICENSE "$app/Resources/TinyASR-LICENSE.txt"
for pack in $(scripts/tinyasr.sh packs); do
  src=".build/vendor/tinyasr/models/$pack.tzf"
  dst="$app/Resources/Models/$pack.tzf"
  if [[ ! -f "$dst" || "$src" -nt "$dst" ]]; then cp "$src" "$dst"; fi
done
vad=".build/vendor/tinyasr/models/silero_vad.onnx"
if [[ ! -f "$app/Resources/Models/silero_vad.onnx" || "$vad" -nt "$app/Resources/Models/silero_vad.onnx" ]]; then
  cp "$vad" "$app/Resources/Models/silero_vad.onnx"
fi
if [[ ! -f "$app/Resources/AppIcon.icns" || scripts/icon.swift -nt "$app/Resources/AppIcon.icns" ]]; then
 swift scripts/icon.swift
 iconutil -c icns .build/AppIcon.iconset -o "$app/Resources/AppIcon.icns"
fi
swiftc -O -whole-module-optimization -target "$(uname -m)-apple-macos14" \
  -I Vendor/tinyasr/include Sources/*.swift "$lib" -o "$app/MacOS/OpenDictation"
codesign --force --sign "${CODE_SIGN_IDENTITY:--}" OpenDictation.app
codesign --verify --strict OpenDictation.app
