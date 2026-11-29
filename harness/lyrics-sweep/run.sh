#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
mkdir -p harness/lyrics-sweep/build
xcrun clang -fobjc-arc -O2 -Wall -Werror -Wno-deprecated-declarations -Wno-unused-function -Wno-unused-variable \
  harness/lyrics-sweep/main.m \
  -framework AppKit -framework AVFoundation -framework CoreMedia -framework CoreVideo -framework ImageIO \
  -framework Accelerate -framework CoreImage -framework CoreText -o harness/lyrics-sweep/build/test
harness/lyrics-sweep/build/test harness/lyrics-sweep/build