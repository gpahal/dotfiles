#!/bin/bash
# Its functions run only through run or the step
# shellcheck disable=SC2329

# The T3 Code server settings filter: which of your values and keys it keeps, and how a yes to
# replacing your model or effort rewrites the default model selection.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

load_script ai_tools/t3-code/install.sh

settings="$HOME/settings.json"

merge_fixture() {
    printf '%s\n' "$1" > "$settings"
    json_merge "$settings" "$(t3_code_server_filter)" > /dev/null
    json_applied "$settings" "$(t3_code_server_filter)" || fail "a second run would change: $1"
}

rules='{"worktreeAfterDays":30,"worktreeOnDelete":true,"worktreeOnMerge":true,"worktreeSettledAfterDays":15,"worktreeUnchanged":true}'

# Your rules are replaced, and project overrides are left alone
merge_fixture '{
  "worktreeCleanup": {"mode": "custom", "rules": {"worktreeAfterDays": 7, "worktreeOnMerge": false, "worktreeOnDelete": false, "worktreeUnchanged": false}},
  "projectSettingsOverrides": {"p1": {"worktreeCleanup": {"mode": "off"}}}
}'
assert_eq "{\"mode\":\"custom\",\"rules\":$rules}" "$(jq -cS '.worktreeCleanup' "$settings")" "worktreeCleanup from other rules"
assert_eq '{"mode":"off"}' "$(jq -c '.projectSettingsOverrides.p1.worktreeCleanup' "$settings")" "project override"

# A rule the filter doesn't set keeps its value
merge_fixture '{"worktreeCleanup": {"mode": "custom", "rules": {"worktreeKeepWhen": "tracked-changes", "worktreeAfterDays": 7, "worktreeSettledAfterDays": null}}}'
assert_eq '{"mode":"custom","rules":{"worktreeAfterDays":30,"worktreeKeepWhen":"tracked-changes","worktreeOnDelete":true,"worktreeOnMerge":true,"worktreeSettledAfterDays":15,"worktreeUnchanged":true}}' \
    "$(jq -cS '.worktreeCleanup' "$settings")" "worktreeCleanup with rules from a newer T3 Code"

# The backup account's provider, set key by key, so a key T3 Code or you add stays, and Antigravity's,
# on unless you turned it off
merge_fixture '{"providerInstances": {"codex_work": {"driver": "codex"}, "claudeBackup": {"enabled": false, "accentColor": "red", "displayName": "Old"}, "antigravity": {"enabled": false}}}'
assert_eq '{"antigravity":{"driver":"antigravity","enabled":false},"claudeBackup":{"accentColor":"red","config":{"homePath":"~/.claude-backup"},"displayName":"Claude Backup","driver":"claudeAgent","enabled":false},"codex_work":{"driver":"codex"}}' \
    "$(jq -cS '.providerInstances' "$settings")" "the provider instances after a merge"
merge_fixture '{}'
assert_eq '{"driver":"antigravity","enabled":true}' "$(jq -cS '.providerInstances.antigravity' "$settings")" \
    "the Antigravity provider after a merge"

# Worktrees from origin's tip are never set, as T3 drops the default, so yours stays
merge_fixture '{}'
assert_eq null "$(jq '.newWorktreesStartFromOrigin' "$settings")" "newWorktreesStartFromOrigin after a merge"
merge_fixture '{"newWorktreesStartFromOrigin": false}'
assert_eq false "$(jq '.newWorktreesStartFromOrigin' "$settings")" "your newWorktreesStartFromOrigin after a merge"

# A model or effort of your own is kept without a terminal and replaced on yes with one
selection() { jq -cS '.defaultModelSelection' "$settings"; }
choose() {
    printf '%s\n' "$1" > "$settings"
    # Not in a subshell, which would lose the filter it rebuilds
    t3_code_choose_custom_values > "$SANDBOX/choose.out"
    json_merge "$settings" "$(t3_code_server_filter)" > /dev/null
    json_applied "$settings" "$(t3_code_server_filter)" || fail "a second run would change: $1"
}
# shellcheck disable=SC2034 # the step's functions read it
T3_CODE_SETTINGS="$settings"
ours='{"instanceId":"claudeAgent","model":"claude-opus-5-5","options":[{"id":"effort","value":"high"}]}'

codex='{"instanceId":"codex","model":"gpt-5.5","options":[{"id":"reasoningEffort","value":"medium"}]}'
choose "{\"defaultModelSelection\": $codex}"
assert_eq "$codex" "$(selection)" "a model of your own without a terminal"

choose '{"defaultModelSelection": {"instanceId": "claudeAgent", "model": "claude-opus-5-5", "options": [{"id": "effort", "value": "medium"}, {"id": "fastMode", "value": true}]}}'
assert_eq '{"instanceId":"claudeAgent","model":"claude-opus-5-5","options":[{"id":"effort","value":"medium"},{"id":"fastMode","value":true}]}' \
    "$(selection)" "an effort of your own without a terminal"

# Another instance's effort goes with its options, so it isn't asked about
answer stdin
printf '%s\n' '{"defaultModelSelection": {"instanceId": "codex", "model": "gpt-5.5", "options": [{"id": "effort", "value": "medium"}]}}' > "$settings"
t3_code_choose_custom_values <<< y > "$SANDBOX/choose.out"
assert_not_contains "$(cat "$SANDBOX/choose.out")" "effort"
json_merge "$settings" "$(t3_code_server_filter)" > /dev/null
assert_eq "$ours" "$(selection)" "the model selection after yes, from another instance with an effort"
answer no

# A custom Claude instance keeps its selection, and gets the repo's effort when it has none
claude_work='{"instanceId":"claude_work","model":"claude-opus-5-5","options":[{"id":"effort","value":"medium"}]}'
choose "{\"defaultModelSelection\": $claude_work}"
assert_eq "$claude_work" "$(selection)" "a custom Claude instance's model selection"
choose '{"defaultModelSelection": {"instanceId": "claude_work", "model": "claude-opus-5-5"}}'
assert_eq '{"instanceId":"claude_work","model":"claude-opus-5-5","options":[{"id":"effort","value":"high"}]}' \
    "$(selection)" "a custom Claude instance's model selection without an effort"

# An option of your own stays with the repo's effort
mine='{"instanceId":"claudeAgent","model":"claude-opus-5-5","options":[{"id":"effort","value":"high"},{"id":"fastMode","value":true}]}'
choose "{\"defaultModelSelection\": $mine}"
assert_eq "$mine" "$(selection)" "an option of your own"
answer yes
choose '{"defaultModelSelection": {"instanceId": "claudeAgent", "model": "claude-opus-5-5", "options": [{"id": "effort", "value": "medium"}, {"id": "fastMode", "value": true}]}}'
assert_eq "$mine" "$(selection)" "the model selection after replacing your effort"
# The repo's model has a fixed context window, so the one picked for yours goes when it's replaced
choose '{"defaultModelSelection": {"instanceId": "claudeAgent", "model": "claude-sonnet-5", "options": [{"id": "effort", "value": "medium"}, {"id": "contextWindow", "value": "200k"}]}}'
assert_eq "$ours" "$(selection)" "the model selection after replacing your model"

# claude-use's choice of the backup account stays, with your options, even when your model is replaced
backup='{"instanceId":"claudeBackup","model":"claude-opus-5-5","options":[{"id":"effort","value":"high"}]}'
choose '{"defaultModelSelection": {"instanceId": "claudeBackup", "model": "claude-sonnet-5", "options": [{"id": "effort", "value": "high"}]}}'
assert_eq "$backup" "$(selection)" "the backup account's model selection after replacing your model"
answer no

test_done
