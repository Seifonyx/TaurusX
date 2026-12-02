#!/bin/sh
# The test card and banner of App/TestRunner/TestRunner.m in an app of its own (see main.m), one scenario per look.
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/App/TestRunner" build_app TestStripHarness pw.taurus.teststripharness "" "App/TestRunner/TestRunner.m"
