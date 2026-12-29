#!/bin/bash
# Build a standalone Universal disk image without touching the installed app.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/tinyasr.sh models
mkdir -p .build
work=$(mktemp -d "$PWD/.build/package.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
stage="$work/stage"
app="$stage/OpenDictation.app"
binary="$app/Contents/MacOS/OpenDictation"
mkdir -p "$app/Contents/"{Resources/Models,MacOS} "$work/.build/AppIcon.iconset"
cp Info.plist "$app/Contents/"
cp Vendor/tinyasr/LICENSE "$app/Contents/Resources/TinyASR-LICENSE.txt"
for pack in $(scripts/tinyasr.sh packs); do
  cp ".build/vendor/tinyasr/models/$pack.tzf" "$app/Contents/Resources/Models/"
done
cp .build/vendor/tinyasr/models/silero_vad.onnx "$app/Contents/Resources/Models/"
icon="$PWD/scripts/icon.swift"
(cd "$work" && swift "$icon" && iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns")
for arch in arm64 x86_64; do
  triple="$arch-apple-darwin"
  [[ "$arch" == arm64 ]] && triple="aarch64-apple-darwin"
  scripts/tinyasr.sh lib "$arch"
  swiftc -O -whole-module-optimization -module-name OpenDictation -target "$arch-apple-macos14" \
    -I Vendor/tinyasr/include -file-prefix-map "$PWD=." Sources/*.swift \
    ".build/vendor/tinyasr/lib/$triple/libtinyasr.a" -o "$work/$arch"
done
lipo -create "$work/arm64" "$work/x86_64" -output "$binary"
architectures=$(lipo -archs "$binary")
for arch in arm64 x86_64; do
  [[ " $architectures " == *" $arch "* ]] || { echo "Missing $arch" >&2; exit 1; }
done
codesign --force --sign - "$app"
codesign --verify --deep --strict --all-architectures "$app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname OpenDictation -srcfolder "$stage" -fs HFS+ -format UDZO "$work/OpenDictation.dmg"
hdiutil verify -quiet "$work/OpenDictation.dmg"
mv "$work/OpenDictation.dmg" .build/
(cd .build && shasum -a 256 OpenDictation.dmg > OpenDictation.dmg.sha256 && cat OpenDictation.dmg.sha256)
