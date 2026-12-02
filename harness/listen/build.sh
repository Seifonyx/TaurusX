#!/bin/sh
# Vesper's radio and podcast directories (Shared/Listen/VSDirectory.m) in an app of their own (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS='-DSG_VERSION="0.60.6.62"' HARNESS_LDFLAGS='-framework AVFoundation -framework CoreMedia' \
    build_app ListenHarness pw.taurus.listenharness "" "Shared/Listen/VSDirectory.m"
