#!/bin/sh
# The update sheet of App/About/Update.m in an app of its own (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS='-DSG_VERSION="0.60.6.60"' build_app UpdateSheetHarness pw.taurus.updatesheetharness "" "App/About/Update.m Settings/SGVesperArt.m"
