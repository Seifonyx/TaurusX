#!/bin/sh
# Sing's controller test as a CI harness (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-O1"
HARNESS_LDFLAGS="-framework AVFoundation -framework MediaPlayer -framework AudioToolbox"
# A link that fails names each missing symbol on an "error:" line, which the keeper's summary shows.
link_log=$(mktemp)
if ! (
build_app SingControllerHarness pw.taurus.singcontrollerharness "" \
    "Shared/Sing/SGSingAudio.m Shared/Sing/SGSingStream.m Shared/Sing/SGSingTimeline.m Shared/Sing/SGSingDSP.m Shared/Audio/SGAudioRingBuffer.m"
) > "$link_log" 2>&1; then
    cat "$link_log"
    grep -E '^ *"_[^"]+", referenced from|duplicate symbol' "$link_log" | sed 's/^ */error: link: /' | sort -u | head -20
    exit 1
fi
cat "$link_log"
