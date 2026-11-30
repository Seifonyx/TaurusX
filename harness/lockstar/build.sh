#!/bin/sh
# Shared/AnimatedArtwork/LockScreenStar.x against MediaPlayer's real command center, with Spotify's song-change
# writes played on it (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/Shared/AnimatedArtwork" HARNESS_LDFLAGS="-framework MediaPlayer" build_app LockStarHarness pw.taurus.lockstarharness \
    "Shared/AnimatedArtwork/LockScreenStar.x" ""
