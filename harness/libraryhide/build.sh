#!/bin/sh
# Redesigned/Library/LibraryHide.m on real collection views (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/Redesigned/Library" build_app LibraryHideHarness pw.taurus.libraryhideharness "" "Redesigned/Library/LibraryHide.m"
