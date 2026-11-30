#!/bin/sh
# Redesigned/ContextMenu/MenuTidy.m on the rows of real Spotify sheets (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/Redesigned/ContextMenu" build_app MenuTidyHarness pw.taurus.menutidyharness "" "Redesigned/ContextMenu/MenuTidy.m"
