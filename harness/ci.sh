#!/bin/sh
# Everything the workflow does on its one Mac, in the order that keeps the Mac busy: the tweak and TaurusFixes build in
# the background from the start, a simulator boots meanwhile, and the harnesses run; what is timed (the lyrics sweep,
# whose frame rate follows how fast the Mac draws, and the perf pair) waits for the build to be done, so it is not
# measured on a machine that is compiling: the sweep fell to 9 frames a second beside the build. Waiting for a Mac was most of a
# run's time, twice (one for the tests, one for the build), so there is one job now.
#
#     sh harness/ci.sh yes   # build and test
#     sh harness/ci.sh no    # build only (a commit already tested, or a [quick] release)
#
# Exits non-zero if the build or any check failed. The harnesses to run are named here.
set -u
TESTS=${1:-yes}
CHECKS="header drawer relaunch lockstar lockdrift localmatch coverplaceholder menutidy libraryhide playglyph lcprompt"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
status=0

( cd "$ROOT" && env -u MAKELEVEL gmake -C tweak FINALPACKAGE=1 && env -u MAKELEVEL gmake -C taurus-fixes FINALPACKAGE=1 ) \
    > "$ROOT/build.log" 2>&1 &
build=$!
echo "build started in the background (pid $build)"

if [ "$TESTS" = yes ]; then
    SIM=$(sh "$HERE/sim.sh") || exit 1
    export SIM
    # shellcheck disable=SC2086
    RESULTS="$HERE/build/results/checks" sh "$HERE/test.sh" $CHECKS || status=1
fi

wait $build
built=$?
echo "::group::build log"
cat "$ROOT/build.log"
echo "::endgroup::"
if [ $built -ne 0 ]; then
    grep -E "error:" "$ROOT/build.log" | head -20
    echo "::error::the build failed"
    status=1
fi

if [ "$TESTS" = yes ]; then
    echo "::group::lock screen lyrics sweep"
    sh "$HERE/lyrics-sweep/run.sh" || status=1
    echo "::endgroup::"
    RESULTS="$HERE/build/results/perf" sh "$HERE/test.sh" perfbase perf || status=1
fi
exit $status
