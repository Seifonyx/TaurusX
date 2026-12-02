#!/bin/sh
# The Taurus 2 fork's edits that can be checked on stand-ins: the lyrics page and the meaning sheet (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/Redesigned/Lyrics" build_app ForkEditsHarness pw.taurus.forkeditsharness "Redesigned/Lyrics/LyricsPage.x" "Redesigned/Lyrics/MeaningSheet.m"
