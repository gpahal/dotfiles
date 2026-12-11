#!/bin/bash

# The ntfy alerts as root runs them. smartd's hook and the UPS notifier keep the URL and the token
# out of curl's arguments and its config's syntax, send a message's text as text, and push only to
# this machine's server, naming only the host of a URL they refuse; their sequence IDs replace a
# notification about the same thing. just alerts (ubuntu/setup-alerts.sh) saves the URL and token
# only with a yes, mode 640, never printing the token, and tests the UPS notifier as nut. The ubuntu
# step installs each hook executable, only after the ntfy code it sources. The hooks read only
# installed paths, so a copy points them into the sandbox.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
# shellcheck source=ubuntu-sandbox.sh
source "$TESTS_DIR/ubuntu-sandbox.sh"

URL_FILE="$SANDBOX/ntfy-url"
HOOK="$SANDBOX/smartd-notify.sh"
ntfy_hook_copy ubuntu/smartd-notify.sh "$URL_FILE" "$REPO_DIR/ubuntu/lib/ntfy.sh" "$HOOK"

stub_ntfy_curl
stub logger

run_hook() {
    assert_exit 0 env SMARTD_SUBJECT="SMART error (FailedHealthCheck) detected on host: box" \
        SMARTD_MESSAGE="Device: /dev/sda [SAT], FAILED SMART self-check. BACK UP DATA NOW!" \
        SMARTD_DEVICE=/dev/sda SMARTD_FAILTYPE=FailedHealthCheck "$BASH" "$HOOK"
}

# This machine's server: plain http over loopback, with the URL and token on stdin, since any user
# can read a process's arguments
TOKEN_FILE="$SANDBOX/ntfy-token"
TOKEN=tk_0123456789abcdefghijklmnopqrs
echo "$TOKEN" > "$TOKEN_FILE"
echo "http://127.0.0.1:2586/alerts" > "$URL_FILE"
run_hook
assert_file_contains "$STUB_LOG" "curl -q -fsS --proto =http --max-time 10 -H Title: SMART error (FailedHealthCheck) detected on host: box -H Priority: urgent -H Tags: warning,action:linux-disk -H X-Sequence-ID: smart-sda-FailedHealthCheck --data-raw Device: /dev/sda [SAT], FAILED SMART self-check. BACK UP DATA NOW! -K -"
assert_file_contains "$STUB_LOG" 'curl config: url = "http://127.0.0.1:2586/alerts"'
assert_file_contains "$STUB_LOG" "curl config: header = \"Authorization: Bearer $TOKEN\""
if grep -q "$TOKEN" < <(grep '^curl -' "$STUB_LOG"); then
    fail "curl's arguments hold the token"
fi
# A quote in the URL can't end curl's config value and add an option
printf '%s\n' 'http://127.0.0.1:2586/a"b\c' > "$URL_FILE"
run_hook
assert_file_contains "$STUB_LOG" 'curl config: url = "http://127.0.0.1:2586/a\"b\\c"'
echo "http://127.0.0.1:2586/alerts" > "$URL_FILE"

# A device or failure type with characters ntfy's sequence IDs don't allow, or a long one
assert_exit 0 env SMARTD_DEVICE="/dev/disk/by-id/ata-X [SAT]" SMARTD_FAILTYPE="$(printf 'x%.0s' $(seq 1 80))" \
    "$BASH" "$HOOK"
assert_file_contains "$STUB_LOG" "-H X-Sequence-ID: smart-ata-X--SAT--$(printf 'x%.0s' $(seq 1 46)) --data-raw"

# UPS events: one about the same thing replaces the last one's notification
UPS_HOOK="$SANDBOX/ups-notify.sh"
ntfy_hook_copy ubuntu/ups-notify.sh "$URL_FILE" "$REPO_DIR/ubuntu/lib/ntfy.sh" "$UPS_HOOK"
for event in ONBATT:ups-power ONLINE:ups-power COMMBAD:ups-comm REPLBATT:ups-battery CAL:ups-other; do
    assert_exit 0 env NOTIFYTYPE="${event%%:*}" UPSNAME=ups "$BASH" "$UPS_HOOK"
    assert_file_contains "$STUB_LOG" ",action:linux-ups -H X-Sequence-ID: ${event#*:} --data-raw"
done

# A message starting with @ must go as text, not a file for curl to read
assert_exit 0 env SMARTD_MESSAGE=@/etc/passwd "$BASH" "$HOOK"
assert_file_contains "$STUB_LOG" "--data-raw @/etc/passwd -K -"

# Anything else, such as an older ntfy.sh topic, is refused without a request, and the journal
# names only the host, since such a topic was its secret
echo "https://ntfy.sh/secret-topic" > "$URL_FILE"
run_hook
assert_file_not_contains "$STUB_LOG" "curl"
assert_file_contains "$STUB_LOG" "logger -t dotfiles-smartd -- couldn't push the warning to ntfy: won't push to ntfy.sh: the alerts only go to this machine's ntfy server; run just alerts"
if grep -q secret-topic < <(grep '^logger' "$STUB_LOG"); then
    fail "the log names the ntfy topic"
fi
for url in http://127.0.0.1:2586.example.com/alerts http://127.0.0.1:2586@example.com/alerts http://127.0.0.1:80/alerts; do
    echo "$url" > "$URL_FILE"
    run_hook
    assert_file_not_contains "$STUB_LOG" "curl"
done
echo "http://127.0.0.1:2586/alerts" > "$URL_FILE"

# --- setup-alerts.sh ---
load_script ubuntu/setup-alerts.sh
# Before anything runs, so a notifier installed on this machine never is
sandbox_paths ubuntu/setup-alerts.sh 'ubuntu/lib/*.sh' 'ntfy/lib/*.sh'
as_os ubuntu
stub_sudo_exec
stub_ntfy_curl
# No nut group in a test
replace_fn ntfy_url_group 'id -gn'
replace_fn ntfy_public_url 'echo https://box.example.ts.net:8443'
CLIENT="$HOME/.config/ntfy/client.yml"
mkdir -p "$(dirname "$CLIENT")"
printf '%s\n' "default-host: http://127.0.0.1:2586" "default-token: $TOKEN" > "$CLIENT"

assert_exit 0 main
[ ! -e "$NTFY_URL_FILE" ] && [ ! -e "$NTFY_TOKEN_FILE" ] || fail "the files were saved without a yes"
assert_file_not_contains "$STUB_LOG" "Authorization"

# Only you, nut (the files' group), and root read them
answer yes
assert_exit 0 main
assert_not_contains "$RUN_OUTPUT" "$TOKEN"
assert_eq "http://127.0.0.1:2586/alerts" "$(cat "$NTFY_URL_FILE")" "the saved URL"
assert_eq "$TOKEN" "$(cat "$NTFY_TOKEN_FILE")" "the saved token"
assert_eq "$(id -un) $(id -gn) 640" "$(owner_group_mode "$NTFY_URL_FILE")" "the URL file's owner, group, and mode"
assert_eq "$(id -un) $(id -gn) 640" "$(owner_group_mode "$NTFY_TOKEN_FILE")" "the token file's owner, group, and mode"
assert_file_contains "$STUB_LOG" "curl config: header = \"Authorization: Bearer $TOKEN\""
if grep -q "$TOKEN" < <(grep -vE '^curl config: ' "$STUB_LOG"); then
    fail "the token was an argument"
fi
# Saved again when only a mode is wrong
chmod 644 "$NTFY_TOKEN_FILE"
assert_exit 0 main
assert_eq "$(id -un) $(id -gn) 640" "$(owner_group_mode "$NTFY_TOKEN_FILE")" "the token file after saving it again"

# The UPS notifier's test runs as nut, as upsmon runs it, not as root
mkdir -p "$(dirname "$SMARTD_HOOK")"
cp "$HOOK" "$SMARTD_HOOK"
chmod 755 "$SMARTD_HOOK"
# A nut user, as NUT's packages make
stub id
stub_at "$UPS_NOTIFY" 'echo "ups-notify $NOTIFYTYPE $UPSNAME $1" >> "$STUB_LOG"'
stub sudo '[ "$1 $2" == "-u nut" ] && shift 2; exec "$@"'
assert_exit 0 main --test
assert_file_contains "$STUB_LOG" "sudo -u nut env NOTIFYTYPE=TEST UPSNAME=test $UPS_NOTIFY Test: a UPS event from $(hostname). The UPS is fine."
assert_file_contains "$STUB_LOG" "ups-notify TEST test Test: a UPS event from $(hostname). The UPS is fine."

# --- the ubuntu step's installs of the hooks ---
# run-parts skips a hook that isn't executable, so modes don't follow the checkout's
load_script ubuntu/install.sh
ubuntu_sandbox_paths
stub_sudo_exec
checkout="$SANDBOX/checkout"
mkdir -p "$checkout"
cp "$REPO_DIR/ubuntu/smartd-notify.sh" "$REPO_DIR/ubuntu/ups-notify.sh" "$REPO_DIR/ubuntu/lib/ntfy.sh" "$checkout"
chmod 644 "$checkout"/*
# shellcheck disable=SC2034 # the step's install functions read them
{
    SMARTD_HOOK_SRC="$checkout/smartd-notify.sh"
    UPS_NOTIFY_SRC="$checkout/ups-notify.sh"
    NTFY_LIB_SRC="$checkout/ntfy.sh"
}
# Each hook goes in only after the ntfy code it sources
rm -f "$SMARTD_HOOK" "$UPS_NOTIFY" "$NTFY_LIB"
mkdir -p "$NTFY_LIB"
assert_exit 1 install_smartd_hook
assert_exit 1 install_ups_notifier
[ ! -e "$SMARTD_HOOK" ] && [ ! -e "$UPS_NOTIFY" ] || fail "a hook went in without the ntfy code"
rmdir "$NTFY_LIB"
assert_exit 0 install_smartd_hook
assert_exit 0 install_ups_notifier
assert_eq 755 "$(file_mode "$SMARTD_HOOK")" "smartd's hook's mode"
assert_eq 755 "$(file_mode "$UPS_NOTIFY")" "the UPS notifier's mode"
assert_eq 644 "$(file_mode "$NTFY_LIB")" "the ntfy code's mode"
assert_exit 0 smartd_hook_installed
chmod 644 "$SMARTD_HOOK"
assert_exit 1 smartd_hook_installed
test_done
