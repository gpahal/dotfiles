#!/bin/bash

# internal-babysit-pr's pr-wait.sh: the exit code for each way a wait ends. gh is a stub that runs each --jq
# filter over $SANDBOX/pr.json (or pr-<poll>.json for that poll) and $SANDBOX/checks.json.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

WAIT="$REPO_DIR/ai_tools/skills/engineering/internal-babysit-pr/scripts/pr-wait.sh"

stub gh '
filter=""
prev=""
for arg in "$@"; do
    [ "$prev" != --jq ] || filter="$arg"
    prev="$arg"
done
case "$1 $2" in
    "pr view") ;;
    "api graphql")
        n=$(($(cat "$SANDBOX/polls" 2> /dev/null || echo 0) + 1))
        echo "$n" > "$SANDBOX/polls"
        file="$SANDBOX/pr-$n.json"
        [ -e "$file" ] || file="$SANDBOX/pr.json"
        jq -r "$filter" "$file"
        ;;
    "pr checks") jq -r "$filter" "$SANDBOX/checks.json" ;;
    "api repos/"*)
        # As gh does, the error body goes to stdout even with --jq
        echo "{\"message\":\"Branch not protected\",\"status\":\"404\"}"
        echo "gh: Branch not protected (HTTP 404)" >&2
        exit 1
        ;;
    *) exit 1 ;;
esac'

# pr_json <file> <state> <merge state> [reviews] [threads] [comments]: the GraphQL answer
pr_json() {
    jq -n --arg s "$2" --arg m "$3" --argjson r "${4:-[]}" --argjson t "${5:-[]}" --argjson c "${6:-[]}" \
        '{data: {viewer: {login: "me"}, repository: {pullRequest: {url: "https://github.com/o/r/pull/7",
        state: $s, headRefOid: "abc1234def", baseRefName: "main", mergeStateStatus: $m,
        author: {login: "me"}, comments: {nodes: $c}, reviews: {nodes: $r},
        reviewThreads: {nodes: $t}}}}}' > "$SANDBOX/$1"
}

# checks <bucket>...: one CI check per bucket
checks() {
    local i=0 bucket json=""
    for bucket; do
        i=$((i + 1))
        json="$json${json:+,}{\"name\": \"ci-$i\", \"bucket\": \"$bucket\", \"link\": \"https://ci/$i\"}"
    done
    echo "[$json]" > "$SANDBOX/checks.json"
}

# wait_pr <args>...: run pr-wait.sh on PR 7 of o/r, counting polls from 1
wait_pr() {
    rm -f "$SANDBOX/polls"
    bash "$WAIT" 7 --repo o/r --interval 1 "$@"
}

REVIEWED='[{"id": "r1", "url": "https://r/1", "state": "COMMENTED", "body": "", "commit": {"oid": "abc1234def"}, "author": {"login": "greptile-apps", "__typename": "Bot"}}]'
UNRESOLVED='[{"isResolved": false, "comments": {"nodes": [{"id": "t1", "url": "https://t/1", "body": "nil here", "author": {"login": "greptile-apps"}}]}}]'

pr_json pr.json OPEN CLEAN
checks pass skipping
assert_exit 0 wait_pr
assert_contains "$RUN_OUTPUT" "#7 green on abc1234"

checks pass fail
assert_exit 1 wait_pr
assert_contains "$RUN_OUTPUT" "#7 check failed: ci-2 https://ci/2"

# ready waits for Greptile or Macroscope, which this repo lacks, so only the timeout ends it
checks pass
assert_exit 3 wait_pr --until ready --timeout 2
assert_contains "$RUN_OUTPUT" "timed out after"

checks pending
assert_exit 3 wait_pr --timeout 1

pr_json pr.json OPEN CLEAN "$REVIEWED" "$UNRESOLVED"
checks pass
assert_exit 1 wait_pr --until ready
assert_contains "$RUN_OUTPUT" "blocked by 1 unresolved threads on abc1234: https://t/1"

pr_json pr.json OPEN CLEAN "$REVIEWED"
assert_exit 0 wait_pr --until ready
assert_contains "$RUN_OUTPUT" "#7 ready on abc1234"

pr_json pr.json OPEN DIRTY
assert_exit 1 wait_pr
assert_contains "$RUN_OUTPUT" "DIRTY"

pr_json pr.json MERGED CLEAN
assert_exit 0 wait_pr
pr_json pr.json CLOSED CLEAN
assert_exit 1 wait_pr

# A comment that was there at the start isn't news; one that arrives after is
checks pending
pr_json pr.json OPEN CLEAN '[]' '[]' '[{"id": "c2", "url": "https://c/2", "body": "and this?", "author": {"login": "bob", "__typename": "User"}}]'
pr_json pr-1.json OPEN CLEAN
assert_exit 0 wait_pr --until any-change --timeout 30
assert_eq "#7 comment from bob: and this? https://c/2" "$RUN_OUTPUT" "the any-change event"

assert_exit 2 bash "$WAIT" ""
assert_exit 2 bash "$WAIT" 7 --repo o/r --until merged

# One watcher per PR, and one that was killed holds up no other: of several that start at once in its
# place, exactly one watches
pr_json pr.json OPEN CLEAN
rm "$SANDBOX/pr-1.json" "$SANDBOX/polls"
bash "$WAIT" 7 --repo o/r > "$SANDBOX/first" 2>&1 &
first=$!
for _ in $(seq 100); do
    [ ! -e "$SANDBOX/polls" ] || break
    sleep 0.1
done
assert_exit 2 bash "$WAIT" 7 --repo o/r
assert_contains "$RUN_OUTPUT" "pid $first already watches o/r#7"
kill -9 "$first"
wait "$first" 2> /dev/null || true
for i in 1 2 3 4 5 6; do
    (code=0; bash "$WAIT" 7 --repo o/r --interval 1 --timeout 4 > /dev/null 2>&1 || code=$?
        echo "$code" > "$SANDBOX/at-once-$i") &
done
wait
assert_eq "2 2 2 2 2 3" "$(cat "$SANDBOX"/at-once-* | sort | paste -sd ' ' -)" "exit codes of 6 watchers started at once"

test_done
