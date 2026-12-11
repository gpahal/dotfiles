#!/bin/bash

# The macos step's firewall items, with socketfilterfw stubbed: --status reports the firewall and
# its stealth mode off, a declined confirm runs no sudo, an accepted one turns both on, and sudo
# comes from the system's dirs. Then hotkey_off's parser of the old-style plist defaults prints.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

# socketfilterfw and scutil keep their settings as files in $STATE, and defaults keeps each key in
# $SANDBOX/defaults/<domain>.<key>, by the domain's last path part, with -bool true as 1. The step
# runs socketfilterfw from $APP_FIREWALL_DIR, set to the stubs' dir below.
STATE="$SANDBOX/state"
mkdir -p "$STATE" "$SANDBOX/defaults" "$HOME/Screenshots"
echo Garvits-Mac > "$STATE/hostname"
stub socketfilterfw 'state="'"$STATE"'"
case "$1 ${2:-}" in
    "--getglobalstate ") [ -f "$state/firewall" ] && echo "Firewall is enabled. (State = 1)" || echo "Firewall is disabled. (State = 0)" ;;
    "--getstealthmode ") [ -f "$state/stealth" ] && echo "Firewall stealth mode is on" || echo "Firewall stealth mode is off" ;;
    "--setglobalstate on") touch "$state/firewall" ;;
    "--setstealthmode on") touch "$state/stealth" ;;
    *) exit 1 ;;
esac'
stub scutil 'state="'"$STATE"'"
case "$1 $2" in
    "--get HostName") cat "$state/hostname" 2> /dev/null ;;
    "--get LocalHostName") echo Garvits-Mac ;;
    *) exit 1 ;;
esac'
stub defaults "$(printf 'sandbox=%q' "$SANDBOX")"'
file="$sandbox/defaults/${2##*/}.$3"
case "$1" in
    read) cat "$file" 2> /dev/null ;;
    write) [ "$4 $5" == "-bool true" ] && echo 1 > "$file" ;;
    *) exit 1 ;;
esac'
stub_sudo_exec

load_script macos/install.sh
as_os macos
# sudo and what it runs come from the system's dirs, after the stubs
case "$PATH" in
    "$STUB_DIR:/usr/bin:/bin:/usr/sbin:/sbin:"*) ;;
    *) fail "the system's dirs don't lead PATH: $PATH" ;;
esac
# shellcheck disable=SC2034 # the step reads them
APP_FIREWALL_DIR="$STUB_DIR" APP_STORE_PREFS="$STATE/com.apple.commerce"
# shellcheck disable=SC2034
SOFTWARE_UPDATE_PREFS="$STATE/com.apple.SoftwareUpdate"

firewall_items() {
    # test-macos-sshd.sh covers Remote Login, its drop-in, and sleep on power
    replace_fn each_default
    replace_fn hotkey_off 'return 0'
    replace_fn status_filevault
    replace_fn mac_sshd_configured 'return 0'
    replace_fn remote_login_on 'return 0'
    replace_fn ac_sleep_off 'return 0'
    replace_fn status_mac_sshd

    assert_exit 3 main --status
    assert_contains "$RUN_OUTPUT" "missing    Application firewall on"
    assert_contains "$RUN_OUTPUT" "missing    Firewall stealth mode on"
    assert_file_not_contains "$STUB_LOG" "sudo"

    answer no
    assert_exit 0 main
    assert_file_not_contains "$STUB_LOG" "sudo"
    assert_exit 3 main --status
    assert_contains "$RUN_OUTPUT" "missing    Application firewall on"

    answer yes
    assert_exit 0 main
    assert_exit 0 main --status
    assert_contains "$RUN_OUTPUT" "ok         Application firewall on"
    assert_contains "$RUN_OUTPUT" "ok         Firewall stealth mode on"
}
subtest firewall_items

# An entry without an enabled key reads as on, not as the next entry's
stub defaults '[ "$1" == read ] || exit 1
printf "{\n    64 =     {\n        value =         {\n            type = standard;\n        };\n    };\n    65 =     {\n        enabled = 0;\n    };\n}\n"'
hotkey_off 64 && fail "hotkey 64 read as off from the next entry's enabled key"
hotkey_off 65 || fail "hotkey 65 read as on"
test_done
