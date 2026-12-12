#!/bin/bash

# code-review-council's run-reviewer.sh: a signal or timeout stops the reviewer's whole process
# tree, a failed run leaves no answer, an out-file the reviewer could read is refused, --write
# confines each reviewer to its own worktree, and agy runs only with its prompt and answers where
# its sandbox can't write, the reviewer hook in place, and the sandbox on. code-review's
# materialize-head.sh: which content it checks out, and that a failed checkout leaves nothing behind.

REAL_SLEEP="$(command -v sleep)"
# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

RUNNER="$REPO_DIR/ai_tools/skills/engineering/code-review-council/scripts/run-reviewer.sh"
REPO="$SANDBOX/repo"
mkdir -p "$REPO"
git -C "$REPO" init -q
PROMPT="$SANDBOX/prompts/prompt.md"
mkdir -p "$SANDBOX/prompts"
echo "Review this." > "$PROMPT"
mkdir -p "$SANDBOX/answers"
OUT="$SANDBOX/answers/answer.md"
export REVIEWER_SLEEP=600 REVIEWER_TIMEOUT=900

# Each sleep, the reviewer's and the watchdog's, records its pid, so the checks see only this test's
export SLEEPS="$SANDBOX/sleeps"
stub sleep 'echo "$$" >> "$SLEEPS"
exec '"$(printf '%q' "$REAL_SLEEP")"' "$@"'

# A zombie isn't running, though kill -0 finds it, and a pid that isn't sleep's was reused
running_sleeps() {
    local pid
    [ -e "$SLEEPS" ] || return 0
    while read -r pid; do
        case "$(ps -o stat= -p "$pid" 2> /dev/null)" in
            '' | Z*) ;;
            *) [ "$(basename "$(ps -o comm= -p "$pid" 2> /dev/null)")" != sleep ] || echo "$pid" ;;
        esac
    done < "$SLEEPS"
}

both_sleeps_started() {
    [ "$(running_sleeps | wc -l | tr -d ' ')" -ge 2 ]
}

no_sleeps_left() {
    [ -z "$(running_sleeps)" ]
}

# The reviewer runs in a process group of its own, which the test runner's signals miss
RUNNER_PID=""
# shellcheck disable=SC2046 # a list of pids
trap 'status=$?; set +e; [ -z "$RUNNER_PID" ] || kill "$RUNNER_PID"; kill $(running_sleeps) 2> /dev/null; (exit "$status"); _sandbox_exit' EXIT

stub claude 'sleep "$REVIEWER_SLEEP"'
(cd "$REPO" && exec bash "$RUNNER" claude model high "$PROMPT" "$OUT") > /dev/null 2>&1 &
RUNNER_PID=$!
wait_for both_sleeps_started || fail "the reviewer and the watchdog didn't both start"
kill -TERM "$RUNNER_PID"
status=0
wait "$RUNNER_PID" || status=$?
RUNNER_PID=""
assert_eq 143 "$status" "exit status after SIGTERM"
wait_for no_sleeps_left || fail "processes left running after SIGTERM: $(running_sleeps | tr '\n' ' ')"

stub claude 'echo "No findings."'
cd "$REPO"
assert_exit 0 bash "$RUNNER" claude model high "$PROMPT" "$OUT"
assert_file_contains "$OUT" "No findings."
wait_for no_sleeps_left || fail "the watchdog outlived a finished review"

stub claude 'echo "boom" >&2; exit 5'
assert_exit 1 bash "$RUNNER" claude model high "$PROMPT" "$OUT"
[ ! -e "$OUT" ] || fail "a failed review left an answer"

stub claude 'bash -c '\''sleep "$REVIEWER_SLEEP" & wait'\'' & wait'
REVIEWER_TIMEOUT=1 assert_exit 1 bash "$RUNNER" claude model low "$PROMPT" "$OUT"
[ ! -e "$OUT" ] || fail "a timed-out review left an answer"
wait_for no_sleeps_left || fail "the timed-out reviewer is still running"

# The other reviewer could read an answer in the prompt's directory
stub claude 'echo "No findings."'
: > "$STUB_LOG"
mkdir -p "$SANDBOX/prompts/sub"
: > "$SANDBOX/both.log"
for out in "$SANDBOX/prompts/answer.md" "$SANDBOX/prompts/sub/answer.md"; do
    assert_exit 2 bash "$RUNNER" claude model high "$PROMPT" "$out"
    cat "$STUB_LOG" >> "$SANDBOX/both.log"
    assert_contains "$RUN_OUTPUT" "is inside the prompt file's directory"
done
assert_eq "" "$(cat "$SANDBOX/both.log")" "the reviewers started for a refused out-file"
mkdir -p "$SANDBOX/prompts-answers"
assert_exit 0 bash "$RUNNER" claude model high "$PROMPT" "$SANDBOX/prompts-answers/answer.md"

mkdir -p "$REPO/ans"
assert_exit 2 bash "$RUNNER" claude model high "$PROMPT" "$REPO/ans/answer.md"
assert_contains "$RUN_OUTPUT" "is inside the repo under review"
assert_eq "" "$(cat "$STUB_LOG")" "the reviewers started for an out-file in the repo"

# The decoy is outside the repo, so a redirected out-file would be accepted
mkdir -p "$REPO/rel" "$SANDBOX/decoy/rel" "$SANDBOX/decoy/ans"
echo "Review this." > "$REPO/rel/prompt.md"
CDPATH="$SANDBOX/decoy" assert_exit 0 bash "$RUNNER" claude model high rel/prompt.md "$OUT"
assert_file_contains "$STUB_LOG" "--add-dir $(pwd -P)/rel "
CDPATH="$SANDBOX/decoy" assert_exit 2 bash "$RUNNER" claude model high rel/prompt.md ans/answer.md
assert_contains "$RUN_OUTPUT" "'$(pwd)/ans/answer.md' is inside the repo under review"

# --write: each reviewer works in its own worktree, hidden from the others, and can't read answers
git_commit "$REPO" --allow-empty -m one
RUNS="$SANDBOX/runs"
mkdir "$RUNS"
git worktree add -q --detach "$RUNS/a" HEAD
git worktree add -q --detach "$RUNS/b" HEAD
ARGS="$SANDBOX/args"
# after <flag>: the args after it, up to the next flag
after() {
    awk -v flag="$1" 'on && /^-/ { exit } on; $0 == flag { on = 1 }' "$ARGS" | paste -sd' ' -
}
stub claude 'pwd -P > "$SANDBOX/cwd"
printf "%s\n" "$@" > "$SANDBOX/args"
echo "No findings."'
assert_exit 0 bash "$RUNNER" --write "$RUNS/a" claude model high "$PROMPT" "$OUT"
assert_file_contains "$OUT" "No findings."
assert_eq "$RUNS/a" "$(cat "$SANDBOX/cwd")" "the writable reviewer's directory"
assert_eq "Read Grep Glob Bash" "$(after --tools)" "the writable reviewer's tools"
# Bash runs only through the sandbox's own approval, so it's off if Claude drops the settings
assert_eq "Read Grep Glob" "$(after --allowedTools)" "the tools allowed outside the sandbox"
settings="$(after --settings)"
assert_eq true "$(jq '.sandbox | .enabled and .failIfUnavailable and .autoAllowBashIfSandboxed and .allowUnsandboxedCommands == false' <<< "$settings")" "the sandbox settings"
assert_eq "[\"$RUNS\",\"$SANDBOX/answers\"] [\"$RUNS/a\"] [\"$SANDBOX/prompts\"]" \
    "$(jq -c '.sandbox.filesystem | .denyRead, .allowRead, .denyWrite' <<< "$settings" | paste -sd' ' -)" "the sandbox's paths"
stub codex 'printf "%s\n" "$@" > "$SANDBOX/args"
while [ $# -gt 0 ]; do
    [ "$1" != --output-last-message ] || answer="$2"
    shift
done
echo "No findings." > "$answer"'
assert_exit 0 bash "$RUNNER" --write "$RUNS/b" codex gpt-test high "$PROMPT" "$OUT"
assert_eq "$RUNS/b" "$(after --cd)" "the writable codex reviewer's directory"
assert_file_contains "$ARGS" "permissions.review.filesystem={\"/\" = \"read\", \"$RUNS\" = \"none\", \"$SANDBOX/answers\" = \"none\", \"$RUNS/b\" = \"write\"}"
assert_file_not_contains "$ARGS" read-only

# refused <message> <run-reviewer.sh args>...: refused before a reviewer starts
refused() {
    local message="$1"
    shift
    assert_exit 2 bash "$RUNNER" "$@"
    assert_contains "$RUN_OUTPUT" "$message"
    assert_eq "" "$(cat "$STUB_LOG")" "the reviewers started for: $message"
}
refused "isn't the top of a worktree" --write "$REPO" claude model high "$PROMPT" "$OUT"
refused "inside the worktrees' directory" --write "$RUNS/a" codex model high "$PROMPT" "$RUNS/a/answer.md"
refused "antigravity can't run with --write" --write "$RUNS/a" antigravity model high "$PROMPT" "$OUT"
# The reviewer can't read a sibling, so one that isn't a worktree would vanish from its view
mkdir "$RUNS/notes"
refused "'$RUNS/notes' isn't a worktree of this repo" --write "$RUNS/a" claude model high "$PROMPT" "$OUT"
rmdir "$RUNS/notes"

# agy: its log shows the sandbox on, unless AGY_PROBE_SANDBOX or AGY_RUN_SANDBOX is off for the
# /usage probe or the review, and it runs the hook, which logs a call, unless AGY_HOOK is off
stub agy 'log="" print="" prev=""
for arg in "$@"; do
    [ "$prev" != --log-file ] || log="$arg"
    [ "$prev" != --print ] || print="$arg"
    prev="$arg"
done
echo "Print mode: enabling terminal sandbox for this session" > "$log"
if [ "$print" == /usage ]; then
    [ "${AGY_PROBE_SANDBOX:-on}" == on ] || echo "Terminal sandbox unavailable: test" >> "$log"
    exit 0
fi
[ "${AGY_RUN_SANDBOX:-on}" == on ] || echo "Terminal sandbox unavailable: test" >> "$log"
[ "${AGY_HOOK:-on}" != on ] || echo "read_file allow" >> "$DOTFILES_AGY_REVIEWER_AUDIT"
printf "%s\n" "$@" > "$SANDBOX/args"
echo "${DOTFILES_AGY_REVIEWER:-} $DOTFILES_AGY_REVIEWER_AUDIT" > "$SANDBOX/agy-env"
echo "No findings."'
STATE="$HOME/.local/state/code-review-council"
mkdir -p "$STATE/prompt" "$STATE/answers" "$HOME/.gemini/antigravity-cli/hooks" "$HOME/.gemini/config"
cp "$PROMPT" "$STATE/prompt/prompt.md"
AGY_HOOK="$HOME/.gemini/antigravity-cli/hooks/reviewer-hook.sh"
cp "$REPO_DIR/ai_tools/antigravity/reviewer-hook.sh" "$AGY_HOOK"
AGY_HOOKS="$HOME/.gemini/config/hooks.json"
# The entry the antigravity step sets, which the runner checks for exactly
(load_script ai_tools/antigravity/install.sh && jq -n "$(agy_hooks_filter)") > "$AGY_HOOKS"
agy_run() {
    bash "$RUNNER" antigravity gemini-test "$1" "$STATE/prompt/prompt.md" "$STATE/answers/answer.md"
}
assert_exit 0 agy_run max
assert_file_contains "$STATE/answers/answer.md" "No findings."
assert_eq xhigh "$(after --effort)" "agy's effort for max"
# The commands see the hook's log path, so it isn't beside the answers
case "$(cat "$SANDBOX/agy-env")" in
    "1 $STATE/run."*/hook.log) ;;
    *) fail "the hook's switch and log: $(cat "$SANDBOX/agy-env")" ;;
esac
assert_eq "" "$(find "$STATE" -maxdepth 1 -name 'run.*')" "the hook's log after a run"
assert_file_contains "$ARGS" --sandbox
assert_eq '"" "request-review" ["command(*)","read_file('"$STATE"'/prompt)"] ["write_file(*)","mcp(*)","read_url(*)","read_file('"$STATE"'/answers)"]' \
    "$(after --settings | jq -c '.agentMode, .toolPermission, .permissions.allow, .permissions.deny' | paste -sd' ' -)" \
    "agy's settings"

# agy's sandbox leaves /tmp writable, so the prompt and answers stay under the state directory
refused "isn't under $STATE" antigravity gemini-test high "$PROMPT" "$STATE/answers/answer.md"
refused "isn't under $STATE" antigravity gemini-test high "$STATE/prompt/prompt.md" "$OUT"
# Without the hook, a command could bypass the sandbox
cp "$AGY_HOOKS" "$AGY_HOOKS.on"
jq '.["dotfiles-reviewer"].enabled = false' "$AGY_HOOKS.on" > "$AGY_HOOKS"
refused "isn't on for every tool" antigravity gemini-test high "$STATE/prompt/prompt.md" "$STATE/answers/answer.md"
mv "$AGY_HOOKS.on" "$AGY_HOOKS"
# The repo's own hooks would run outside the sandbox
mkdir "$REPO/.agents"
echo '{}' > "$REPO/.agents/hooks.json"
refused "agy would run outside its sandbox" antigravity gemini-test high "$STATE/prompt/prompt.md" "$STATE/answers/answer.md"
rm -r "$REPO/.agents"
# Without the sandbox, every command would run outside it
rm -f "$ARGS"
AGY_PROBE_SANDBOX=off assert_exit 2 agy_run high
assert_contains "$RUN_OUTPUT" "doesn't start here"
assert_exit 1 test -e "$ARGS"
# A run that shows a guard off ends as a refusal, since a retry would end the same way
AGY_RUN_SANDBOX=off assert_exit 2 agy_run high
assert_exit 1 test -e "$STATE/answers/answer.md"
# A hook agy skipped couldn't stop a bypass
AGY_HOOK=off assert_exit 2 agy_run high
assert_contains "$RUN_OUTPUT" "didn't run the reviewer hook"
assert_exit 1 test -e "$STATE/answers/answer.md"

MATERIALIZE="$REPO_DIR/ai_tools/skills/engineering/code-review/scripts/materialize-head.sh"
HIST="$SANDBOX/hist repo"
git init -q "$HIST"
cd "$HIST"
mkdir "sub dir"
echo old > "sub dir/a b.txt"
echo kept > kept.txt
git add -A
git commit -qm one
OLD="$(git rev-parse HEAD)"
echo new > "sub dir/a b.txt"
git rm -q kept.txt
git commit -qam two
echo "working tree" > "sub dir/a b.txt"
echo untracked > untracked.txt

review_tmp() {
    rm -rf "$SANDBOX/review tmp"
    mkdir "$SANDBOX/review tmp"
}

review_tmp
cd "sub dir"
assert_exit 0 bash "$MATERIALIZE" "$SANDBOX/review tmp" "$OLD"
assert_eq "$SANDBOX/review tmp/head" "$RUN_OUTPUT" "the printed head dir"
assert_eq old "$(cat "$SANDBOX/review tmp/head/sub dir/a b.txt")" "the old commit's file"
assert_eq kept "$(cat "$SANDBOX/review tmp/head/kept.txt")" "a file the next commit deleted"
[ ! -e "$SANDBOX/review tmp/head/untracked.txt" ] || fail "an untracked file was copied"
assert_eq head "$(/bin/ls -A "$SANDBOX/review tmp")" "what's left in the temp dir"
cd "$HIST"
# A checkout failing after the head dir and index are written removes both
real_git="$(command -v git)"
stub git 'if [ "${1:-}" = checkout-index ] || [ "${3:-}" = checkout-index ]; then
    "'"$real_git"'" "$@"
    exit 1
fi
exec "'"$real_git"'" "$@"'
review_tmp
assert_exit 1 bash "$MATERIALIZE" "$SANDBOX/review tmp" "$OLD"
assert_eq "" "$(/bin/ls -A "$SANDBOX/review tmp")" "the temp dir after a checkout that failed partway"
rm "$STUB_DIR/git"
mkdir "$SANDBOX/review tmp/head"
echo mine > "$SANDBOX/review tmp/head/mine.txt"
assert_exit 2 bash "$MATERIALIZE" "$SANDBOX/review tmp" HEAD
assert_eq mine "$(cat "$SANDBOX/review tmp/head/mine.txt")" "an existing head dir's file"

echo staged > "sub dir/a b.txt"
echo "new file" > "new file.txt"
git add "sub dir/a b.txt" "new file.txt"
echo "after staging" > "sub dir/a b.txt"
review_tmp
assert_exit 0 bash "$MATERIALIZE" "$SANDBOX/review tmp" --staged
assert_eq staged "$(cat "$SANDBOX/review tmp/head/sub dir/a b.txt")" "the staged file"
assert_eq "new file" "$(cat "$SANDBOX/review tmp/head/new file.txt")" "a staged new file"
[ ! -e "$SANDBOX/review tmp/head/untracked.txt" ] || fail "staged: an untracked file was copied"
git reset -q

cd "$REPO"
test_done
