#!/bin/sh
# App/TestRunner/TestRunner.m in an app of its own (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/App/TestRunner" build_app TestRunnerHarness pw.taurus.testrunnerharness "" "App/TestRunner/TestRunner.m"
