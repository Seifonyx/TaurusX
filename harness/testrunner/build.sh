#!/bin/sh
# App/TestRunner/TestRunner.m in an app of its own (see main.m), with the real freeze watch (Diagnostics/SGHangSampler.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/App/TestRunner -DSG_TESTRUNNER_CLOCK_HOOK" build_app TestRunnerHarness pw.taurus.testrunnerharness "" "App/TestRunner/TestRunner.m Diagnostics/SGHangSampler.m"
