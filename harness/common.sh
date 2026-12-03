#!/bin/sh
# Shared by the small simulator harnesses (header, drawer, relaunch, perf): builds an app from the harness folder's
# own main.m and stubs.m (if any), the tweak's .x files run through Logos, and the tweak's .m files.
#
#     . "$(dirname "$0")/../common.sh"
#     build_app DrawerHarness pw.taurus.drawerharness "App/DrawerAddAccount.x" "Core/SGLog.m ..."
#
# SRC may point at another checkout of tweak/Sources (an older commit, to see a bug before its fix).
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=${OUT:-$HERE/build}

build_app() {
    name=$1 bundle=$2 xfiles=$3 mfiles=$4
    rm -rf "$OUT/gen" "$OUT/$name.app"; mkdir -p "$OUT/gen" "$OUT/$name.app"
    sources="$HERE/main.m"
    [ -f "$HERE/stubs.m" ] && sources="$sources $HERE/stubs.m"
    for f in $xfiles; do
        gen="$OUT/gen/$(basename "$f" .x).m"
        "$THEOS/bin/logos.pl" -c generator=internal "$SRC/$f" > "$gen"
        sources="$sources $gen"
    done
    for f in $mfiles; do sources="$sources $SRC/$f"; done
    SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
    # shellcheck disable=SC2086
    xcrun -sdk iphonesimulator clang -target arm64-apple-ios17.0-simulator -fobjc-arc -g -O2 ${HARNESS_CFLAGS:-} \
        -I"$SRC" -I"$SRC/Redesigned/Player" -I"$SRC/Redesigned/Kit" -I"$SRC/App/About" -isysroot "$SDK" \
        -Wno-deprecated-declarations \
        $sources \
        -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation ${HARNESS_LDFLAGS:-} \
        -o "$OUT/$name.app/$name" 2> "$OUT/clang.log" || {
        cat "$OUT/clang.log" >&2
        # The keeper's summary keeps "error:" lines: a link that fails says which symbols it missed.
        grep -E '^ *"_[^"]+", referenced from|duplicate symbol' "$OUT/clang.log" | sed 's/^ */error: link: /' | sort -u | head -20 >&2
        return 1
    }
    cat "$OUT/clang.log" >&2
    cat > "$OUT/$name.app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIdentifier</key><string>$bundle</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
  <key>UIApplicationSupportsMultipleScenes</key><false/>
</dict>
</dict></plist>
PLIST
    echo "built $OUT/$name.app"
}
