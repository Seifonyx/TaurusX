#!/bin/sh
# Redesigned/Player/PlayerControls.x with two controls units of stand-ins (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/Redesigned/Player" build_app PlayGlyphHarness pw.taurus.playglyphharness "Redesigned/Player/PlayerControls.x" "Redesigned/Kit/SGRGlyph.m"
