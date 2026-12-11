#!/bin/bash
# shellcheck disable=SC2329 # the step calls the replaced functions

# The ubuntu step. A declined run changes nothing that needs sudo, and ssh.socket stays off while
# ssh.service runs sshd. Status parses apt's held-back packages, catches a readable ntfy token and
# an ntfy.sh URL without printing either secret, and never prompts or changes anything. A failed
# health alert run stays reported until its files change, and a failed daemon-reload is retried.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
# shellcheck source=ubuntu-step-fixture.sh
source "$TESTS_DIR/ubuntu-step-fixture.sh"

ubuntu_step_setup

# Declined: nothing that needs sudo changes
assert_exit 0 main
[ ! -e "$SLEEP_CONF" ] || fail "sleep.conf.d was written without a yes"
[ ! -e "$SMARTD_HOOK" ] || fail "smartd's hook was installed without a yes"
[ ! -e "$KEEP_CONFFILES_CONF" ] || fail "the conffile options were written without a yes"
[ ! -e "$AUTO_UPGRADES_CONF" ] || fail "unattended-upgrades was turned on without a yes"
assert_sudo_noninteractive "the declined step"

ubuntu_step_set_up

# ssh.service enabled instead of ssh.socket: leave ssh.socket off, since it couldn't bind sshd's port
rm "$SANDBOX/units/ssh.socket.enabled"
touch "$SANDBOX/units/ssh.service.enabled"
assert_exit 0 main
assert_file_not_contains "$STUB_LOG" "enable --now ssh.socket"
rm "$SANDBOX/units/ssh.service.enabled"
touch "$SANDBOX/units/ssh.socket.enabled"

# New dependencies don't hold a package back, as they don't stop unattended-upgrades
printf '%s\n' "NOTE: This is only a simulation!" "Reading package lists..." \
    "The following packages have been kept back:" "  nut-client nut-server" "  ubuntu-drivers-common" \
    "0 upgraded, 0 newly installed, 0 to remove and 3 not upgraded." > "$SANDBOX/apt-upgrade"
run status_held_back
assert_contains "$RUN_OUTPUT" "missing    Packages apt holds back from updates: nut-client, nut-server, ubuntu-drivers-common;"
assert_file_contains "$STUB_LOG" "-o APT::Get::Upgrade-Allow-New=true"
assert_file_contains "$STUB_LOG" "-o APT::Get::Always-Include-Phased-Updates=true"
# full-upgrade keeps held packages back too, so they get unhold's advice
stub apt-mark '[ "$1" != showhold ] || printf "%s\n" nut-server ubuntu-drivers-common linux-generic'
run status_held_back
assert_contains "$RUN_OUTPUT" "missing    Packages apt holds back from updates: nut-client; sudo apt full-upgrade"
assert_contains "$RUN_OUTPUT" "missing    Packages apt holds back from updates: nut-server, ubuntu-drivers-common, on hold with apt-mark; sudo apt-mark unhold nut-server ubuntu-drivers-common"
stub apt-mark
printf '%s\n' "The following upgrades have been deferred due to phasing:" "  libfoo1" \
    "0 upgraded, 0 newly installed, 0 to remove and 1 not upgraded." > "$SANDBOX/apt-upgrade"
run status_held_back
assert_contains "$RUN_OUTPUT" "ok         No packages held back from updates"
rm "$SANDBOX/apt-upgrade"

mkdir -p "$(dirname "$NTFY_URL_FILE")"
url_label="Disk, UPS, health, boot, and out-of-memory alerts sent to this machine's ntfy server"
# The token check asks the local server
stub_ntfy_curl
# Only you, nut, and root may read the URL and the token
echo http://127.0.0.1:2586/alerts > "$NTFY_URL_FILE"
echo tk_0123456789abcdefghijklmnopqrs > "$NTFY_TOKEN_FILE"
# macOS gives a new file its directory's group, wheel under /tmp
chgrp "$(id -gn)" "$NTFY_URL_FILE" "$NTFY_TOKEN_FILE"
chmod 640 "$NTFY_URL_FILE"
chmod 644 "$NTFY_TOKEN_FILE"
assert_exit 3 main --status
assert_contains "$RUN_OUTPUT" "missing    $url_label: $NTFY_TOKEN_FILE: it's $(id -un) $(id -gn) 644 (owner, group, mode), not $(id -un) $(id -gn) 640"
chmod 640 "$NTFY_TOKEN_FILE"
# An older ntfy.sh URL's topic was its secret, so status names only the host
echo https://ntfy.sh/0123456789abcdef0123 > "$NTFY_URL_FILE"
assert_exit 3 main --status
assert_contains "$RUN_OUTPUT" "missing    $url_label: the URL saved points at ntfy.sh, not this machine's ntfy server, so they fail; run just alerts"
assert_not_contains "$RUN_OUTPUT" 0123456789abcdef0123
echo http://127.0.0.1:2586/alerts > "$NTFY_URL_FILE"
echo not-a-token > "$NTFY_TOKEN_FILE"
assert_exit 3 main --status
assert_contains "$RUN_OUTPUT" "missing    $url_label: $NTFY_TOKEN_FILE doesn't hold an ntfy token"
assert_not_contains "$RUN_OUTPUT" not-a-token
echo tk_0123456789abcdefghijklmnopqrs > "$NTFY_TOKEN_FILE"

# A failed run stays reported until the files change, as a run before that says nothing about them
touch "$SANDBOX/units/user-dotfiles-health.service.failed"
assert_exit 3 main --status
assert_contains "$RUN_OUTPUT" "missing    Daily health alert's last run: its last run failed (exit-code)"
assert_exit 0 main
assert_file_not_contains "$STUB_LOG" "reset-failed"
echo "# changed" >> "$HOME/.local/share/dotfiles/health-alert/health-alert.sh"
assert_exit 0 main
assert_file_contains "$STUB_LOG" "systemctl --user reset-failed dotfiles-health.service"

# After a failed daemon-reload, the next run reloads even though the files match
echo "# changed" >> "$HOME/.config/systemd/user/dotfiles-health.service"
touch "$SANDBOX/units/reload-needed" "$SANDBOX/units/reload-fails"
assert_exit 1 main
rm "$SANDBOX/units/reload-fails"
assert_exit 0 main
assert_file_contains "$STUB_LOG" "systemctl --user daemon-reload"
[ ! -e "$SANDBOX/units/reload-needed" ] || fail "the units weren't reloaded"

# Status never prompts or changes anything, and checks what only root can read once sudo's
# credentials are cached
cache_sudo no
assert_read_only 0 main --status
assert_contains "$RUN_OUTPUT" "unverified ufw rules"
cache_sudo yes
assert_read_only 0 main --status
assert_contains "$RUN_OUTPUT" "ok         ufw rules"
assert_not_contains "$RUN_OUTPUT" "unverified"
test_done
