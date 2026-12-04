#!/bin/sh
# Everything the workflow does on its one Mac, in the order that keeps the Mac busy: the tweak and TaurusFixes build in
# the background, a simulator boots meanwhile, and the harnesses run. What is timed is kept off a busy Mac: the lyrics
# sweep, whose frame rate follows how fast the Mac draws, runs first, before the build and the simulator start (it fell
# to 9 frames a second beside the build, and to 20 beside a booted simulator); the perf pair, which compares two runs
# of its own, and lockdrift, which plays a song on a clock, wait for the build to be done. Waiting for a Mac was most of a
# run's time, twice (one for the tests, one for the build), so there is one job now.
#
#     sh harness/ci.sh yes   # build and test
#     sh harness/ci.sh no    # build only (a commit already tested, or a [quick] release)
#
# Exits non-zero if the build or any check failed. The harnesses to run are named here.
set -u
TESTS=${1:-yes}
CHECKS="vesperart vesperlook singcontroller borrowed lockpassage lyricssave testvideo header drawer relaunch lockstar localmatch coverplaceholder menutidy libraryhide playglyph lcprompt dumprequest playercover testrunner forkfeatures forkedits testchannel teststrip:ready teststrip:hidden teststrip:running teststrip:ended teststrip:asking updatesheet spotifyrows listen tabbar settingsmerge"
# Timed against a clock, so run once the build is done: lockdrift's player clock ran 3.3 s behind beside the build.
TIMED="lockdrift lockwake perfbase perf"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
status=0

if [ "$TESTS" = yes ]; then
    echo "::group::lock screen lyrics sweep"
    sh "$HERE/lyrics-sweep/run.sh" || status=1
    echo "::endgroup::"
fi

( cd "$ROOT" && env -u MAKELEVEL gmake -C tweak FINALPACKAGE=1 && env -u MAKELEVEL gmake -C taurus-fixes FINALPACKAGE=1 ) \
    > "$ROOT/build.log" 2>&1 &
build=$!
echo "build started in the background (pid $build)"

if [ "$TESTS" = yes ]; then
    SIM=$(sh "$HERE/sim.sh") || exit 1
    export SIM
    # shellcheck disable=SC2086
    # 90 s each at most, not 30: the first app on a simulator just booted, on a Mac compiling, logged nothing in 30 s.
    # A harness ends as soon as it logs PASS or FAIL, so the limit only costs time when one hangs.
    LIMIT=90 RESULTS="$HERE/build/results/checks" sh "$HERE/test.sh" $CHECKS || status=1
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
    # shellcheck disable=SC2086
    LIMIT=60 RESULTS="$HERE/build/results/timed" sh "$HERE/test.sh" $TIMED || status=1
fi
exit $status
