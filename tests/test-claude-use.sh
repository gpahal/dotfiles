#!/bin/bash

# claude-use and the claude functions in zsh/functions.zsh. claude-use switches only the Claude
# model selections in T3 Code's settings, keeping the rest and the file's mode, and leaves them
# alone without the Claude Backup provider. claude runs the chosen account, main with
# CLAUDE_CONFIG_DIR unset, and a CLAUDE_CONFIG_DIR of your own wins.
# claude and codex start in T3 Code's slice when a systemd user manager answers, and plainly when
# none does.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
command -v jq &> /dev/null || skip "jq isn't installed"

USE="$REPO_DIR/ai_tools/claude-code/claude-use.sh"
T3="$HOME/.t3/userdata/settings.json"

# No systemd user manager until the last cases, as on macOS
stub systemd-run 'exit 1'
# shellcheck disable=SC2016 # expanded when the stub runs
stub claude '[ "$1 $2" != "auth status" ] || { echo "{\"loggedIn\": true}"; exit 0; }
echo "CLAUDE_CONFIG_DIR=${CLAUDE_CONFIG_DIR-unset} $*"'

use() {
    run "$BASH" "$USE" "$@"
}

# Each Claude selection follows, at the top level and per project; Codex's and the providers stay
mkdir -p "${T3%/*}"
printf '%s\n' '{
  "defaultModelSelection": {"instanceId": "claudeAgent", "model": "claude-opus-5-5", "options": [{"id": "effort", "value": "medium"}]},
  "textGenerationModelSelection": {"instanceId": "claudeAgent", "model": "claude-haiku-5-5"},
  "sourceControlWriterModelSelection": {"instanceId": "codex", "model": "gpt-6.1-sol"},
  "providerInstances": {"claudeBackup": {"driver": "claudeAgent", "displayName": "Claude Backup", "config": {"homePath": "~/.claude-backup"}}},
  "projectSettingsOverrides": {
    "p1": {"defaultModelSelection": {"instanceId": "claudeAgent", "model": "claude-sonnet-5-5"}},
    "p2": {"defaultModelSelection": {"instanceId": "codex", "model": "gpt-6.1-sol"}, "defaultAutoPull": false}
  }
}' > "$T3"
chmod 600 "$T3"
instances() {
    jq -r '[.defaultModelSelection, .textGenerationModelSelection, .sourceControlWriterModelSelection,
        .projectSettingsOverrides.p1.defaultModelSelection, .projectSettingsOverrides.p2.defaultModelSelection]
        | map(.instanceId) | join(" ")' "$T3"
}
before="$(jq -S 'del(.. | .instanceId?)' "$T3")"
use backup
assert_eq "claudeBackup claudeBackup codex claudeBackup codex" "$(instances)" "the selections on backup"
assert_eq "$before" "$(jq -S 'del(.. | .instanceId?)' "$T3")" "the rest of T3 Code's settings"
assert_eq -rw------- "$(/bin/ls -l "$T3" | cut -c1-10)" "the settings file's mode"
use main
assert_eq "claudeAgent claudeAgent codex claudeAgent codex" "$(instances)" "the selections back on main"

# Without the Claude Backup provider, T3 Code would get a default it can't run
jq_edit "$T3" 'del(.providerInstances)'
snapshot "$T3"
use backup
assert_eq 1 "$RUN_STATUS" "switching without T3 Code's Claude Backup provider"
assert_unchanged "$T3" "after switching without the Claude Backup provider"

command -v zsh &> /dev/null || skip "zsh isn't installed"
mkdir -p "$SANDBOX/bin"
ln -s "$USE" "$SANDBOX/bin/claude-use"
in_zsh() {
    PATH="$SANDBOX/bin:$PATH" zsh -fc "compdef() { :; }; autoload -U add-zsh-hook
        source '$REPO_DIR/zsh/functions.zsh'; $1"
}
use main > /dev/null
assert_eq "CLAUDE_CONFIG_DIR=unset -p hi" "$(CLAUDE_CONFIG_DIR="$HOME/.claude-backup" in_zsh 'claude -p hi')" \
    "claude on main from a backup session's shell"
use backup > /dev/null
assert_eq "CLAUDE_CONFIG_DIR=$HOME/.claude-backup x" "$(in_zsh 'claude x')" "claude on backup"
assert_eq "CLAUDE_CONFIG_DIR=$SANDBOX/mine x" "$(CLAUDE_CONFIG_DIR="$SANDBOX/mine" in_zsh 'claude x')" \
    "claude with a CLAUDE_CONFIG_DIR of your own"

# With a systemd user manager, claude and codex start in a scope under T3 Code's slice, where the
# heavy step caps every agent session together, and with a cap of its own
# shellcheck disable=SC2016 # expanded when the stub runs
stub systemd-run 'while [ "$1" != -- ]; do printf "%s " "$1"; shift; done; shift; exec "$@"'
stub codex 'echo "codex $*"'
scope="--user --scope --quiet --collect --slice=app-t3code-terminal.slice -p OOMPolicy=continue -p MemoryMax=15% -p MemorySwapMax=0"
assert_eq "$scope CLAUDE_CONFIG_DIR=$HOME/.claude-backup x" "$(in_zsh 'claude-backup x')" "claude with a user manager"
assert_eq "$scope codex y" "$(in_zsh 'codex y')" "codex with a user manager"
# Where the manager can't be reached, the CLI still starts
stub systemd-run 'exit 1'
assert_eq "codex y" "$(in_zsh 'codex y')" "codex without a user manager"
test_done
