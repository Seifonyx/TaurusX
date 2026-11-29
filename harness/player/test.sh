#!/bin/sh
# Builds the player harness, runs each scenario named on the line on an iOS simulator, and fails unless every
# one of them logs "-- PASS". Screenshots and logs go to $OUT/results (default harness/player/build/results).
#
#     THEOS=$HOME/theos harness/player/test.sh header artwork
#
# SIM picks the simulator by UDID; without it, the first available iPhone on the newest iOS 26+ runtime is
# created and booted. Each scenario runs for up to $LIMIT seconds (default 30).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-$HERE/build}
LIMIT=${LIMIT:-30}
[ $# -gt 0 ] || set -- header

sh "$HERE/build.sh"
RESULTS="$OUT/results"
rm -rf "$RESULTS"; mkdir -p "$RESULTS"

if [ -z "${SIM:-}" ]; then
    RUNTIME=$(xcrun simctl list runtimes available -j | python3 -c '
import json, sys
rs = [r for r in json.load(sys.stdin)["runtimes"] if r.get("platform", "iOS") == "iOS" and r["isAvailable"]
      and int(r["version"].split(".")[0]) >= 26]
rs.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
print(rs[-1]["identifier"] if rs else "")')
    [ -n "$RUNTIME" ] || { echo "::error::no iOS 26+ simulator runtime"; xcrun simctl list runtimes; exit 1; }
    DEVICE=$(xcrun simctl list devicetypes -j | python3 -c '
import json, sys
names = [d["identifier"] for d in json.load(sys.stdin)["devicetypes"] if d["name"].startswith("iPhone") and "Pro" in d["name"] and "Max" not in d["name"]]
print(names[-1] if names else "")')
    SIM=$(xcrun simctl create harness "$DEVICE" "$RUNTIME")
    echo "simulator $SIM ($DEVICE, $RUNTIME)"
fi
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b
xcrun simctl install "$SIM" "$OUT/PlayerHarness.app"

failed=""
for scenario in "$@"; do
    log="$RESULTS/$scenario.log"
    xcrun simctl terminate "$SIM" com.vojta.playerharness 2>/dev/null || true
    SIMCTL_CHILD_HARNESS_SCENARIO=$scenario xcrun simctl launch --console-pty "$SIM" com.vojta.playerharness > "$log" 2>&1 &
    launcher=$!
    i=0
    while [ $i -lt "$LIMIT" ]; do
        sleep 1
        i=$((i + 1))
        xcrun simctl io "$SIM" screenshot "$RESULTS/$scenario-$(printf %02d $i)s.png" >/dev/null 2>&1 || true
        grep -q -E -- "-- (PASS|FAIL)" "$log" && break
    done
    sleep 1
    xcrun simctl io "$SIM" screenshot "$RESULTS/$scenario-end.png" >/dev/null 2>&1 || true
    xcrun simctl terminate "$SIM" com.vojta.playerharness 2>/dev/null || true
    kill $launcher 2>/dev/null || true
    grep "\[harness\]" "$log" || true
    if grep -q -- "-- FAIL" "$log"; then
        failed="$failed $scenario"
    elif ! grep -q -- "-- PASS" "$log"; then
        echo "::error::$scenario logged neither PASS nor FAIL in ${LIMIT}s"
        tail -40 "$log"
        failed="$failed $scenario"
    fi
done

if [ -n "$failed" ]; then
    echo "::error::harness scenarios failed:$failed"
    exit 1
fi
echo "harness scenarios passed: $*"
