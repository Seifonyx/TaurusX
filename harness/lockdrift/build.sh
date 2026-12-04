#!/bin/sh
# Shared/LockScreenLyrics/LyricsArtwork.x with the harness as the lock screen (see main.m); the clips are stubs.m's.
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/Shared/LockScreenLyrics" HARNESS_LDFLAGS="-framework MediaPlayer -framework AVFoundation -framework CoreMedia -framework CoreImage -framework CoreText -framework ImageIO" build_app LockDriftHarness pw.taurus.lockdriftharness \
    "Shared/LockScreenLyrics/LyricsArtwork.x" "Shared/Lyrics/LyricsShift.m" "Shared/LockScreenLyrics/SGLyricsPassage.m"
