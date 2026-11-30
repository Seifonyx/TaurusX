#!/bin/sh
# The built libraries made ready to ship, after harness/ci.sh built them (run from the repository's root):
#   spotifyglass.dylib for Spotify.app/Frameworks: Substrate from the IPA's own bundle (what cyan does on injection), the
#     library's own name as Spotify loads it, re-signed after the changes;
#   TaurusX.dylib, the same library for LiveContainer's Tweaks folder (its own install name, so it never meets the
#     placeholder's), and spotifyglass-placeholder.dylib, which keeps the app's reference to spotifyglass.dylib satisfied.
# Used by the workflow's ci job and by the keeper (harness/keeper.sh).
set -eu
F=tweak/.theos/obj/spotifyglass.dylib
install_name_tool -change /Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate \
    @rpath/CydiaSubstrate.framework/CydiaSubstrate "$F"
install_name_tool -id @rpath/spotifyglass.dylib "$F"
ldid -S "$F"
ls -l "$F"
otool -L "$F" | head -4
otool -L "$F" | grep -q '@rpath/CydiaSubstrate' || { echo "::error::Substrate path not fixed"; exit 1; }

cp "$F" TaurusX.dylib
install_name_tool -id @rpath/TaurusX.dylib TaurusX.dylib
ldid -S TaurusX.dylib
xcrun -sdk iphoneos clang -arch arm64 -dynamiclib -miphoneos-version-min=15.0 \
    -install_name @rpath/spotifyglass.dylib -o spotifyglass-placeholder.dylib placeholder/placeholder.c
ldid -S spotifyglass-placeholder.dylib
ls -l TaurusX.dylib spotifyglass-placeholder.dylib
# TaurusFixes rides along in the same release (built by harness/ci.sh); the in-app update installs both.
ls -l taurus-fixes/.theos/obj/TaurusFixes.dylib
