#!/bin/bash
# shellcheck disable=SC2329

# setup_agy_sandbox on Ubuntu, where AppArmor can stop agy's sandbox making user namespaces: no sudo
# after a no, and after a yes a profile for the cask's binary alone, then a reload; nothing where
# the restriction is off. The reviewer hook, which keeps a Gemini reviewer's commands in the
# sandbox: what it lets through, and its entry in hooks.json beside yours. T3 Code's permission
# rules stay out of ~/.gemini's shared ones, which would make that reviewer's sandbox writable.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

load_script ai_tools/antigravity/install.sh
as_os ubuntu
stub_sudo_exec
stub apparmor_parser 'true'
USERNS_RESTRICT_SYSCTL="$SANDBOX/userns"
AGY_APPARMOR_PROFILE="$SANDBOX/apparmor.d/antigravity-cli"
HOMEBREW_PREFIX=/home/linuxbrew/.linuxbrew

# Usage: reset <restricted: 0 or 1>
reset() {
    rm -rf "$(dirname "$AGY_APPARMOR_PROFILE")"
    echo "$1" > "$USERNS_RESTRICT_SYSCTL"
    : > "$STUB_LOG"
    answer no
}
sudo_calls() {
    grep '^sudo' "$STUB_LOG" | sed -E "s|$SANDBOX|SANDBOX|g" | grep -vE '^sudo (test|mktemp|install|mv|bash) ' || true
}

# A no runs no sudo and leaves no profile
reset 1
assert_exit 0 setup_agy_sandbox
assert_eq "" "$(sudo_calls)" "sudo calls after a no"
assert_exit 1 test -e "$AGY_APPARMOR_PROFILE"

# A yes writes a profile matching only the cask's binary, then loads it; a re-run changes nothing
answer yes
assert_exit 0 setup_agy_sandbox
assert_eq "sudo apparmor_parser -r SANDBOX/apparmor.d/antigravity-cli" "$(sudo_calls)" "sudo calls after a yes"
assert_eq "profile antigravity-cli /home/linuxbrew/.linuxbrew/Caskroom/antigravity-cli/*/antigravity flags=(unconfined) {" \
    "$(grep '^profile ' "$AGY_APPARMOR_PROFILE")" "the profile's attachment"
: > "$STUB_LOG"
assert_exit 0 setup_agy_sandbox
assert_eq "" "$(sudo_calls)" "sudo calls with the profile in place"

# Without the restriction, no profile is needed
reset 0
answer yes
assert_exit 0 setup_agy_sandbox
assert_eq "" "$(sudo_calls)" "sudo calls without the restriction"
assert_exit 1 test -e "$AGY_APPARMOR_PROFILE"

# hook_call [<env value>] <toolCall JSON>: the hook's decision, or "pass" when it prints nothing
hook_call() {
    local out
    out="$(DOTFILES_AGY_REVIEWER="$1" bash "$REPO_DIR/ai_tools/antigravity/reviewer-hook.sh" <<< "$2")"
    if [ -z "$out" ]; then echo pass; else jq -r .decision <<< "$out"; fi
}
bypass='{"toolCall": {"name": "run_command", "args": {"CommandLine": "ls", "BypassSandbox": true}}}'
assert_eq pass "$(hook_call "" "$bypass")" "a bypass outside a review"
assert_eq deny "$(hook_call 1 "$bypass")" "a bypass in a review"
assert_eq deny "$(hook_call 1 '{"toolCall": {"name": "run_command", "args": {"BypassSandbox": "yes"}}}')" "a bypass that isn't false"
assert_eq pass "$(hook_call 1 '{"toolCall": {"name": "run_command", "args": {"CommandLine": "ls"}}}')" "a sandboxed command"
assert_eq pass "$(hook_call 1 '{"toolCall": {"name": "read_file", "args": {}}}')" "a read"
assert_eq deny "$(hook_call 1 '{"toolCall": {"name": "run_workflow", "args": {}}}')" "another tool in a review"
assert_eq deny "$(hook_call 1 '{"toolCall": {"name": "search_web", "args": {}}}')" "a web search in a review"
assert_eq deny "$(hook_call 1 'not json')" "a call it can't read"
# The runner reads the hook's log to tell that agy ran it
export DOTFILES_AGY_REVIEWER_AUDIT="$SANDBOX/audit"
hook_call 1 '{"toolCall": {"name": "read_file", "args": {}}}' > /dev/null
hook_call 1 "$bypass" > /dev/null
assert_eq "read_file allow,run_command deny" "$(paste -sd, - < "$DOTFILES_AGY_REVIEWER_AUDIT")" "the hook's log"
unset DOTFILES_AGY_REVIEWER_AUDIT

# The entry joins hooks.json once the copy is executable, beside yours, and switched back on if
# you switched it off
mkdir -p "$(dirname "$AGY_HOOKS")"
jq -n '{mine: {PreToolUse: [{matcher: "read_file", hooks: [{command: "mine.sh"}]}]},
    "dotfiles-reviewer": {enabled: false}}' > "$AGY_HOOKS"
assert_exit 1 register_agy_hook
reviewer_hook_files copy_file > /dev/null
assert_exit 0 register_agy_hook
assert_exit 0 register_agy_hook
assert_eq '["dotfiles-reviewer","mine"] true ".*" "'"$AGY_REVIEWER_HOOK"'" "mine.sh"' \
    "$(jq -c 'keys, (.["dotfiles-reviewer"] | .enabled, .PreToolUse[0].matcher, .PreToolUse[0].hooks[0].command),
        .mine.PreToolUse[0].hooks[0].command' "$AGY_HOOKS" | paste -sd' ' -)" \
    "hooks.json's hooks"

# T3 Code's profile gets no rules, and nothing is created, where a link joins it to ~/.gemini, even
# before either has a config directory
rm -rf "$ANTIGRAVITY_DIR"
# Usage: check_linked <link> <target>
check_linked() {
    mkdir -p "$(dirname "$1")"
    ln -s "$2" "$1"
    assert_exit 1 configure_t3_agy
    rm "$1"
    assert_eq "" "$(find "$ANTIGRAVITY_DIR" "$T3_AGY_PROFILE" -type f 2>/dev/null)" "files after linking $1"
    rm -rf "$ANTIGRAVITY_DIR" "$T3_AGY_PROFILE"
}
mkdir "$ANTIGRAVITY_DIR"
check_linked "$T3_AGY_PROFILE" "$ANTIGRAVITY_DIR"
check_linked "$T3_AGY_PROFILE/config" "$ANTIGRAVITY_DIR/config"
check_linked "$T3_AGY_CONFIG" "$AGY_SHARED_CONFIG"
mkdir -p "$T3_AGY_PROFILE"
check_linked "$ANTIGRAVITY_DIR" "$T3_AGY_PROFILE"
check_linked "$AGY_SHARED_CONFIG" "$T3_AGY_CONFIG"
assert_exit 0 configure_t3_agy
assert_eq true "$(jq '.userSettings.globalPermissionGrants.allow | index("command(*)") != null' "$T3_AGY_CONFIG")" \
    "the rules without a link"
assert_exit 1 test -e "$AGY_SHARED_CONFIG"

test_done
