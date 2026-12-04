#!/bin/sh
# Vesper's mark and pixel art (Settings/SGVesperArt.m) drawn as a page would show them (see main.m).
. "$(dirname "$0")/../common.sh"
build_app VesperArtHarness pw.taurus.vesperartharness "" "Settings/SGVesperArt.m"
