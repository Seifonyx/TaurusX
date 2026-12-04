#!/bin/sh
# Saving lyrics for offline (Shared/Lyrics/LyricsDownload.m, LyricsSaved.m, LyricsOfflinePage.m) on stand-ins for
# Spotify's Web API and the lyrics loader (stubs.m); the end photo is the Saved Lyrics page (see main.m).
. "$(dirname "$0")/../common.sh"
build_app LyricsSaveHarness pw.taurus.lyricssaveharness "" \
    "Shared/Lyrics/LyricsDownload.m Shared/Lyrics/LyricsDownloadCore.m Shared/Lyrics/LyricsSaved.m Shared/Lyrics/LyricsOfflinePage.m Settings/SGVesperArt.m Settings/SGPage.m Settings/SGPageStyle.m Settings/SGModPage.m Settings/SGGlowSwitch.m Core/SGLog.m Core/SGPrefs.m Core/SGViewTree.m Core/SGFlagForce.m Core/SGUIMode.m"
