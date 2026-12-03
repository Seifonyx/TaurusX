#!/bin/sh
# Vesper's look (see main.m): the display face, Home's graphite tiles and playing tile, the graphite glass, the dusk
# of Search and Library, the player's trace and its Lyrics card, run for real on stand-ins of Spotify's views.
. "$(dirname "$0")/../common.sh"
build_app VesperLookHarness pw.taurus.vesperlookharness "" \
    "Redesigned/Kit/SGRTokens.m Redesigned/Kit/SGRGlass.m Core/SGGlass.m Redesigned/Home/HomeTiles.m Redesigned/Player/PlayerTrace.m Redesigned/Kit/SGRDuskField.m Redesigned/Player/PlayerLyricsPeek.m Shared/Lyrics/KaraokeTiming.m Shared/Lyrics/LyricsShift.m Shared/AdBlock/Protobuf.m"
