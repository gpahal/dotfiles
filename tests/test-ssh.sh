#!/bin/bash

# The ssh step's edits to ~/.ssh/config: the Host * block it adds parses with this machine's ssh
# on either OS, a user's Host * block is never edited, and which lines count as already there,
# parsed as ssh does. It loads no LaunchAgent from a sandbox HOME, and --status reports, then
# apply fixes, a ~/.ssh or config mode ssh would refuse, judging a symlink by its target.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

load_script ssh/install.sh
as_os macos
stub launchctl '[ "$1" != print ] || exit 113'
# Your real home isn't the sandbox's
stub dscl 'echo "NFSHomeDirectory: /Users/me"'

host_star_count() {
    grep -c '^Host \*$' "$SSH_CONFIG" || true
}

assert_exit 0 main
assert_eq 1 "$(host_star_count)" "Host * blocks after the first run"
# Non-Apple ssh rejects UseKeychain without IgnoreUnknown above it
if ssh_bin="$(command -v ssh)"; then
    assert_exit 0 "$ssh_bin" -F "$SSH_CONFIG" -G example.com
fi
# A sandbox HOME isn't the real one, so the agent isn't loaded
assert_file_not_contains "$STUB_LOG" "launchctl bootstrap"

# A user's Host * block is never edited
printf 'Host *\n  ServerAliveInterval 60\n\nHost github.com\n  User git\n' > "$SSH_CONFIG"
snapshot "$SSH_CONFIG"
assert_exit 0 main
assert_unchanged "$SSH_CONFIG" "with your Host * block"

# ssh reads in order: IgnoreUnknown must precede UseKeychain
printf 'Host *\n  UseKeychain yes\n  IgnoreUnknown UseKeychain\n  AddKeysToAgent yes\n' > "$SSH_CONFIG"
assert_eq '  IgnoreUnknown UseKeychain' "$(host_star_missing)" "the lines missing with UseKeychain first"
# ssh keeps only the first IgnoreUnknown that applies
printf 'Host *\n  IgnoreUnknown ControlPersistX\n  IgnoreUnknown UseKeychain\n  AddKeysToAgent yes\n  UseKeychain yes\n' > "$SSH_CONFIG"
assert_eq '  IgnoreUnknown UseKeychain' "$(host_star_missing)" "the lines missing after another IgnoreUnknown"
# A commented-out line doesn't count
printf 'Host *\n  # IgnoreUnknown UseKeychain\n  AddKeysToAgent yes\n  UseKeychain yes\n' > "$SSH_CONFIG"
assert_eq '  IgnoreUnknown UseKeychain' "$(host_star_missing)" "the lines missing with IgnoreUnknown commented out"

# Only Host * alone counts as global, however it's written
printf 'Host * !box\n  IgnoreUnknown UseKeychain\n  AddKeysToAgent yes\n  UseKeychain yes\n' > "$SSH_CONFIG"
assert_eq "$(printf '  IgnoreUnknown UseKeychain\n  AddKeysToAgent yes\n  UseKeychain yes')" "$(host_star_missing)" \
    "the lines missing after Host * !box"
printf 'Host=*\n  IgnoreUnknown=UseKeychain\n  AddKeysToAgent yes\n  UseKeychain=yes\n' > "$SSH_CONFIG"
assert_eq "" "$(host_star_missing)" "the lines missing after Host=*"
printf 'host *\n  ignoreunknown foo,usekeychain\n  addkeystoagent yes\n  usekeychain yes\n' > "$SSH_CONFIG"
assert_eq "" "$(host_star_missing)" "the lines missing after host *"

# A UseKeychain above Host * needs IgnoreUnknown at the top of the file
printf 'Host github.com\n  UseKeychain yes\n' > "$SSH_CONFIG"
assert_exit 0 main
assert_eq '  IgnoreUnknown UseKeychain' "$(host_star_missing)" "the lines missing after a UseKeychain above Host *"
ignore_unknown_at_top || fail "a UseKeychain above Host * didn't call for IgnoreUnknown at the top"

# Settings above the first Host or Match line apply to every host
printf 'IgnoreUnknown UseKeychain\nAddKeysToAgent yes\nUseKeychain yes\n\nHost box\n  User me\n' > "$SSH_CONFIG"
snapshot "$SSH_CONFIG"
assert_eq "" "$(host_star_missing)" "the lines missing with the settings above every Host line"
assert_exit 0 main
assert_unchanged "$SSH_CONFIG" "with the settings above every Host line"

# A Match line with * isn't a Host * block
printf 'Match host *.corp.example exec "true"\n  User me\n' > "$SSH_CONFIG"
assert_exit 0 main
assert_eq 1 "$(host_star_count)" "Host * blocks after a Match line with *"

# Ubuntu gets only AddKeysToAgent, since its ssh rejects UseKeychain
as_os ubuntu
rm -rf "$HOME/.ssh" "$HOME/Library"
assert_exit 0 main
assert_eq "$(printf 'Host *\n  AddKeysToAgent yes')" "$(cat "$SSH_CONFIG")" "Ubuntu's config"
if ssh_bin="$(command -v ssh)"; then
    assert_exit 0 "$ssh_bin" -F "$SSH_CONFIG" -G example.com
fi
# A user's Host * block is left alone
printf 'Host box\n  User me\n\nHost *\n  ServerAliveInterval 60\n' > "$SSH_CONFIG"
snapshot "$SSH_CONFIG"
assert_exit 0 main
assert_unchanged "$SSH_CONFIG" "with your Host * block on Ubuntu"
assert_eq 600 "$(file_mode "$SSH_CONFIG")" "the config's mode"
printf 'Host *\n  AddKeysToAgent yes\n' > "$SSH_CONFIG"
# Too open a mode is fixed; a symlink is judged by its target
for case in "755 $HOME/.ssh 700" "644 $SSH_CONFIG 600"; do
    read -r bad path mode <<< "$case"
    label="Only you can read ~${path#"$HOME"} (mode $mode)"
    chmod "$bad" "$path"
    assert_exit 3 main --status
    assert_contains "$RUN_OUTPUT" "missing    $label"
    assert_exit 0 main
    assert_exit 0 main --status
    mv "$path" "$SANDBOX/real"
    ln -s "$SANDBOX/real" "$path"
    assert_exit 0 main --status
    assert_contains "$RUN_OUTPUT" "ok         $label"
    rm "$path"
    mv "$SANDBOX/real" "$path"
done
test_done
