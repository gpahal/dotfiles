#!/bin/bash

# confirm approves nothing without a terminal, and DOTFILES_ASSUME_YES approves only on a VM.
# memo runs a command once per scope. file_is, regex_escape, and version_at_least compare and
# escape as callers rely on, and run_bounded tells a timeout from a command's own signal exit.
# merge_app_json quits a running app only when told to, never the one running the script, and
# keeps the user's settings.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

load_script lib/common.sh

# --- confirm and DOTFILES_ASSUME_YES ---
assert_exit 1 confirm "Proceed?"
export DOTFILES_ASSUME_YES=1
stub systemd-detect-virt
assert_exit 0 confirm "Proceed?"
DOTFILES_ASSUME_YES=0
assert_exit 1 confirm "Proceed?"
# Off a VM, so an export on a real machine approves nothing
DOTFILES_ASSUME_YES=1
stub systemd-detect-virt 'exit 1'
assert_exit 1 confirm "Proceed?"
unset DOTFILES_ASSUME_YES

# --- memo: one run per scope, which a function opens or joins ---
runs="$SANDBOX/memo-runs"
: > "$runs"
counted() {
    echo x >> "$runs"
    echo "out $1"
    return "$1"
}
assert_exit 3 memo COUNTED counted 3
assert_eq "out 3" "$RUN_OUTPUT" "memo's output"
memo COUNTED counted 4 > /dev/null || true
assert_eq "out 4 4" "$COUNTED $COUNTED_STATUS" "memo's variables"
memo COUNTED counted 0 > /dev/null
assert_eq 3 "$(wc -l < "$runs" | tr -d ' ')" "runs without a scope"
inner() {
    local MEMO_SCOPE="${MEMO_SCOPE:-$((MEMO_SEQ += 1))}"
    memo COUNTED counted "$1"
}
outer() {
    local MEMO_SCOPE="${MEMO_SCOPE:-$((MEMO_SEQ += 1))}"
    memo COUNTED counted 5 || true
    inner 6 || true
    memo COUNTED counted 7 || true
}
: > "$runs"
assert_eq "out 5
out 5
out 5" "$(outer)" "output in one scope"
assert_eq 1 "$(wc -l < "$runs" | tr -d ' ')" "runs in one scope"
: > "$runs"
outer > /dev/null
outer > /dev/null
assert_eq 2 "$(wc -l < "$runs" | tr -d ' ')" "runs in two scopes"
assert_exit 6 inner 6

# --- file_is: compares as $(cat) would, dropping trailing newlines ---
f="$SANDBOX/file-is"
for content in "" "a" "a"$'\n' "a"$'\n\n\n' $'\n\n' " a b "$'\n' $'a\n\nb\n' "a\\"; do
    printf '%s' "$content" > "$f"
    for want in "" "a" " a b " $'a\n\nb' $'a\n' "a\\"; do
        expected=1
        [ "$(cat "$f")" != "$want" ] || expected=0
        assert_exit "$expected" file_is "$f" "$want"
    done
done
rm "$f"
assert_exit 0 file_is "$f" ""
assert_exit 1 file_is "$f" "a"

# --- regex_escape ---
for s in 'Logi Options+' '/Applications/T3 Code (Alpha).app/Contents/MacOS/T3 Code' 'a.b*c?d[e]f{1}|g^h$i\j'; do
    pattern="$(regex_escape "$s")"
    grep -qxE -- "$pattern" <<< "$s" || fail "'$pattern' doesn't match '$s'"
done
! grep -qxE -- "$(regex_escape 'Logi Options+')" <<< 'Logi Optionss' ||
    fail "the escaped + still repeats"
! grep -qxE -- "$(regex_escape 'a.b')" <<< 'aXb' || fail "the escaped . still matches any character"

# --- version_at_least: parts compare as numbers, and a missing part counts as 0 ---
for pair in "1.10 1.8.1" "2.100 2.53" "1.8.1 1.8.1" "2.53 2.53.0" "3 2.99"; do
    # shellcheck disable=SC2086 # two arguments
    version_at_least $pair || fail "version_at_least $pair failed"
done
for pair in "1.8.0 1.8.1" "2.53 2.53.1" "1.9 1.10"; do
    # shellcheck disable=SC2086
    ! version_at_least $pair || fail "version_at_least $pair succeeded"
done

# --- ensure_app_quit and merge_app_json: a running app quits only when told to ---
app_json() {
    # shellcheck source=../ai_tools/lib/app-json.sh
    source "$REPO_DIR/ai_tools/lib/app-json.sh"
    settings="$SANDBOX/app.json"
    echo '{"mine": 1}' > "$settings"
    snapshot "$settings"
    # shellcheck disable=SC2329 # assert_exit runs it
    merge() {
        merge_app_json "Some App" "already set" "set" "$settings" '.repo = 2'
    }
    stub pgrep '[ -e "$SANDBOX/app-running" ]'
    stub osascript 'rm -f "$SANDBOX/app-running"'
    stub sleep
    touch "$SANDBOX/app-running"
    as_os macos

    # Without a terminal, confirm says no
    assert_exit 0 merge
    assert_unchanged "$settings" "while the app ran, without a terminal"
    assert_file_not_contains "$STUB_LOG" osascript
    answer no
    assert_exit 0 merge
    assert_unchanged "$settings" "after declining to quit the app"
    assert_file_not_contains "$STUB_LOG" osascript
    answer yes
    assert_exit 0 merge
    assert_file_contains "$STUB_LOG" 'osascript -e quit app "Some App"'
    assert_eq '1 2' "$(jq -r '"\(.mine) \(.repo)"' "$settings")" "the settings after the app quit"

    # Never quit the app running this script, as a terminal app can
    touch "$SANDBOX/app-running"
    assert_exit 1 ensure_app_quit bash
    assert_file_not_contains "$STUB_LOG" osascript
    running_inside bash || fail "running_inside didn't find the bash running this test"
    ! running_inside no-such-app || fail "running_inside found no-such-app"
    # Stubs outlive the subtest
    rm "$STUB_DIR/sleep"
}
if command -v jq &> /dev/null; then
    subtest app_json
else
    skip_rest "merge_app_json: jq isn't installed"
fi

# run_bounded: timeout(1) exits 137 after its SIGKILL, which is a timeout only past the deadline
run_bounded_killed() {
    stub timeout '[ "$1 $2" == "-k 5" ] || exit 99; exit 137'
    assert_exit 124 run_bounded 0 sleep 10
    assert_exit 137 run_bounded 5 sleep 10
    rm "$STUB_DIR/timeout"
}
subtest run_bounded_killed
# Through perl, as on macOS, with one real timeout. 142 (SIGALRM) or 143 from the command itself
# isn't a timeout.
run_bounded_without_timeout() {
    hide timeout
    assert_exit 124 run_bounded 1 sleep 10
    assert_exit 3 run_bounded 5 bash -c 'echo out; exit 3'
    assert_eq out "$RUN_OUTPUT" "run_bounded's output"
    assert_exit 142 run_bounded 5 sh -c 'exit 142'
    assert_exit 143 run_bounded 5 sh -c 'kill -TERM $$'
}
if command -v perl &> /dev/null; then
    subtest run_bounded_without_timeout
else
    skip_rest "run_bounded without timeout(1): perl isn't installed"
fi

test_done
