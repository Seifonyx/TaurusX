#!/bin/sh
# The features taken from other players (see main.m): Speed, pitch and reverb's presets, a song's lyrics timing, the
# sung line in the playing bar, run for real on stand-ins of Spotify's views.
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/Shared/Player -I$SRC/Redesigned/NowPlayingBar"
build_app BorrowedHarness pw.taurus.borrowedharness "Shared/Player/SpeedPitchMenu.x" \
    "Shared/Player/SpeedPitchPresets.m Shared/Lyrics/LyricsShift.m Redesigned/Player/PlayerLyricsShift.m Redesigned/NowPlayingBar/BarLyricLine.m Redesigned/Player/PlayerLyricsPeek.m Redesigned/Kit/SGRTokens.m Shared/Lyrics/KaraokeTiming.m Shared/AdBlock/Protobuf.m"
