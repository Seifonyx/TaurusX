#!/bin/sh
# The keeper: a Mac kept for this repository, so a push is built and tested at once instead of waiting for GitHub to
# give a Mac (most of a run's time, often a quarter of an hour). Run by .github/workflows/keeper.yml, from a copy in
# $RUNNER_TEMP (a checkout of another commit must not change the script while sh reads it).
#
# Every 10 s it looks at the heads of taurus-060 and test/*. The workflow's own run of a push (build-tweak.yml) asks
# first whether a keeper is in its loop, and if so leaves its Mac job out ("ci" skipped); such a push is the keeper's:
#   test/<name>  the commit is tested (harness/ci.sh yes): check run "keeper tests"
#   taurus-060   built, tested unless [quick] or tested already, packaged and published: check run "keeper release";
#                a run that tested it also leaves "keeper tests"
# A check run is on the commit on GitHub with the checks' lines as its summary and the end of the log as its text.
# Theos, the tools and the built objects stay between pushes, so a run is the build and the checks only.
#
# A job lasts 6 hours at most. At RELAY_AT the keeper starts the next one (workflow_dispatch, relay=yes), and stops
# taking pushes once that one is in its loop, or at STOP_AT; what it is doing then it finishes.
set -u
R=$GITHUB_REPOSITORY
ME=$GITHUB_RUN_ID
URL="$GITHUB_SERVER_URL/$R/actions/runs/$ME"
TOOLS=$(cd "$(dirname "$0")" && pwd)
RELAY_AT=${RELAY_AT:-17400}   # 290 min
STOP_AT=${STOP_AT:-19200}     # 320 min
BEGAN=$(date +%s)
SEEN="$RUNNER_TEMP/keeper-seen"
: > "$SEEN"
relayed=no
last_heads=""
hot_until=0
last_scan=0
last_relay_look=0

say() { echo "[keeper $(date -u +%H:%M:%S)] $*"; }
elapsed() { echo $(( $(date +%s) - BEGAN )); }

# Another keeper (a later run) in its loop: its Mac job in progress.
successor_running() {
    for id in $(gh api "repos/$R/actions/workflows/keeper.yml/runs?status=in_progress&per_page=10" --jq ".workflow_runs[] | select(.id > $ME) | .id" 2>/dev/null); do
        n=$(gh api "repos/$R/actions/runs/$id/jobs" --jq '[.jobs[] | select(.name=="keeper" and .status=="in_progress")] | length' 2>/dev/null)
        [ "${n:-0}" -gt 0 ] && return 0
    done
    return 1
}

check_count() { # sha name [conclusion]
    q=$(printf '%s' "$2" | sed 's/ /%20/g')
    if [ -n "${3:-}" ]; then
        gh api "repos/$R/commits/$1/check-runs?check_name=$q" --jq "[.check_runs[] | select(.conclusion==\"$3\")] | length" 2>/dev/null
    else
        gh api "repos/$R/commits/$1/check-runs?check_name=$q" --jq '.total_count' 2>/dev/null
    fi
}

# Tested and passed already: by a keeper, or by a workflow run that left its tests-passed artifact.
tested() {
    [ "$(check_count "$1" "keeper tests" success)" -gt 0 ] 2>/dev/null && return 0
    for id in $(gh api "repos/$R/actions/workflows/build-tweak.yml/runs?head_sha=$1&status=success&per_page=30" --jq '.workflow_runs[].id' 2>/dev/null); do
        gh api "repos/$R/actions/runs/$id/artifacts" --jq '.artifacts[].name' 2>/dev/null | grep -qx tests-passed && return 0
    done
    return 1
}

new_check() { # sha name -> id
    gh api -X POST "repos/$R/check-runs" -f name="$2" -f head_sha="$1" -f status=in_progress -f details_url="$URL" --jq .id
}

finish_check() { # id conclusion title summary-file text-file
    gh api -X PATCH "repos/$R/check-runs/$1" -f status=completed -f conclusion="$2" -f "output[title]=$3" \
        -F "output[summary]=@$4" -F "output[text]=@$5" >/dev/null
}

clean_simulators() {
    xcrun simctl shutdown all >/dev/null 2>&1
    xcrun simctl list devices | sed -n 's/^ *harness (\([0-9A-F-]*\)).*/\1/p' | while read -r u; do xcrun simctl delete "$u" >/dev/null 2>&1; done
}

process() { # sha branch
    sha=$1 branch=$2
    case $branch in
        taurus-060) kind=release ;;
        test/*) kind=tests ;;
        *) return ;;
    esac
    name="keeper $kind"
    [ "$(check_count "$sha" "$name")" -gt 0 ] 2>/dev/null && return
    cid=$(new_check "$sha" "$name") || { say "could not make the check run for $sha"; return; }
    say "$branch $sha: $name (check run $cid)"
    git fetch -q origin "$sha" && git checkout -qf --detach "$sha" || {
        printf 'could not check out %s\n' "$sha" > "$RUNNER_TEMP/s.txt"; cp "$RUNNER_TEMP/s.txt" "$RUNNER_TEMP/t.txt"
        finish_check "$cid" failure "checkout failed" "$RUNNER_TEMP/s.txt" "$RUNNER_TEMP/t.txt"; return; }
    tests=yes
    if [ $kind = release ]; then
        case $(git log -1 --format=%B) in *"[quick]"*) tests=no ;; esac
        [ $tests = yes ] && tested "$sha" && tests=no
    fi
    rm -rf harness/build/results
    log="$RUNNER_TEMP/item.log"
    t0=$(date +%s)
    echo "::group::$branch $sha ($kind, tests $tests)"
    # Each line with the time it came (UTC), so a slow part shows in the check run's text.
    { sh harness/ci.sh $tests 2>&1; echo $? > "$RUNNER_TEMP/keeper-status"; } |
        perl -MPOSIX -pe '$| = 1; print strftime("%H:%M:%S ", gmtime)' > "$log"
    st=$(cat "$RUNNER_TEMP/keeper-status" 2>/dev/null || echo 1)
    if [ $st -eq 0 ] && [ $kind = release ]; then
        { sh "$TOOLS/package.sh" && sh "$TOOLS/publish.sh" "$sha"; } >> "$log" 2>&1 || st=1
    fi
    cat "$log"
    echo "::endgroup::"
    secs=$(( $(date +%s) - t0 ))
    conclusion=success; [ $st -eq 0 ] || conclusion=failure
    {
        echo "$branch at $sha, tests $tests, $secs s, keeper run $URL"
        echo
        grep -E "checks: [0-9]+ of [0-9]+|harnesses (passed|failed)|::error|error:|published v|already released|did not build|no result" "$log" \
            | sed 's/^.*\[harness\] //' | head -80
    } > "$RUNNER_TEMP/s.txt"
    tail -c 60000 "$log" > "$RUNNER_TEMP/t.txt"
    if [ $kind = release ]; then title="release $(tr -d '\r\n ' < version.txt): $conclusion"; else title="tests: $conclusion"; fi
    finish_check "$cid" $conclusion "$title in $secs s" "$RUNNER_TEMP/s.txt" "$RUNNER_TEMP/t.txt" || say "could not finish check run $cid"
    if [ $kind = release ] && [ $tests = yes ] && [ $st -eq 0 ] && [ "$(check_count "$sha" "keeper tests")" = 0 ]; then
        t=$(new_check "$sha" "keeper tests") && finish_check "$t" success "tests: success (in the release run)" "$RUNNER_TEMP/s.txt" "$RUNNER_TEMP/t.txt"
    fi
    say "$branch $sha: $conclusion in $secs s"
    clean_simulators
}

# Pushes that are the keeper's: the workflow's run of a branch's current head, done, with its Mac job left out.
scan() {
    heads=$1
    gh api "repos/$R/actions/workflows/build-tweak.yml/runs?per_page=15&status=completed" \
        --jq '.workflow_runs[] | select((now - (.created_at | fromdateiso8601)) < 21600) | "\(.id) \(.head_sha) \(.head_branch)"' 2>/dev/null |
    while read -r id sha branch; do
        grep -qx "$id" "$SEEN" && continue
        printf '%s\n' "$heads" | awk -v s="$sha" -v r="refs/heads/$branch" '$1 == s && $2 == r { f = 1 } END { exit !f }' || continue
        echo "$id" >> "$SEEN"
        n=$(gh api "repos/$R/actions/runs/$id/jobs" --jq '[.jobs[] | select(.name=="ci" and .conclusion=="skipped")] | length' 2>/dev/null)
        [ "${n:-0}" -gt 0 ] && echo "$sha $branch"
    done
}

clean_simulators
say "in the loop, run $URL"
while :; do
    e=$(elapsed)
    if [ $relayed = no ] && [ "$e" -ge "$RELAY_AT" ]; then
        if gh workflow run keeper.yml -R "$R" --ref main -f relay=yes; then relayed=yes; say "started the next keeper"; fi
    fi
    if [ "$e" -ge "$STOP_AT" ]; then say "time is up, handing over"; break; fi
    if [ $relayed = yes ] && [ $((e - last_relay_look)) -ge 60 ]; then
        last_relay_look=$e
        if successor_running; then say "the next keeper is in its loop, handing over"; break; fi
    fi
    heads=$(git ls-remote origin 'refs/heads/taurus-060' 'refs/heads/test/*' 2>/dev/null)
    if [ -n "$heads" ] && [ "$heads" != "$last_heads" ]; then
        last_heads=$heads
        hot_until=$((e + 240))
    fi
    # Just after a push its run takes a moment to finish: looked for every round for 4 minutes, else every 2.
    if [ -n "$last_heads" ] && { [ "$e" -lt "$hot_until" ] || [ $((e - last_scan)) -ge 120 ]; }; then
        last_scan=$e
        work=$(scan "$last_heads")
        if [ -n "$work" ]; then
            printf '%s\n' "$work" > "$RUNNER_TEMP/keeper-work"
            while read -r w_sha w_branch; do process "$w_sha" "$w_branch" < /dev/null; done < "$RUNNER_TEMP/keeper-work"
            continue
        fi
    fi
    sleep 10
done
