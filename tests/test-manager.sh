#!/bin/bash

# Project manager journal ordering, role reminder hook and worktree release guard, in a disposable
# Git repo.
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

# The conversation that the journal records and the hook looks for
unset T3CODE_THREAD_ID CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID
export CODEX_THREAD_ID=mine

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
assert_exit 1 journal A 1 unlinked test queue scope
assert_exit 1 journal A 1 direct test claim scope
# A pre-task journal can still resume a direct claim and a queued job.
log="$repo/.scratch/manager.jsonl"
echo '{"owner":"A","seq":2,"id":"start-task","job":"test","action":"claim","detail":"scope"}' >> "$log"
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

# Which conversations the hook reminds of the role. CODEX_THREAD_ID stays set to the manager's, as in
# an agent started from its shell.
reminded() {
    local out
    out="$(python3 "$scripts/role-hook.py" <<< "$1")" || fail "the hook failed"
    if [[ "$out" == *"owner $2,"* ]]; then echo yes; else echo "no$out"; fi
}
session() {
    jq -nc --arg id "$1" --arg cwd "$tree" '{hook_event_name: "SessionStart", source: "compact", session_id: $id, cwd: $cwd}'
}
transcript="$SANDBOX/transcript.jsonl"
agy_call() {
    jq -nc --arg id "$1" --arg cwd "$tree" --arg transcript "$transcript" \
        '{hookEventName: "PreInvocation", conversationId: $id, cwd: $cwd, transcriptPath: $transcript}'
}
assert_eq yes "$(reminded "$(session mine)" C)" "the manager's conversation"
assert_eq no "$(reminded "$(session other)" C)" "an agent started from the manager's shell"
assert_eq no "$(reminded 'not json' C)" "input the hook can't read"
echo '{"type":"USER_INPUT","content":"\"type\":\"CHECKPOINT\""}' > "$transcript"
assert_eq no "$(reminded "$(agy_call mine)" C)" "agy before a compaction"
echo '{"type":"CHECKPOINT","content":"summary"}' >> "$transcript"
assert_eq yes "$(reminded "$(agy_call mine)" C)" "agy after a compaction"
assert_eq no "$(reminded "$(agy_call other)" C)" "another agy conversation"
echo '{"type":"SYSTEM_MESSAGE","content":"[manager role reminder]"}' >> "$transcript"
assert_eq no "$(reminded "$(agy_call mine)" C)" "agy once reminded"
echo '{"type":"CHECKPOINT","content":"summary quoting [manager role reminder]"}' >> "$transcript"
assert_eq yes "$(reminded "$(agy_call mine)" C)" "agy after the next compaction"
# An agy agent's own check, where the manager's shell leaves the manager's other IDs set
checked() {
    if [[ "$(cd "$tree" && ANTIGRAVITY_CONVERSATION_ID="$1" python3 "$scripts/role-hook.py" --check)" == *"owner C,"* ]]; then echo yes; else echo no; fi
}
assert_eq "yes no" "$(checked mine) $(checked other)" "agy agents that check"
# Whether the active owner is this conversation, where an ID alone doesn't settle it
yours() {
    env "$@" python3 "$scripts/journal.py" | jq -c .yours
}
assert_eq "true false null" "$(yours A=) $(yours CODEX_THREAD_ID=other) $(yours ANTIGRAVITY_CONVERSATION_ID=other)" \
    "the manager, another conversation, and an agent started from the manager's shell"
assert_exit 0 env T3CODE_THREAD_ID=thread python3 "$scripts/journal.py" C 10 moved - note thread
moved=(CODEX_THREAD_ID= T3CODE_THREAD_ID=thread ANTIGRAVITY_CONVERSATION_ID=new)
assert_eq null "$(yours "${moved[@]}")" "a T3 Code thread moved to another client"
assert_contains "$(env "${moved[@]}" python3 "$scripts/role-hook.py" --check)" "can't tell"
# A journal it can't read never counts as a role that's gone
chmod 770 "$repo/.scratch"
assert_contains "$(ANTIGRAVITY_CONVERSATION_ID=mine python3 "$scripts/role-hook.py" --check)" "Couldn't read"
chmod 700 "$repo/.scratch"
# A queued job is claimed once there's room, and a running one can acknowledge a correction
echo '{"owner":"C","seq":12,"id":"wait","job":"later","action":"queue","detail":"goal"}' >> "$log"
assert_exit 1 journal C 12 early later started worker
assert_exit 0 journal C 12 room later claim goal
assert_exit 0 journal C 13 live2 later started worker
assert_exit 0 journal C 14 corrected later ack v2
# A cleaned job stays in the journal, but out of what it prints by default
assert_exit 0 journal C 15 released-checkout test cleaned removed
assert_eq '{"later":"running"} 1 false' "$(journal | jq -r '"\(.jobs) \(.cleaned) \(any(.events[]; .job == "test"))"')" \
    "the journal without its cleaned job"
assert_eq '"cleaned" true' "$(journal --all | jq -r '"\(.jobs.test | tojson) \(any(.events[]; .job == "test"))"')" "the whole journal"
assert_exit 1 journal C 16 again test claim scope
assert_exit 0 journal C 16 released - off switch
assert_eq no "$(reminded "$(session mine)" C)" "a released role"

cd "$repo"
assert_eq 17 "$(jq -s length "$log")" "one record per accepted event across worktrees"
# A failed attempt and a cleaned success both survive handoff. Only the combined result can
# close either task, even if the integration worker has to retry.
assert_exit 0 journal D 17 resume - start session
assert_exit 0 journal D 18 filter filter task 'Exclude drafts'
assert_exit 0 journal D 19 count count task 'Count visible reviews'
assert_exit 1 journal D 20 unlinked one queue filter
assert_exit 1 journal D 20 bypass-queue one claim filter
assert_exit 0 journal D 20 plan combine batch 'Check inbox' filter count
assert_exit 1 journal D 20 plan combine batch 'Check inbox' filter
assert_exit 0 journal D 21 a one queue filter filter
assert_exit 0 journal D 22 b two queue count count
assert_exit 0 journal D 23 c one claim run
assert_exit 0 journal D 24 d two claim run
assert_exit 0 journal D 25 e one started worker1
assert_exit 0 journal D 26 f two started worker2
assert_exit 0 journal D 27 g one "done" patch1
assert_exit 0 journal D 28 h one cleaned released
assert_exit 1 journal D 29 early-close filter complete one
assert_exit 1 journal D 29 premature combine claim run
assert_exit 0 journal D 29 i two stop failed
assert_exit 0 journal D 30 j two cleaned released
assert_exit 0 journal D 31 k - off switch
cd "$tree"
assert_exit 0 journal E 32 l - start session
assert_contains "$(python3 "$scripts/role-hook.py" <<< "$(session mine)")" '2 open tasks'
assert_eq 'one null patch1 failed' "$(journal | jq -r '[.tasks.filter.result, .tasks.count.result, (.events[] |
    select(.action == "done" or .action == "stop") | .detail)] | map(tostring) | join(" ")')" "task evidence after cleanup"
assert_exit 1 journal E 33 missing combine claim run
assert_exit 0 journal E 33 m retry queue count count
assert_exit 0 journal E 34 n retry claim run
assert_exit 0 journal E 35 o retry started worker3
assert_exit 0 journal E 36 p retry "done" patch2
assert_exit 0 journal E 37 q combine claim run
assert_exit 1 journal E 38 changed-input extra queue 'Change badge' count
assert_exit 0 journal E 38 r combine stop refused
assert_exit 1 journal E 39 bypass count complete retry
assert_exit 0 journal E 39 s combined batch 'Check inbox' filter count
assert_exit 0 journal E 40 t combined claim run
assert_exit 0 journal E 41 u combined started worker4
# Steering cannot make a stale batch valid. Only the changed input needs another worker.
assert_exit 0 journal E 42 amend count decision 'Omit archived reviews'
assert_exit 0 journal E 43 heard combined ack correction
assert_exit 1 journal E 44 stale-batch combined "done" verified
assert_exit 0 journal E 44 cancel combined stop cancelled
assert_exit 0 journal E 45 old older queue count count
assert_exit 0 journal E 46 old-claim older claim run
assert_exit 0 journal E 47 fix revised queue count count
assert_exit 0 journal E 48 fix-claim revised claim run
assert_exit 0 journal E 49 fix-start revised started worker5
assert_exit 0 journal E 50 fix-done revised "done" patch3
assert_exit 0 journal E 51 old-stop older stop superseded
assert_exit 0 journal E 52 optional extra queue filter filter
assert_exit 0 journal E 53 drop extra stop unnecessary
assert_exit 0 journal E 54 replace final batch 'Check inbox' filter count
assert_exit 0 journal E 55 reclaim final claim run
assert_exit 0 journal E 56 restart final started worker6
assert_exit 0 journal E 57 v final "done" verified
assert_exit 1 journal E 58 review review queue 'Review combined change' filter count
assert_exit 1 journal E 58 wrong filter complete one
assert_exit 0 journal E 58 w filter complete final
assert_exit 0 journal E 59 x count decision 'Also exclude muted reviews'
assert_exit 1 journal E 60 outdated count complete final
assert_eq '["count"]' "$(journal | jq -c '.tasks | keys')" "only the amended task stays open"
cd "$repo"
printf '{' >> "$log"
assert_exit 1 journal E 60 rewrite test note repair
mv "$log" "$log.broken"
ln -s "$log.broken" "$log"
assert_exit 1 journal
assert_eq '{' "$(tail -c 1 "$log.broken")" "torn record preserved"

guard="$scripts/check-release.sh"
assert_exit 0 "$guard" "$tree" "$head" -
assert_exit 1 "$guard" "$repo" "$head" main
assert_exit 0 "$guard" "$tree" "${head:0:10}" -
assert_exit 1 "$guard" "$tree" "$(git rev-parse --short=10 HEAD:tracked)" -
# A name would match whatever the checkout is at
assert_exit 1 "$guard" "$tree" HEAD -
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
# What git wt calls rebuildable doesn't keep a worktree. Without its list, any ignored file does.
echo node_modules/ >> .git/info/exclude
mkdir "$tree/node_modules"
touch "$tree/node_modules/dependency"
stub git-wt 'exit 1'
assert_exit 1 "$guard" "$tree" "$head" -
assert_contains "$RUN_OUTPUT" "node_modules/"
rm "$STUB_DIR/git-wt"
export PATH="$REPO_DIR/git/bin:$PATH"
assert_exit 0 "$guard" "$tree" "$head" -
mkdir "$tree/.scratch"
touch "$tree/.scratch/only-copy"
assert_exit 1 "$guard" "$tree" "$head" -
assert_contains "$RUN_OUTPUT" "local files"
test_done
