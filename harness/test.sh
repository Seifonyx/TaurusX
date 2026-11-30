#!/bin/sh
# Builds each harness named on the line, runs it on an iOS simulator, and fails unless every one of them logs
# "-- PASS". A name is a harness folder (header) or a folder and the scenario it is launched with
# (player:artwork). Screenshots and logs go to $RESULTS (default harness/build/results).
#
#     THEOS=$HOME/theos harness/test.sh header player:artwork
#
# SIM picks the simulator by UDID; without it, the first available iPhone on the newest iOS 26+ runtime is
# created and booted. Each scenario runs for up to $LIMIT seconds (default 30).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
LIMIT=${LIMIT:-30}
[ $# -gt 0 ] || set -- header
RESULTS=${RESULTS:-$HERE/build/results}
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

failed=""
# perf against perfbase is two runs of separate apps on a shared CI machine, whose noise reaches the budget: a pair
# that fails is run once more (perfbase:again, perf:again) and fails only if it fails again.
case " $* " in *" perfbase "*) case " $* " in *" perf "*) set -- "$@" perfbase:again perf:again ;; esac ;; esac
for run in "$@"; do
    case "$run" in
        *:again)
            case "$failed" in *perf*) ;; *) continue ;; esac
            [ "$run" = perfbase:again ] && failed=$(echo "$failed" | sed 's/ perfbase$//; s/ perfbase / /; s/ perf$//; s/ perf / /')
            ;;
    esac
    harness=${run%%:*}
    name=$(echo "$run" | tr ':' '-')
    sh "$HERE/$harness/build.sh"
    app=$(ls -d "$HERE/$harness/build/"*.app | head -1)
    bundle=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$app/Info.plist")
    xcrun simctl install "$SIM" "$app"
    scenario=$name
    log="$RESULTS/$name.log"
    xcrun simctl terminate "$SIM" "$bundle" 2>/dev/null || true
    # perf is measured against perfbase, run before it: its median and p95 are handed over.
    base=perfbase
    [ "$run" = perf:again ] && base=perfbase-again
    baseline=$(sed -n 's/.*baseline: median \([0-9.]*\) ms, p95 \([0-9.]*\) ms.*/\1 \2/p' "$RESULTS/$base.log" 2>/dev/null | head -1)
    scenario_arg=${run#*:}
    [ "$scenario_arg" = again ] && scenario_arg=${run%%:*}
    SIMCTL_CHILD_HARNESS_BASELINE=$baseline SIMCTL_CHILD_HARNESS_SCENARIO=$scenario_arg xcrun simctl launch --console-pty "$SIM" "$bundle" > "$log" 2>&1 &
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
    xcrun simctl terminate "$SIM" "$bundle" 2>/dev/null || true
    kill $launcher 2>/dev/null || true
    grep "\[harness\]" "$log" || true
    xcrun simctl uninstall "$SIM" "$bundle" 2>/dev/null || true
    if grep -q -- "-- FAIL" "$log"; then
        failed="$failed $scenario"
    elif ! grep -q -- "-- PASS" "$log"; then
        echo "::error::$scenario logged neither PASS nor FAIL in ${LIMIT}s"
        tail -40 "$log"
        failed="$failed $scenario"
    fi
done

if [ -n "$failed" ]; then
    echo "::error::harnesses failed:$failed"
    exit 1
fi
echo "harnesses passed: $*"
