#!/bin/sh
# The lock screen's lyrics as passages (Shared/LockScreenLyrics/SGLyricsPassage.m), drawn and written for real; the
# end photo is a frame on a mock of the lock screen (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/Shared/LockScreenLyrics"
HARNESS_LDFLAGS="-framework AVFoundation -framework CoreMedia -framework CoreImage -framework CoreText -framework ImageIO"
build_app LockPassageHarness pw.taurus.lockpassageharness "" "Shared/LockScreenLyrics/SGLyricsPassage.m Shared/Lyrics/LyricsDownloadCore.m"
