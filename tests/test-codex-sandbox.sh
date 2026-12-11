#!/bin/bash
# shellcheck disable=SC2329

# setup_codex_sandbox on Ubuntu, where AppArmor can restrict bwrap's user namespaces: the sudo
# commands it runs after a yes, none after a no, and no reload of a profile already loaded at boot.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

load_script ai_tools/codex/install.sh
as_os ubuntu
stub_sudo_exec
S="$SANDBOX/state"
USERNS_RESTRICT_SYSCTL="$S/userns"
BWRAP_PROFILE="$SANDBOX/apparmor.d/bwrap-userns-restrict"

stub apparmor_parser 'touch "'"$S"'/loaded"'
stub bwrap 'S="'"$S"'"
grep -qx bubblewrap "$SANDBOX/installed" && [ ! -e "$S/bwrap-broken" ] &&
    { [ "$(cat "$S/userns")" != 1 ] || [ -e "$S/loaded" ]; }'

# Usage: reset <restricted: 0 or 1> [state file, or bubblewrap installed]...
reset() {
    rm -rf "$S" "$(dirname "$BWRAP_PROFILE")"
    mkdir -p "$S" "$(dirname "$BWRAP_PROFILE")"
    echo "$1" > "$USERNS_RESTRICT_SYSCTL"
    shift
    stub_apt_packages
    local f
    for f in "$@"; do
        case "$f" in
            bubblewrap) stub_apt_packages bubblewrap ;;
            *) touch "$S/$f" ;;
        esac
    done
    : > "$STUB_LOG"
    answer no
}
# apt-get without the environment and options lib/common.sh's apt_get adds
sudo_calls() {
    grep '^sudo' "$STUB_LOG" | sed -E -e "s|$SANDBOX|SANDBOX|g" -e 's/^sudo .*apt-get( -o [^ ]+)* /sudo apt-get /' || true
}

# A no runs no sudo; a yes only loads the profile
reset 1 bubblewrap
touch "$BWRAP_PROFILE"
assert_exit 0 setup_codex_sandbox
assert_eq "" "$(sudo_calls)" "sudo calls after a no"
answer yes
assert_exit 0 setup_codex_sandbox
assert_eq "sudo apparmor_parser -r SANDBOX/apparmor.d/bwrap-userns-restrict" "$(sudo_calls)" "sudo calls to load the profile"

# 26.04 loads the profile at boot, so it isn't reloaded
reset 1 loaded
touch "$BWRAP_PROFILE"
answer yes
assert_exit 0 setup_codex_sandbox
assert_eq "sudo apt-get update
sudo apt-get install -y bubblewrap" "$(sudo_calls)" "sudo calls with the profile loaded at boot"

test_done
