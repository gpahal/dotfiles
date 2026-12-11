#!/bin/bash

# run_steps with fake steps: which failures and signals stop later steps, STEP_NEEDS skips, group
# expansion, an unknown name running nothing, and how --status reports run at once yet print in
# order and add up to an exit code. Also how health-alert.sh parses status lines and picks the
# ones it pushes, and that the runner dies of SIGINT so its caller stops too.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
# shellcheck source=ubuntu-sandbox.sh
source "$TESTS_DIR/ubuntu-sandbox.sh"

load_script lib/common.sh
load_script lib/runner.sh
install_health_alert "$SANDBOX/health-alert"
# shellcheck source=../ubuntu/health-alert.sh
source "$SANDBOX/health-alert/health-alert.sh"

# --- status lines, as health-alert.sh parses them ---
for state in $STATUS_STATES; do
    status_parse_line "$(status_item "$state" "the $state item: with  spaces")" ||
        fail "status_parse_line didn't parse the $state item"
    assert_eq "$state" "$STATUS_LINE_STATE" "the state parsed from the $state item"
    assert_eq "the $state item: with  spaces" "$STATUS_LINE_TEXT" "the text parsed from the $state item"
done
for line in "  missing in the text is not an item" "  bogus      text" "missing    no indent" \
    "Needs attention: x. Run: bash setup.sh x"; do
    ! status_parse_line "$line" || fail "status_parse_line parsed '$line'"
done
# Root-only items: health-alert.sh adds its note when a report has one
status_needs_root "The rules" "only root can read them" them | has_root_only_items ||
    fail "health-alert.sh didn't find the root-only item"

# --- run_steps ---

fake_step first 'echo "first ran"'
fake_step broken 'echo "broken output" >&2; exit 1'
fake_step last 'echo "last ran"'
fake_step interrupted 'kill -INT $$'
# An item in each state
fake_step attention "[ \"\${1:-}\" != --status ] || {
source \"$REPO_DIR/lib/common.sh\"
for state in \$STATUS_STATES; do status_item \"\$state\" \"the \$state item\"; done
exit 3
}"
fake_step unknown '[ "${1:-}" != --status ] || { echo "  unknown    something"; exit 3; }'
# A report set -e cut short at a command that exited 3, such as jq
fake_step cut-short '[ "${1:-}" != --status ] || { echo "  ok         something"; echo "  missing in the text is not an item"; exit 3; }'
fake_step sigpipe 'exit 141'
# The step carries on after the runner's SIGINT, as a step does when it runs a command under ||
fake_step caught-INT 'kill -INT $PPID; echo "caught-INT carried on"; exit 1'

rm -f "$SANDBOX/ran"
assert_exit 1 run_steps "" first broken last
assert_eq "first
broken
last" "$(cat "$SANDBOX/ran")" "steps run around a failed one"

rm -f "$SANDBOX/ran"
assert_exit 130 run_steps "" first interrupted last
assert_not_contains "$RUN_OUTPUT" "Failed steps"
assert_eq "first
interrupted" "$(cat "$SANDBOX/ran")" "steps run up to an interrupted one"

rm -f "$SANDBOX/ran"
assert_exit 130 run_steps "" first caught-INT last
assert_not_contains "$RUN_OUTPUT" "Failed steps"
assert_eq "first
caught-INT" "$(cat "$SANDBOX/ran")" "steps run up to one during which the runner got SIGINT"
# Reports run at once, so later ones have started; they print nothing after the interrupted one
assert_exit 130 run_steps --status caught-INT last
assert_not_contains "$RUN_OUTPUT" "last ran"
assert_not_contains "$RUN_OUTPUT" "Failed steps"

rm -f "$SANDBOX/ran"
assert_exit 1 run_steps "" sigpipe last
assert_contains "$RUN_OUTPUT" "last ran"
assert_not_contains "$RUN_OUTPUT" "interrupted"

rm -f "$SANDBOX/ran"
assert_exit 3 run_steps --status first attention
assert_eq "$STATUS_SUMMARY_ATTENTION: attention. Run: bash $0 attention
attention: the missing item
attention: the unknown item" "$(attention_lines <<< "$RUN_OUTPUT")" "the lines health-alert.sh pushes"
assert_exit 3 run_steps --status unknown
assert_exit 1 run_steps --status cut-short
assert_not_contains "$RUN_OUTPUT" "Needs attention"
assert_exit 1 run_steps --status attention broken

# Reports run at once: slow ends only after fast has, yet prints first. stdout is the serial
# run's, and each report's stderr follows it.
fake_step slow '[ "${1:-}" != --status ] || {
i=0
until [ -e "$SANDBOX/fast-done" ]; do
    [ "$i" -lt 100 ] || { echo "fast never finished" >&2; exit 1; }
    sleep 0.1
    i=$((i + 1))
done
echo "slow warning" >&2
echo "  ok         slow"
}'
fake_step fast '[ "${1:-}" != --status ] || { echo "  missing    fast"; echo "fast warning" >&2; touch "$SANDBOX/fast-done"; exit 3; }'
status=0
out="$(run_steps --status slow fast 2> "$SANDBOX/status.err")" || status=$?
assert_eq 3 "$status" "the exit of parallel reports"
assert_eq "slow:
  ok         slow
fast:
  missing    fast

Needs attention: fast. Run: bash $0 fast" "$out" "parallel reports' stdout"
assert_eq "slow warning
fast warning" "$(cat "$SANDBOX/status.err")" "parallel reports' stderr"

# An interrupt stops the reports and what they started, and prints none after the current one
fake_step hang '[ "${1:-}" != --status ] || { sleep 30 & echo "$!" > "$SANDBOX/hang-child"; wait; }'
fake_step stopper '[ "${1:-}" != --status ] || { until [ -s "$SANDBOX/hang-child" ]; do sleep 0.1; done; kill -INT "$PPID"; }'
fake_step after '[ "${1:-}" != --status ] || echo "  ok         after"'
assert_exit 130 run_steps --status hang stopper after
assert_not_contains "$RUN_OUTPUT" "after"
assert_not_contains "$RUN_OUTPUT" "Failed steps"
wait_for process_exited "$(cat "$SANDBOX/hang-child")" || fail "a report's child outlived the interrupt"

# STEP_NEEDS: a failed step skips the steps that need it, directly or not, but not their reports
fake_step homebrew 'exit 1'
fake_step runtimes 'STEP_NEEDS="homebrew"'
fake_step lazygit
fake_step skills 'STEP_NEEDS=runtimes'
# shellcheck disable=SC2034 # run_steps reads it
STEPS=(homebrew runtimes lazygit skills)
rm -f "$SANDBOX/ran"
assert_exit 1 run_steps ""
assert_contains "$RUN_OUTPUT" "Failed steps: homebrew runtimes skills"
assert_eq "homebrew
lazygit" "$(cat "$SANDBOX/ran")" "steps run after homebrew failed"
rm -f "$SANDBOX/ran"
assert_exit 0 run_steps "" runtimes
assert_eq "runtimes" "$(cat "$SANDBOX/ran")" "steps run without homebrew in the run"
rm -f "$SANDBOX/ran"
assert_exit 1 run_steps --status homebrew runtimes
assert_eq "homebrew --status
runtimes --status" "$(sort "$SANDBOX/ran")" "reports run after homebrew's failed"

# shellcheck disable=SC2034 # run_steps reads them
MACOS_STEPS=(first mac) UBUNTU_STEPS=(first linux)
rm -f "$SANDBOX/ran"
assert_exit 1 run_steps "" first nope
[ ! -e "$SANDBOX/ran" ] || fail "a step ran despite an unknown step name"

# A group's name stands for its steps, in its order, each step once; any other name stays as given,
# so one with a space is still unknown
# shellcheck disable=SC2034 # expand_groups reads it
STEP_GROUPS=("both:first mac" "one:mac")
expand_groups mac both "first mac" one
assert_eq "mac|first|first mac" "$(IFS='|'; echo "${RUNNER_STEPS[*]}")" "steps from names and groups"

# The runner must die of SIGINT, not exit 130: bash stops a caller after a command SIGINT killed
# but carries on after one that exited 130, as `just status` relies on
runner_dir="$SANDBOX/runner"
mkdir -p "$runner_dir/slow"
printf '%s\n' '#!/bin/bash' 'sleep 30 &' "echo \"\$!\" > \"$SANDBOX/slow-child\"" \
    "touch \"$SANDBOX/slow-started\"" 'wait' > "$runner_dir/slow/install.sh"
printf '%s\n' '#!/bin/bash' 'set -euo pipefail' "source \"$REPO_DIR/lib/common.sh\"" \
    "source \"$REPO_DIR/lib/runner.sh\"" 'MACOS_STEPS=(slow) UBUNTU_STEPS=(slow)' \
    "STEPS_DIRS=(\"$runner_dir\")" 'runner_main test "" "$@"' > "$runner_dir/setup.sh"
printf '%s\n' '#!/bin/bash' "\"$BASH\" \"$runner_dir/setup.sh\" \"\$@\" || a=\$?" 'echo continued' \
    > "$runner_dir/caller.sh"
stub_uname Darwin
status=0
caller=""
# A failed assertion or timeout mustn't leave the caller's group running
trap 'status=$?; set +e; [ -z "$caller" ] || kill -KILL -- "-$caller" 2> /dev/null; (exit "$status"); _sandbox_exit' EXIT
# Job control keeps SIGINT deliverable; a background job ignores it
set -m
"$BASH" "$runner_dir/caller.sh" --status > "$SANDBOX/caller.out" 2>&1 &
caller=$!
set +m
if wait_for test -e "$SANDBOX/slow-started"; then
    kill -INT -- "-$caller"
    wait_for process_exited "$caller" || kill -KILL -- "-$caller"
else
    fail "the runner's step didn't start"
    kill -KILL -- "-$caller"
fi
wait "$caller" || status=$?
assert_eq 130 "$status" "the caller's status after Ctrl-C"
assert_file_not_contains "$SANDBOX/caller.out" continued
wait_for process_exited "$(cat "$SANDBOX/slow-child")" || fail "the step's child outlived Ctrl-C"
test_done
