#!/bin/bash
# shellcheck disable=SC2329

# setup_agy_sandbox on Ubuntu, where AppArmor can stop agy's sandbox making user namespaces: no sudo
# after a no, and after a yes a profile for the cask's binary alone, then a reload; nothing where
# the restriction is off.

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

test_done
