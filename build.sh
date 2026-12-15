#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=OpenDictation.app/Contents
# Keep the existing binary and its macOS privacy grants on no-op builds.
binary="$app/MacOS/OpenDictation"
if [[ -x "$binary" && -z "${CODE_SIGN_IDENTITY:-}" ]] && codesign --verify --strict OpenDictation.app 2>/dev/null; then
  changed=false
  for input in Sources/*.swift Info.plist scripts/icon.swift; do
    if [[ "$input" -nt "$binary" ]]; then changed=true; break; fi
  done
  if [[ "$changed" == false && "${FORCE_REBUILD:-0}" != 1 ]]; then
    echo "OpenDictation is up to date."
    exit 0
  fi
fi
mkdir -p "$app"/{MacOS,Resources} .build/AppIcon.iconset
cp Info.plist "$app/"
if [[ ! -f "$app/Resources/AppIcon.icns" || scripts/icon.swift -nt "$app/Resources/AppIcon.icns" ]]; then
 swift scripts/icon.swift
 iconutil -c icns .build/AppIcon.iconset -o "$app/Resources/AppIcon.icns"
fi
swiftc -O -whole-module-optimization -target "$(uname -m)-apple-macos14" Sources/*.swift -o "$app/MacOS/OpenDictation"
codesign --force --sign "${CODE_SIGN_IDENTITY:--}" OpenDictation.app
codesign --verify --strict OpenDictation.app
