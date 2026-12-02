#!/bin/sh
# App/TestRunner/TestChannel.m in an app of its own (see main.m), with GitHub played by the harness.
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/App/TestRunner" HARNESS_LDFLAGS="-framework Security" \
    build_app TestChannelHarness pw.taurus.testchannelharness "" "App/TestRunner/TestChannel.m"
