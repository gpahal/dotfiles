#!/bin/bash

# ubuntu/health-alert.sh: what status needs attention pushed to ntfy without repeats, a setup.sh
# that couldn't run, a missing or unrecorded checkout, the boot notice, the out-of-memory notice,
# and the ubuntu step's report of a failed last run.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
# shellcheck source=ubuntu-sandbox.sh
source "$TESTS_DIR/ubuntu-sandbox.sh"

export DOTFILES_NTFY_URL_FILE="$SANDBOX/ntfy-url" DOTFILES_BOOT_ID_FILE="$SANDBOX/boot_id"
export DOTFILES_NTFY_TOKEN_FILE="$SANDBOX/ntfy-token"
TOKEN=tk_0123456789abcdefghijklmnopqrs

# setup.sh prints $SANDBOX/out/setup and exits with $SANDBOX/exit/setup, in the recorded checkout
REPO="$SANDBOX/repo"
CHECKOUT="$HOME/.local/state/dotfiles/checkout"
mkdir -p "$(dirname "$CHECKOUT")"
echo "$REPO" > "$CHECKOUT"
mkdir -p "$REPO" "$SANDBOX/out" "$SANDBOX/exit"
install_health_alert "$SANDBOX/health-alert"
cat > "$REPO/setup.sh" << EOF
echo "setup \$*" >> "\$STUB_LOG"
cat "$SANDBOX/out/setup" 2> /dev/null
exit "\$(cat "$SANDBOX/exit/setup" 2> /dev/null || echo 0)"
EOF
ALERT="$SANDBOX/health-alert/health-alert.sh"
STATE="$HOME/.local/state/dotfiles/health-alert"
age_state() {
    local time hash
    read -r time hash < "$STATE"
    echo "$((time - $1)) $hash" > "$STATE"
}
stub_ntfy_curl
stub sleep

cat > "$SANDBOX/out/setup" << 'EOF'
=== dotfiles status ===
git:
  ok         ~/.gitconfig
ubuntu:
  ok         Sleep masked
  missing    Tailscale connected (run sudo tailscale up)
  unknown    Free space on /: df couldn't read it
  missing    Free space on /home: 8.3 GiB of 100.0 GiB (8%)
  info       ntfy URL set
  unverified Disk health (SMART): reading it needs root; run sudo -v, then status, to check it
claude-code:
  ok         Claude Code

Needs attention: ubuntu. Run: bash setup.sh ubuntu
EOF

echo 3 > "$SANDBOX/exit/setup"
# Not set up: both fail, so the units show failed, and nothing is pushed
assert_exit 1 "$BASH" "$ALERT" status
assert_contains "$RUN_OUTPUT" "The alerts aren't set up, so nothing was pushed. Run just ntfy-user"
assert_exit 1 "$BASH" "$ALERT" boot
assert_contains "$RUN_OUTPUT" "The alerts aren't set up"
assert_file_not_contains "$STUB_LOG" "curl"
assert_file_not_contains "$STUB_LOG" "setup"

# An older ntfy.sh URL is never pushed to; the push fails, naming only the host
echo "https://ntfy.sh/secret-topic" > "$DOTFILES_NTFY_URL_FILE"
echo "$TOKEN" > "$DOTFILES_NTFY_TOKEN_FILE"
assert_exit 1 "$BASH" "$ALERT" status
assert_contains "$RUN_OUTPUT" "won't push to ntfy.sh"
assert_contains "$RUN_OUTPUT" "Couldn't push the health alert to ntfy."
assert_not_contains "$RUN_OUTPUT" "secret-topic"
assert_file_not_contains "$STUB_LOG" "curl"
rm -f "$STATE"

# This machine's server gets the push, with the token on stdin
echo "http://127.0.0.1:2586/alerts" > "$DOTFILES_NTFY_URL_FILE"
assert_exit 0 "$BASH" "$ALERT" status
assert_file_contains "$STUB_LOG" "setup --status --for-alerts"
assert_file_contains "$STUB_LOG" "curl -q -fsS --proto =http --max-time 10 -H Title: Needs attention on $(hostname)"
assert_file_contains "$STUB_LOG" 'curl config: url = "http://127.0.0.1:2586/alerts"'
assert_file_contains "$STUB_LOG" "curl config: header = \"Authorization: Bearer $TOKEN\""
assert_file_contains "$STUB_LOG" "-H Title: Needs attention on $(hostname)"
assert_file_contains "$STUB_LOG" "Needs attention: ubuntu. Run: bash setup.sh ubuntu"
# A click on the desktop or the Mac shows the desktop's status (ntfy/actions.sh)
assert_file_contains "$STUB_LOG" "-H Tags: warning,action:linux-status"
# The all-clear and later alerts replace its notification
assert_file_contains "$STUB_LOG" "-H X-Sequence-ID: health"
assert_file_contains "$STUB_LOG" "ubuntu: Tailscale connected (run sudo tailscale up)"
assert_file_contains "$STUB_LOG" "ubuntu: Free space on /: df couldn't read it"
assert_file_not_contains "$STUB_LOG" "Sleep masked"
assert_file_not_contains "$STUB_LOG" "ntfy URL set"
assert_file_not_contains "$STUB_LOG" "Disk health"
assert_file_not_contains "$STUB_LOG" "Claude Code"
# Root-only items come back unverified, so the push says what wasn't checked
assert_file_contains "$STUB_LOG" "Not checked here, since they need root"
read -r first_time first_hash < "$STATE"
first_state="$(cat "$STATE")"

# Moved numbers, such as free space, don't make a new message
age_state 86400
sed -i.orig 's/8\.3 GiB/8.1 GiB/' "$SANDBOX/out/setup"
rm "$SANDBOX/out/setup.orig"
assert_exit 0 "$BASH" "$ALERT" status
assert_contains "$RUN_OUTPUT" "Unchanged since the last push on "
assert_contains "$RUN_OUTPUT" "; not pushing again until "
assert_file_not_contains "$STUB_LOG" "curl"

age_state 604800
assert_exit 0 "$BASH" "$ALERT" status
assert_file_contains "$STUB_LOG" "-H Title: Needs attention on $(hostname)"
read -r time hash < "$STATE"
assert_eq "$first_hash" "$hash" "the hash after the weekly push"
[ "$time" -ge "$first_time" ] || fail "the weekly push didn't record its time"

# A failed step's report is pushed too
cp "$SANDBOX/out/setup" "$SANDBOX/out/setup.report"
echo 1 > "$SANDBOX/exit/setup"
printf '%s\n' "=== dotfiles status ===" "codex:" "  missing    Codex" "" "Failed steps: t3-code" > "$SANDBOX/out/setup"
assert_exit 0 "$BASH" "$ALERT" status
assert_file_contains "$STUB_LOG" "Failed steps: t3-code"
assert_file_contains "$STUB_LOG" "codex: Codex"
assert_file_not_contains "$STUB_LOG" "Tailscale"
mv "$SANDBOX/out/setup.report" "$SANDBOX/out/setup"

# After a push, one all-clear, then nothing
echo 0 > "$SANDBOX/exit/setup"
assert_exit 0 "$BASH" "$ALERT" status
assert_file_contains "$STUB_LOG" "-H Title: All clear on $(hostname)"
assert_file_contains "$STUB_LOG" "-H Tags: white_check_mark -H X-Sequence-ID: health"
assert_file_contains "$STUB_LOG" "--data-raw Nothing needs attention any more."
assert_contains "$(cat "$STATE")" " clear"
assert_exit 0 "$BASH" "$ALERT" status
assert_contains "$RUN_OUTPUT" "Nothing needs attention."
assert_file_not_contains "$STUB_LOG" "curl"
rm "$STATE"
assert_exit 0 "$BASH" "$ALERT" status
assert_file_not_contains "$STUB_LOG" "curl"
echo "$first_state" > "$STATE"
# A crashed setup.sh checks nothing, so it's pushed and the unit fails
cp "$SANDBOX/out/setup" "$SANDBOX/out/setup.report"
printf '%s\n' "lib/common.sh: line 12: syntax error near unexpected token \`<<<'" "" > "$SANDBOX/out/setup"
echo 2 > "$SANDBOX/exit/setup"
assert_exit 1 "$BASH" "$ALERT" status
assert_contains "$RUN_OUTPUT" "setup.sh --status --for-alerts exited 2"
assert_file_contains "$STUB_LOG" "-H Title: Needs attention on $(hostname)"
assert_file_contains "$STUB_LOG" "Health check couldn't run: setup.sh exited 2"
assert_file_contains "$STUB_LOG" "setup.sh's last output: lib/common.sh: line 12: syntax error near unexpected token \`<<<'"
# The last line stays out of the hash, since it may change each run, e.g. a temp file name
printf '%s\n' "mktemp: /tmp/tmp.Xyz: something else" > "$SANDBOX/out/setup"
assert_exit 1 "$BASH" "$ALERT" status
assert_contains "$RUN_OUTPUT" "Unchanged since the last push"
assert_file_not_contains "$STUB_LOG" "curl"
# A setup.sh killed with no output, as by the OOM killer
echo "$first_state" > "$STATE"
: > "$SANDBOX/out/setup"
echo 137 > "$SANDBOX/exit/setup"
assert_exit 1 "$BASH" "$ALERT" status
assert_file_contains "$STUB_LOG" "Health check couldn't run: setup.sh exited 137"
assert_file_not_contains "$STUB_LOG" "last output"
echo 0 > "$SANDBOX/exit/setup"
mv "$SANDBOX/out/setup.report" "$SANDBOX/out/setup"

# No repo where the alert runs status
mv "$REPO" "$SANDBOX/repo.away"
assert_exit 1 "$BASH" "$ALERT" status
assert_file_contains "$STUB_LOG" "-H Title: Needs attention on $(hostname)"
assert_file_contains "$STUB_LOG" "--data-raw Health check couldn't run: no repo at $REPO; run bash setup.sh ubuntu where the repo is now"
assert_file_contains "$STUB_LOG" "-H Tags: warning,action:linux-health-log -H X-Sequence-ID: health"
mv "$SANDBOX/repo.away" "$REPO"
# No checkout recorded
mv "$CHECKOUT" "$SANDBOX/checkout.away"
assert_exit 1 "$BASH" "$ALERT" status
assert_file_contains "$STUB_LOG" "--data-raw Health check couldn't run: no checkout recorded in $CHECKOUT"
assert_file_not_contains "$STUB_LOG" "setup --status"
mv "$SANDBOX/checkout.away" "$CHECKOUT"

# A failed push leaves the state alone; a changed message is pushed despite a recent push
echo 3 > "$SANDBOX/exit/setup"
touch "$SANDBOX/curl-fails"
recent="$(date +%s) 12345"
echo "$recent" > "$STATE"
assert_exit 1 "$BASH" "$ALERT" status
assert_contains "$RUN_OUTPUT" "Couldn't push"
assert_not_contains "$RUN_OUTPUT" "secret-topic"
assert_eq "$recent" "$(cat "$STATE")" "the state after a failed push"
rm "$SANDBOX/curl-fails"
assert_exit 0 "$BASH" "$ALERT" status
assert_file_contains "$STUB_LOG" "-H Title: Needs attention on $(hostname)"
assert_not_contains "$(cat "$STATE")" " 12345"

echo 0 > "$SANDBOX/exit/setup"

chmod 000 "$DOTFILES_NTFY_URL_FILE"
if [ ! -r "$DOTFILES_NTFY_URL_FILE" ]; then
    assert_exit 1 "$BASH" "$ALERT" status
    assert_contains "$RUN_OUTPUT" "Save the URL again with just alerts."
else
    echo "Skipped the unreadable URL file case: root reads any file"
fi
chmod 644 "$DOTFILES_NTFY_URL_FILE"

# boot retries while the network comes up
echo boot-1 > "$DOTFILES_BOOT_ID_FILE"
assert_exit 0 "$BASH" "$ALERT" boot
assert_file_contains "$STUB_LOG" "-H Title: $(hostname) started"
assert_file_contains "$STUB_LOG" "-H X-Sequence-ID: boot"
assert_file_contains "$STUB_LOG" "--data-raw $(hostname) started at "
assert_file_not_contains "$STUB_LOG" "sleep"
# Once per boot, even if the user manager restarts it
assert_exit 0 "$BASH" "$ALERT" boot
assert_contains "$RUN_OUTPUT" "Already pushed the boot notice for this boot."
assert_file_not_contains "$STUB_LOG" "curl"
# A new boot, or an unreadable boot ID, pushes again
echo boot-2 > "$DOTFILES_BOOT_ID_FILE"
assert_exit 0 "$BASH" "$ALERT" boot
assert_file_contains "$STUB_LOG" "-H Title: $(hostname) started"
rm "$DOTFILES_BOOT_ID_FILE"
for _ in 1 2; do
    assert_exit 0 "$BASH" "$ALERT" boot
    assert_file_contains "$STUB_LOG" "-H Title: $(hostname) started"
done
echo boot-3 > "$DOTFILES_BOOT_ID_FILE"
touch "$SANDBOX/curl-fails"
assert_exit 1 "$BASH" "$ALERT" boot
assert_contains "$RUN_OUTPUT" "Couldn't push the boot notice to ntfy"
rm "$SANDBOX/curl-fails"
assert_exit 0 "$BASH" "$ALERT" boot
assert_file_contains "$STUB_LOG" "-H Title: $(hostname) started"

# kills pushes each process earlyoom ends, and nothing for its other lines. A process's SIGKILL
# replaces its SIGTERM, and a push that fails doesn't stop the next.
stub journalctl 'printf "%s\n" "mem avail:   900 of 58739 MiB ( 1.53%), swap free: 0 of 8191 MiB ( 0.00%)" \
    "low memory! at or below SIGTERM limits: mem  6.00%, swap 100.00%" \
    "sending SIGTERM to process 4242 uid 1000 \"node\": oom_score 823, oom_score_adj 200, VmRSS 24000 MiB, cmdline \"node sim.js\"" \
    "sending SIGKILL to process 4242 uid 1000 \"node\": oom_score 823, oom_score_adj 200, VmRSS 24000 MiB, cmdline \"node sim.js\"" \
    "process 4242 exited after 0.1 seconds"'
assert_exit 0 "$BASH" "$ALERT" kills
assert_file_contains "$STUB_LOG" "journalctl --follow --lines=0 --output=cat --unit=earlyoom.service"
assert_file_contains "$STUB_LOG" "-H Title: Out of memory on $(hostname) -H Priority: high -H Tags: warning -H X-Sequence-ID: oom-4242 --data-raw earlyoom ended a process to keep $(hostname) answering: SIGTERM to process 4242 uid 1000 \"node\": oom_score 823, oom_score_adj 200, VmRSS 24000 MiB, cmdline \"node sim.js\" -K -"
assert_eq 2 "$(grep -c "^curl .*X-Sequence-ID: oom-4242" "$STUB_LOG")" "pushes for one process's SIGTERM and SIGKILL"
touch "$SANDBOX/push-fails"
assert_exit 0 "$BASH" "$ALERT" kills
assert_eq 2 "$(grep -c "Couldn't push the out-of-memory notice to ntfy" <<< "$RUN_OUTPUT")" "failed pushes reported"
rm "$SANDBOX/push-fails"
# A log that can't be followed fails the unit, which restarts it
stub journalctl 'exit 1'
assert_exit 1 "$BASH" "$ALERT" kills

rm "$DOTFILES_NTFY_URL_FILE"
assert_exit 1 "$BASH" "$ALERT" boot
assert_contains "$RUN_OUTPUT" "The alerts aren't set up"
assert_file_not_contains "$STUB_LOG" "curl"

# --- the ubuntu step's status: a failed last run of an installed alert service ---
load_script ubuntu/install.sh

# A failed copy fails the files function, though the copies after it succeed
fails_first_copy() { [ "$1" != "$DOTFILES_DIR/ubuntu/health-alert.sh" ] && [ "$1" != "$DOTFILES_DIR/ubuntu/systemd/${HEALTH_UNITS[0]}" ]; }
copies_ok() { "$1" fails_first_copy || return 1; }
assert_exit 1 copies_ok health_alert_files
assert_exit 1 copies_ok health_unit_files
ubuntu_sandbox_paths
HEALTH_UNIT_DIR="$SANDBOX/units"
mkdir -p "$HEALTH_UNIT_DIR" "$SANDBOX/result"
stub systemctl '[ "$*" != "--user show -p Result --value ${!#}" ] || cat "$SANDBOX/result/${!#}" 2> /dev/null || true'
last_runs() {
    status_last_run "Daily health alert's last run" dotfiles-health.service
    status_last_run "Boot notice's last run" dotfiles-boot-notice.service
}
echo exit-code > "$SANDBOX/result/dotfiles-health.service"
run last_runs
assert_eq "" "$RUN_OUTPUT" "the last runs of units that aren't installed"
assert_file_not_contains "$STUB_LOG" "systemctl"
touch "$HEALTH_UNIT_DIR/dotfiles-health.service" "$HEALTH_UNIT_DIR/dotfiles-boot-notice.service"
run last_runs
assert_contains "$RUN_OUTPUT" "missing    Daily health alert's last run: its last run failed (exit-code); journalctl --user -u dotfiles-health.service says why"
assert_not_contains "$RUN_OUTPUT" "Boot notice"
echo success > "$SANDBOX/result/dotfiles-health.service"
echo timeout > "$SANDBOX/result/dotfiles-boot-notice.service"
run last_runs
assert_not_contains "$RUN_OUTPUT" "Daily health alert"
assert_contains "$RUN_OUTPUT" "missing    Boot notice's last run: its last run failed (timeout); journalctl --user -u dotfiles-boot-notice.service says why"

test_done
