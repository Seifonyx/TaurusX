#!/bin/sh
# Diagnostics/TestRunner.m in an app of its own (see main.m).
. "$(dirname "$0")/../common.sh"
build_app TestRunnerHarness pw.taurus.testrunnerharness "" "Diagnostics/TestRunner.m"
