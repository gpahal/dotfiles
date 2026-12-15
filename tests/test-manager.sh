#!/bin/bash

# Project manager journal ordering and worktree release guard, in a disposable Git repo.
# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

scripts="$REPO_DIR/ai_tools/skills/productivity/manager/scripts"
repo="$SANDBOX/project"
tree="$SANDBOX/task"
git init -q -b main "$repo"
echo original > "$repo/tracked"
git -C "$repo" add tracked
git_commit "$repo" -m start
cd "$repo"
head="$(git rev-parse HEAD)"
git worktree add -q --detach "$tree" "$head"

journal() {
    python3 "$scripts/journal.py" "$@"
}

assert_exit 1 journal
echo '.scratch/' >> .git/info/exclude
assert_exit 0 journal
[ ! -e .scratch ] || fail "reading created a journal"
mkdir -m 770 .scratch
assert_exit 1 journal A 0 unsafe - start session
chmod 700 .scratch
assert_exit 0 journal A 0 first - start session
assert_exit 1 journal B 1 second - start other
assert_exit 0 journal A 1 start-task test claim scope
cd "$tree"
assert_exit 0 journal A 1 start-task test claim scope
assert_contains "$RUN_OUTPUT" '"duplicate"'
assert_exit 1 journal A 2 other-task test claim scope
assert_exit 1 journal A 1 stale test started worker
assert_exit 0 journal A 2 live test started worker
assert_exit 0 journal A 3 input test question choice
assert_exit 1 journal A 4 late test "done" result
assert_exit 0 journal A 4 release - off switch
assert_exit 1 journal A 5 reused - start stale
assert_exit 0 journal B 5 new - start resume
assert_exit 1 journal A 6 stale-answer test answer yes
assert_exit 0 journal B 6 answered test answer no
assert_exit 1 journal B 7 conflict test answer yes
assert_exit 0 journal B 7 accepted test ack no
assert_exit 1 journal A 8 stale-owner - takeover confirmed-inactive:B
assert_exit 1 journal C 8 takeover1 - takeover confirmed-inactive:A
assert_exit 1 journal C 8 takeover2 - takeover B
assert_exit 0 journal C 8 takeover3 - takeover confirmed-inactive:B
assert_exit 1 journal B 9 late-result test "done" result
assert_exit 0 journal C 9 finish test "done" result
cd "$repo"
log="$repo/.scratch/manager.jsonl"
assert_eq 10 "$(jq -s length "$log")" "one record per accepted event across worktrees"
printf '{' >> "$log"
assert_exit 1 journal C 10 rewrite test note repair
mv "$log" "$log.broken"
ln -s "$log.broken" "$log"
assert_exit 1 journal
assert_eq '{' "$(tail -c 1 "$log.broken")" "torn record preserved"

guard="$scripts/check-release.sh"
assert_exit 0 "$guard" "$tree" "$head" -
assert_exit 1 "$guard" "$repo" "$head" main
assert_exit 1 "$guard" "$tree" changed -
assert_exit 1 "$guard" "$tree" "$head" main
git worktree lock "$tree"
assert_exit 1 "$guard" "$tree" "$head" -
git worktree unlock "$tree"
for flag in assume-unchanged skip-worktree; do
    git -C "$tree" update-index "--$flag" tracked
    echo irreplaceable > "$tree/tracked"
    assert_exit 1 "$guard" "$tree" "$head" -
    assert_contains "$RUN_OUTPUT" "hidden index flags"
    git -C "$tree" update-index "--no-$flag" tracked
    echo original > "$tree/tracked"
done
mkdir "$tree/.scratch"
touch "$tree/.scratch/only-copy"
assert_exit 1 "$guard" "$tree" "$head" -
assert_contains "$RUN_OUTPUT" "local files"
test_done
