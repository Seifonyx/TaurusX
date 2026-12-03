#!/bin/sh
# Vesper's look (see main.m): the display face, Home's graphite tiles, the graphite glass and the player's trace, run
# for real on stand-ins of Spotify's views.
. "$(dirname "$0")/../common.sh"
build_app VesperLookHarness pw.taurus.vesperlookharness "" \
    "Redesigned/Kit/SGRTokens.m Redesigned/Kit/SGRGlass.m Core/SGGlass.m Redesigned/Home/HomeTiles.m Redesigned/Player/PlayerTrace.m"
