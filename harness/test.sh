#!/bin/sh
# Builds each harness named on the line, runs it on an iOS simulator, and fails unless every one of them logs
# "-- PASS". A name is a harness folder (header) or a folder and the scenario it is launched with
# (player:artwork). Screenshots and logs go to $RESULTS (default harness/build/results).
#
#     THEOS=$HOME/theos harness/test.sh header player:artwork
#
# SIM picks the simulator by UDID; without it, an iPhone on the newest iOS 26+ runtime is created and booted
# (harness/sim.sh, which harness/ci.sh runs early so the boot overlaps other work). Each scenario runs for up to $LIMIT
# seconds (default 30) and ends as soon as it logs PASS or FAIL. The harnesses are built first, BUILD_JOBS (default 3)
# at a time.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
LIMIT=${LIMIT:-30}
[ $# -gt 0 ] || set -- header
RESULTS=${RESULTS:-$HERE/build/results}
rm -rf "$RESULTS"; mkdir -p "$RESULTS"

[ -n "${SIM:-}" ] || SIM=$(sh "$HERE/sim.sh")

# Every harness named, built before any runs, a few at a time: one after another they were most of a run's time.
for run in "$@"; do echo "${run%%:*}"; done | sort -u > "$RESULTS/harnesses.txt"
if ! xargs -P "${BUILD_JOBS:-3}" -I{} sh -c 'sh "$1/$2/build.sh" > "$3/build-$2.log" 2>&1 || { echo "::error::harness $2 did not build"; tail -40 "$3/build-$2.log"; exit 1; }'         _ "$HERE" {} "$RESULTS" < "$RESULTS/harnesses.txt"; then
    exit 1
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
    # Looked at four times a second, and only the end is photographed: a screenshot a second took longer than the checks.
    i=0
    while [ $i -lt $((LIMIT * 4)) ]; do
        sleep 0.25
        i=$((i + 1))
        grep -q -E -- "-- (PASS|FAIL)" "$log" && break
    done
    xcrun simctl io "$SIM" screenshot "$RESULTS/$scenario-end.png" >/dev/null 2>&1 || true
    xcrun simctl terminate "$SIM" "$bundle" 2>/dev/null || true
    kill $launcher 2>/dev/null || true
    grep "\[harness\]" "$log" || true
    xcrun simctl uninstall "$SIM" "$bundle" 2>/dev/null || true
    # A harness that asks for it (it logs "keep the screenshot") has its end photo kept on the harness-shots branch, in
    # the commit's own folder, to be looked at by someone who cannot see the simulator: the keeper's runs keep no files.
    if grep -q "keep the screenshot" "$log" && [ -n "${GH_TOKEN:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ] && [ -f "$RESULTS/$scenario-end.png" ]; then
        commit=$(git rev-parse HEAD 2>/dev/null || echo unknown)
        shot="$RESULTS/$scenario-end"
        if sips -s format jpeg -s formatOptions 82 -Z 1400 "$shot.png" --out "$shot.jpg" >/dev/null 2>&1 &&
            base64 -i "$shot.jpg" | tr -d '\n' > "$shot.b64" &&
            gh api -X PUT "repos/$GITHUB_REPOSITORY/contents/shots/$commit/$scenario.jpg" -f branch=harness-shots \
                -f message="screenshot: $scenario at $commit" -F "content=@$shot.b64" >/dev/null 2>&1; then
            echo "[harness] $scenario screenshot kept: harness-shots shots/$commit/$scenario.jpg"
        else
            echo "[harness] $scenario screenshot not kept"
        fi
    fi
    if grep -q -- "-- FAIL" "$log"; then
        # The wrong checks by name, as errors, so the check run's summary says which (its text keeps only the log's end).
        grep -- "-- WRONG" "$log" | sed 's/.*\[harness\] /::error::'"$scenario"': /' | cut -c1-400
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
