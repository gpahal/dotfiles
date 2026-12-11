#!/bin/bash
# shellcheck disable=SC2329 # the step calls the replaced functions

# The ubuntu step on a set-up machine. Status catches another sysctl.d file undoing the step's
# settings, root's commands come only from SBIN_PATH, a changed earlyoom drop-in restarts earlyoom,
# a watchdog driver that finds no device fails the step, and the disk encryption warning tells a
# passphrase that waits at the console on boot from one bound to the TPM.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
# shellcheck source=ubuntu-step-fixture.sh
source "$TESTS_DIR/ubuntu-step-fixture.sh"

ubuntu_step_setup
ubuntu_step_set_up

# earlyoom runs on the step's thresholds, so a changed drop-in is replaced and restarts it
echo "# older" > "$EARLYOOM_DROP_IN"
assert_exit 0 main
cmp -s "$REPO_DIR/ubuntu/systemd/earlyoom.conf" "$EARLYOOM_DROP_IN" || fail "earlyoom's drop-in wasn't replaced"
assert_file_contains "$STUB_LOG" "sudo systemctl restart earlyoom.service"

# A watchdog driver that finds no device fails the step, and status says why, since nothing would
# reset a hung machine
rm "$WATCHDOG_DEVICE"
touch "$SANDBOX/no-watchdog"
assert_exit 3 main --status
assert_contains "$RUN_OUTPUT" "the sp5100_tco driver found no watchdog on this board"
assert_exit 1 main
assert_contains "$RUN_OUTPUT" "No $WATCHDOG_DEVICE: the sp5100_tco driver found no watchdog on this board"
rm "$SANDBOX/no-watchdog"
assert_exit 0 main

# Another file raising an inotify limit further is fine; one lowering it is reported
SYSCTL_ITEM="Reboot 10 s after a kernel panic, and more inotify instances and watches ($SYSCTL_CONF)"
echo "fs.inotify.max_user_watches = 2097152" > "$SANDBOX/etc/sysctl.d/99-idea.conf"
echo "fs.inotify.max_user_watches=2097152" >> "$SANDBOX/sysctl-live"
assert_exit 0 main --status
assert_contains "$RUN_OUTPUT" "ok         $SYSCTL_ITEM"
rm "$SANDBOX/etc/sysctl.d/99-idea.conf"
echo "fs.inotify.max_user_watches = 8192" > "$SANDBOX/etc/sysctl.d/99-low.conf"
echo "fs.inotify.max_user_watches=8192" >> "$SANDBOX/sysctl-live"
assert_exit 3 main --status
assert_contains "$RUN_OUTPUT" "missing    $SYSCTL_ITEM: written but not in effect (fs.inotify.max_user_watches is 8192, set by $SANDBOX/etc/sysctl.d/99-low.conf; change or remove them there, and re-run the ubuntu step)"
rm "$SANDBOX/etc/sysctl.d/99-low.conf"
assert_exit 0 main

# sysctl is in /usr/sbin, which a user's PATH may lack. Root's commands come only from SBIN_PATH,
# never a user dir on PATH, or sudo would run a planted one.
mkdir -p "$SANDBOX/sbin" "$HOME/.cargo/bin"
mv "$STUB_DIR/sysctl" "$SANDBOX/sbin/"
printf '#!/bin/bash\n' > "$HOME/.cargo/bin/sysctl"
chmod +x "$HOME/.cargo/bin/sysctl"
# shellcheck disable=SC2034 # sbin_cmd reads it
SBIN_PATH="$SANDBOX/sbin"
user_path="$HOME/.cargo/bin:$(tr : '\n' <<< "$PATH" | grep -vxE '/usr/sbin|/sbin' | paste -sd: -)"
sysctl_without_sbin() { PATH="$user_path" sysctl_in_effect; }
assert_exit 0 sysctl_without_sbin
# shellcheck disable=SC2034 # sbin_cmd reads it
SBIN_PATH="$SANDBOX/no-such-dir"
PATH="$user_path" run sbin_cmd sysctl
assert_eq 1 "$RUN_STATUS" "sbin_cmd's exit status with sysctl only on PATH: $RUN_OUTPUT"
# Back to the stubs, so nothing later reaches the real sysctl
mv "$SANDBOX/sbin/sysctl" "$STUB_DIR/"
# shellcheck disable=SC2034 # sbin_cmd reads it
SBIN_PATH="$STUB_DIR"

stub lsblk 'case "$2" in
    TYPE) cat "$SANDBOX/lsblk-types" ;;
    FSTYPE,LABEL) cat "$SANDBOX/lsblk-labels" ;;
esac'
disk() { printf '%s\n' disk part "$@" > "$SANDBOX/lsblk-types"; }
labels() { printf '%s\n' "vfat " "$@" > "$SANDBOX/lsblk-labels"; }
disk
labels "ext4 "
run warn_disk_encryption
assert_eq "" "$RUN_OUTPUT" "warn_disk_encryption without encryption"
# A LUKS passphrase without TPM waits at the console on boot. systemd-cryptenroll keeps the label,
# so crypttab shows the TPM binding.
disk crypt lvm
labels "crypto_LUKS " "LVM2_member "
echo "dm_crypt-0 UUID=1234 none luks,tpm2-device=auto" > "$CRYPTTAB"
run warn_disk_encryption
assert_eq "" "$RUN_OUTPUT" "warn_disk_encryption with a disk bound to the TPM"
echo "dm_crypt-0 UUID=1234 none luks" > "$CRYPTTAB"
run warn_disk_encryption
assert_contains "$RUN_OUTPUT" "The disk is encrypted with a passphrase"
# snapd labels TPM-backed partitions ubuntu-<role>-enc
disk crypt crypt
labels "crypto_LUKS ubuntu-save-enc" "crypto_LUKS ubuntu-data-enc"
run warn_disk_encryption
assert_eq "" "$RUN_OUTPUT" "warn_disk_encryption with TPM-backed encryption"
disk crypt crypt crypt
labels "crypto_LUKS ubuntu-save-enc" "crypto_LUKS ubuntu-data-enc" "crypto_LUKS "
run warn_disk_encryption
assert_contains "$RUN_OUTPUT" "The disk is encrypted with a passphrase"
test_done
