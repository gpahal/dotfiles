#!/bin/bash
# shellcheck disable=SC2329

# setup_claude_code_sandbox on Ubuntu, where AppArmor's bwrap profiles deny Claude Code's sandbox
# helper the capabilities its own user namespace needs: the sudo commands it runs after a yes, none
# after a no or when the rules can't help, and your own local rules kept.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

load_script ai_tools/claude-code/install.sh
as_os ubuntu
stub_sudo_exec
sandbox_paths ai_tools/claude-code/install.sh ai_tools/lib/bwrap.sh
S="$SANDBOX/state"
USERNS_RESTRICT_SYSCTL="$S/userns"
# The rules' @{HOME}, as /home/*/ is on a real machine
# shellcheck disable=SC2034 # claude_code_rules_cover reads it
CLAUDE_CODE_RULE_HOMES="$(regex_escape "$SANDBOX")/[^/]+"
CLAUDE_BIN="$HOME/.local/share/claude/versions/2.1.336"
mkdir -p "${CLAUDE_BIN%/*}" "$HOME/.local/bin"
touch "$CLAUDE_BIN"
ln -s "$CLAUDE_BIN" "$HOME/.local/bin/claude"
replace_fn claude_code_path 'echo "$HOME/.local/bin/claude"'

# The parser keeps what it loaded, and the helper starts once that holds both rules
stub apparmor_parser 'cat "'"$BWRAP_LOCAL_RULES"'" "'"$UNPRIV_BWRAP_LOCAL_RULES"'" > "'"$S"'/loaded"'
stub bwrap 'S="'"$S"'"
grep -qx bubblewrap "$SANDBOX/installed" && [ ! -e "$S/bwrap-broken" ] || exit 1
[ "$(cat "$S/userns")" != 1 ] && exit 0
grep -qxF "'"$CLAUDE_CODE_BWRAP_RULE"'" "$S/loaded" && grep -qxF "'"$CLAUDE_CODE_UNPRIV_BWRAP_RULE"'" "$S/loaded"'

# Usage: reset <restricted: 0 or 1> [no-packages | state file]...
reset() {
    rm -rf "$S" "$(dirname "$BWRAP_PROFILE")"
    mkdir -p "$S" "$(dirname "$BWRAP_LOCAL_RULES")"
    touch "$BWRAP_PROFILE"
    echo "$1" > "$USERNS_RESTRICT_SYSCTL"
    shift
    stub_apt_packages bubblewrap socat
    local f
    for f in "$@"; do
        case "$f" in
            no-packages) stub_apt_packages ;;
            *) touch "$S/$f" ;;
        esac
    done
    : > "$STUB_LOG"
    answer no
}
# apt-get without the environment and options lib/common.sh's apt_get adds
sudo_calls() {
    grep '^sudo' "$STUB_LOG" | grep -v '^sudo \(test\|mktemp\|install\|mv\) ' |
        sed -E -e "s|$SANDBOX|SANDBOX|g" -e 's/^sudo .*apt-get( -o [^ ]+)* /sudo apt-get /' || true
}

# A no runs no sudo; a yes adds the rules after your own, even without a last newline
reset 1
printf '# mine\nowner @{HOME}/x r,' > "$BWRAP_LOCAL_RULES"
assert_exit 0 setup_claude_code_sandbox
assert_eq "" "$(sudo_calls)" "sudo calls after a no"
assert_eq "$(printf '# mine\nowner @{HOME}/x r,')" "$(cat "$BWRAP_LOCAL_RULES")" "the local rules after a no"
answer yes
assert_exit 0 setup_claude_code_sandbox
assert_eq "# mine
owner @{HOME}/x r,
$CLAUDE_CODE_RULES_COMMENT
$CLAUDE_CODE_BWRAP_RULE" "$(cat "$BWRAP_LOCAL_RULES")" "the bwrap profile's local rules"
assert_eq "$CLAUDE_CODE_RULES_COMMENT
$CLAUDE_CODE_UNPRIV_BWRAP_RULE" "$(cat "$UNPRIV_BWRAP_LOCAL_RULES")" "the unpriv_bwrap profile's local rules"

# A local file it can't read stays as it is, rather than lose your rules
reset 1
echo "owner @{HOME}/x r," > "$BWRAP_LOCAL_RULES"
chmod 000 "$BWRAP_LOCAL_RULES"
if [ ! -r "$BWRAP_LOCAL_RULES" ]; then
    answer yes
    assert_exit 1 setup_claude_code_sandbox
    chmod 644 "$BWRAP_LOCAL_RULES"
    assert_eq "owner @{HOME}/x r," "$(cat "$BWRAP_LOCAL_RULES")" "a local file it can't read"
    assert_file_not_contains "$STUB_LOG" "apparmor_parser"
else
    echo "Skipped the unreadable local file case: root reads any file"
fi

# A fresh machine: the packages, then the rules. Rules already there still need loading.
reset 1 no-packages
printf '%s\n' "$CLAUDE_CODE_RULES_COMMENT" "$CLAUDE_CODE_BWRAP_RULE" > "$BWRAP_LOCAL_RULES"
printf '%s\n' "$CLAUDE_CODE_RULES_COMMENT" "$CLAUDE_CODE_UNPRIV_BWRAP_RULE" > "$UNPRIV_BWRAP_LOCAL_RULES"
answer yes
assert_exit 0 setup_claude_code_sandbox
assert_eq "sudo apt-get update
sudo apt-get install -y bubblewrap socat
sudo apparmor_parser -r SANDBOX/etc/apparmor.d/bwrap-userns-restrict" "$(sudo_calls)" "sudo calls on a fresh machine"

# No sudo change when the restriction isn't what breaks bwrap, or the rules don't match claude's
# path, such as npm's
reset 0 bwrap-broken
answer yes
assert_exit 1 setup_claude_code_sandbox
assert_eq "" "$(sudo_calls)" "sudo calls when the restriction isn't the cause"

reset 1
answer yes
other="$HOME/.npm-global/bin/claude"
mkdir -p "${other%/*}"
touch "$other"
replace_fn claude_code_path 'echo "$HOME/.npm-global/bin/claude"'
assert_exit 1 setup_claude_code_sandbox
assert_eq "" "$(sudo_calls)" "sudo calls for a claude the rules don't match"

test_done
