#!/bin/sh
# App/TestRunner/TestVideo.m in an app of its own (see main.m): a phone-sized screen recording is made here and shrunk.
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/App/TestRunner" HARNESS_LDFLAGS="-framework AVFoundation -framework CoreMedia -framework CoreVideo -framework ReplayKit -framework PhotosUI -framework UniformTypeIdentifiers" \
    build_app TestVideoHarness pw.taurus.testvideoharness "" "App/TestRunner/TestVideo.m"
