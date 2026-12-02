#!/bin/sh
# What came over from the Taurus 2 fork, in an app of its own (see main.m): Local Canvas's store, Flashlight sync's tie to
# playback and the 3D Themes hooks.
. "$(dirname "$0")/../common.sh"
build_app ForkFeaturesHarness pw.taurus.forkfeaturesharness \
    "Shared/Flashlight/FlashlightPlayback.x Shared/Themes3D/SGThemes3DHook.x" "Shared/SGRLocalCanvasStore.m"
