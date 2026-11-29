#!/bin/sh
set -e
# The player's header row alone: Redesigned/Player/PlayerHeader.x with the real Core and the Kit's glass, on a
# mock of Spotify's HeaderElementsUnit. SRC may point at another checkout of tweak/Sources (an older commit, to
# see a bug before its fix).
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=${OUT:-$HERE/build}
rm -rf "$OUT/gen" "$OUT/HeaderHarness.app"; mkdir -p "$OUT/gen" "$OUT/HeaderHarness.app"

"$THEOS/bin/logos.pl" -c generator=internal "$SRC/Redesigned/Player/PlayerHeader.x" > "$OUT/gen/PlayerHeader.m"

SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target arm64-apple-ios17.0-simulator -fobjc-arc -g -O0 \
    -I"$SRC" -I"$SRC/Redesigned/Player" -I"$SRC/Redesigned/Kit" -isysroot "$SDK" \
    -Wno-deprecated-declarations \
    "$HERE/main.m" "$HERE/stubs.m" "$OUT/gen/PlayerHeader.m" \
    "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGViewTree.m "$SRC"/Core/SGGlass.m \
    "$SRC"/Core/SGFlagForce.m "$SRC"/Core/SGUIMode.m \
    "$SRC"/Redesigned/Kit/SGRTokens.m "$SRC"/Redesigned/Kit/SGRGlass.m "$SRC"/Redesigned/Kit/SGRRestyle.m \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$OUT/HeaderHarness.app/HeaderHarness"

cat > "$OUT/HeaderHarness.app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>HeaderHarness</string>
<key>CFBundleIdentifier</key><string>pw.taurus.headerharness</string>
<key>CFBundleName</key><string>HeaderHarness</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
  <key>UIApplicationSupportsMultipleScenes</key><false/>
</dict>
</dict></plist>
PLIST
echo "built $OUT/HeaderHarness.app"
