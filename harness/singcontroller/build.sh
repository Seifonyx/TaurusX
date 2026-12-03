#!/bin/sh
# Sing's controller test as a CI harness (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-O1"
HARNESS_LDFLAGS="-framework AVFoundation -framework MediaPlayer -framework AudioToolbox"
build_app SingControllerHarness pw.taurus.singcontrollerharness "" \
    "Shared/Sing/SGSingAudio.m Shared/Sing/SGSingStream.m Shared/Sing/SGSingTimeline.m Shared/Sing/SGSingDSP.m Shared/Audio/SGAudioRingBuffer.m"
