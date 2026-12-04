#!/bin/sh
# Shared/LockScreenLyrics/LyricsArtwork.x in the words look, with the harness as the lock screen and the phone's screen
# going off and on (see main.m). The screen's notice is the harness's own name, which it can set.
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/Shared/LockScreenLyrics -DSG_SCREEN_BLANKED_NOTICE=\"pw.taurus.lockwake.blanked\"" HARNESS_LDFLAGS="-framework MediaPlayer -framework AVFoundation -framework CoreMedia -framework CoreImage -framework CoreText -framework ImageIO" build_app LockWakeHarness pw.taurus.lockwakeharness \
    "Shared/LockScreenLyrics/LyricsArtwork.x" "Shared/Lyrics/LyricsShift.m Shared/LockScreenLyrics/SGLyricsPassage.m"
