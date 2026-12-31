#!/bin/bash
# The step's functions call the replaced ones
# shellcheck disable=SC2329

# The claude-code step's settings merge for both accounts: your values kept, a value of your own
# replaced only on yes and per account, and the permission mode on a fresh install. Which hooks it
# registers: not ours beside another worktree hook, not without an executable copy or git wt, and
# never a second copy. The trust it adds in ~/.claude.json, keeping the rest of the file and its
# mode, and the wait for Claude Code's lock on it.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
# Claude Code's sandbox already works on Ubuntu; test-claude-sandbox.sh sets it up
stub_apt_packages bubblewrap socat
stub bwrap

load_script ai_tools/claude-code/install.sh

command -v jq &> /dev/null || skip "jq isn't installed"

settings="$HOME/.claude/settings.json"
mkdir -p "$HOME/.claude"

echo '{"permissions": {"allow": ["Bash(make lint)"], "deny": ["Read(~/secret)"], "ask": ["Bash(rm *)"]},
    "statusLine": {"command": "old.sh", "padding": 2, "refreshInterval": 11}}' > "$settings"
json_merge "$settings" "$(claude_code_settings)" > /dev/null
assert_eq '{"allow":["Bash(make lint)"],"deny":["Read(~/secret)"],"ask":["Bash(rm *)"]}' \
    "$(jq -c '.permissions | del(.defaultMode)' "$settings")" "your permissions after the merge"
assert_eq '{"command":"old.sh","padding":2,"refreshInterval":11,"type":"command"}' \
    "$(jq -c '.statusLine' "$settings")" "statusLine after the merge"
json_applied "$settings" "$(claude_code_settings)" || fail "settings not applied after json_merge"

# A fresh install's permission mode, pinned since a weaker one would be a security change
echo '{}' > "$settings"
json_merge "$settings" "$(claude_code_settings)" > /dev/null
assert_eq '{"defaultMode":"auto"}' "$(jq -c '.permissions' "$settings")" "permissions on a fresh install"

# The step afresh, with Claude Code installed
load_claude_step() {
    load_script ai_tools/claude-code/install.sh
    replace_fn claude_code_path 'echo "$HOME/.local/bin/claude"'
}

# A value of your own stays without a terminal and after a no, and goes after a yes. Keepable
# values share one loop, so one stands in for all.
export DOTFILES_BACKUP=no
interval() { jq -c '.statusLine.refreshInterval' "$settings"; }
echo '{}' > "$settings"
assert_exit 0 configure_claude_code
jq_edit "$settings" '.statusLine.refreshInterval = 11'
assert_exit 0 configure_claude_code
assert_eq 11 "$(interval)" "the refresh interval of your own without a terminal"
answer stdin
assert_exit 0 configure_claude_code <<< n
assert_eq 11 "$(interval)" "the refresh interval after no"
assert_exit 0 configure_claude_code <<< y
assert_eq 5 "$(interval)" "the refresh interval after yes"
answer no

# Claude Code would run another WorktreeCreate command too, and each makes its own worktree
load_claude_step
replace_fn claude_code_have_git_wt 'true'
replace_fn install_claude_code ':'
for event in WorktreeCreate WorktreeRemove; do
    jq -n --arg e "$event" '{hooks: {($e): [{hooks: [{type: "command", command: "my-hook.sh"}]}]}}' > "$settings"
    assert_exit 1 main
    assert_eq '["my-hook.sh"]' "$(jq -c '[.hooks | (.WorktreeCreate, .WorktreeRemove, .SessionEnd) // [] | .[].hooks[].command]' "$settings")" \
        "worktree hooks with another $event hook"
    assert_eq opus "$(jq -r '.model' "$settings")" "the model with another $event hook"
done

# Ours is removed from the events it registers once another WorktreeCreate or WorktreeRemove command
# appears, so they don't stack
jq -n '{hooks: {
    WorktreeCreate: [{hooks: [{type: "command", command: "~/.claude/hooks/worktree-hook.sh", timeout: 120}]},
        {hooks: [{type: "command", command: "my-hook.sh"}]}],
    WorktreeRemove: [{hooks: [{type: "command", command: "~/.claude/hooks/worktree-hook.sh", timeout: 120}]}],
    SessionEnd: [{hooks: [{type: "command", command: "~/.claude/hooks/worktree-hook.sh", timeout: 30}]}],
    Stop: [{hooks: [{type: "command", command: "~/.claude/hooks/worktree-hook.sh"}]}]}}' > "$settings"
assert_exit 1 main
assert_eq '{"WorktreeCreate":[{"hooks":[{"type":"command","command":"my-hook.sh"}]}],"Stop":[{"hooks":[{"type":"command","command":"~/.claude/hooks/worktree-hook.sh"}]}]}' \
    "$(jq -c '.hooks | del(.PreToolUse, .PostModelSwitch, .SessionStart, .UserPromptSubmit)' "$settings")" "hooks after removing ours beside another WorktreeCreate hook"
json_applied "$settings" "$(claude_code_settings)" || fail "settings not applied after removing our worktree hook"

# A drifted hook of ours is fixed, keeping keys and hooks of your own
load_claude_step
replace_fn claude_code_have_git_wt 'true'
echo '{}' > "$settings"
json_merge "$settings" "$(claude_code_settings)" > /dev/null
jq_edit "$settings" '.hooks.WorktreeCreate[0].hooks[0] += {type: "http", timeout: 5, x: 1}
    | .hooks.SessionEnd[0].hooks[0] |= del(.timeout)
    | .hooks.SessionEnd[0].hooks += [{type: "command", command: "other-hook.sh", timeout: 7}]'
assert_exit 1 json_applied "$settings" "$(claude_code_settings)"
json_merge "$settings" "$(claude_code_settings)" > /dev/null
assert_eq '[{"hooks":[{"type":"command","command":"~/.claude/hooks/worktree-hook.sh","timeout":120,"x":1}]}]' \
    "$(jq -c '.hooks.WorktreeCreate' "$settings")" "WorktreeCreate after fixing a drifted hook"
assert_eq '[{"hooks":[{"type":"command","command":"~/.claude/hooks/worktree-hook.sh","timeout":30},{"type":"command","command":"other-hook.sh","timeout":7}]}]' \
    "$(jq -c '.hooks.SessionEnd' "$settings")" "SessionEnd after fixing a missing timeout"
json_applied "$settings" "$(claude_code_settings)" || fail "settings not applied after fixing a drifted hook"

# The steps share keepable.sh, so loading codex mustn't change Claude Code's settings
load_script ai_tools/claude-code/install.sh
claude_settings="$(claude_code_settings)"
load_script ai_tools/codex/install.sh
assert_eq "$claude_settings" "$(claude_code_settings)" "Claude Code's settings after loading codex"

# git wt makes the worktree hook's worktrees, so the hook is registered only with it. A second merge
# adds no second copy.
load_script ai_tools/claude-code/install.sh
stub claude 'echo "{\"loggedIn\": true}"'
mkdir -p "$HOME/.local/bin"
ln -sf "$REPO_DIR/git/bin/git-wt" "$HOME/.local/bin/git-wt"
# Beside a hook of the user's, ours gets a group of its own, as theirs keeps its matcher
jq -n --arg ours "$CLAUDE_CODE_SUBAGENT_HOOK_COMMAND" '{hooks: {Stop: [{hooks: [{type: "command", command: "other"}]}],
    PreToolUse: [{matcher: "Agent", hooks: [{type: "command", command: $ours}, {type: "command", command: "mine"}]}]}}' > "$settings"
json_merge "$settings" "$(claude_code_settings)" > /dev/null
json_merge "$settings" "$(claude_code_settings)" > /dev/null
assert_eq '{"PostModelSwitch":1,"PreToolUse":2,"SessionEnd":1,"SessionStart":1,"Stop":1,"UserPromptSubmit":1,"WorktreeCreate":1,"WorktreeRemove":1}' \
    "$(jq -cS '.hooks | map_values([.[].hooks[]] | length)' "$settings")" "hooks per event"
assert_eq '["Agent",["mine"]] ["Agent|mcp__t3-code__delegate_task",["'"$CLAUDE_CODE_SUBAGENT_HOOK_COMMAND"'"]]' \
    "$(jq -c '.hooks.PreToolUse[] | [.matcher, [.hooks[].command]]' "$settings" | paste -sd' ' -)" "the subagent hook's group"
assert_eq '["other"]' "$(jq -c '[.hooks.Stop[].hooks[].command]' "$settings")" "Stop hooks"
json_applied "$settings" "$(claude_code_settings)" || fail "settings not applied after json_merge"

# A hook copy that isn't executable would make Claude Code fail to create worktrees, or every Agent
# call, so neither hook stays registered
failures="$TEST_FAILURES"
(
    replace_fn install_claude_code
    # shellcheck disable=SC2016 # expanded when it runs
    replace_fn install_scripts '
        mkdir -p "$(dirname "$CLAUDE_CODE_WORKTREE_HOOK")" && : > "$CLAUDE_CODE_WORKTREE_HOOK"
        : > "$CLAUDE_CODE_SUBAGENT_HOOK"
        chmod 644 "$CLAUDE_CODE_WORKTREE_HOOK" "$CLAUDE_CODE_SUBAGENT_HOOK"
        return 1'
    assert_exit 1 main
    assert_eq "null null null" \
        "$(jq -r '"\(.hooks.WorktreeCreate) \(.hooks.WorktreeRemove) \(.hooks.SessionEnd)"' "$settings")" \
        "worktree hooks with a hook copy that isn't executable"
    assert_eq '["mine"] null' \
        "$(jq -r '"\([.hooks.PreToolUse[].hooks[].command]) \(.hooks.PostModelSwitch)"' "$settings")" \
        "subagent hooks without an executable copy"
    assert_eq '["other"]' "$(jq -c '[.hooks.Stop[].hooks[].command]' "$settings")" "Stop hooks"
    [ "$TEST_FAILURES" -eq "$failures" ]
) || fail "removing the hooks' registration"
rm -f "$CLAUDE_CODE_WORKTREE_HOOK" "$CLAUDE_CODE_SUBAGENT_HOOK"

replace_fn install_claude_code
echo '{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "other"}]}]}}' > "$settings"
assert_exit 0 main
assert_eq '["PostModelSwitch","PreToolUse","SessionEnd","SessionStart","Stop","UserPromptSubmit","WorktreeCreate","WorktreeRemove"]' "$(jq -c '.hooks | keys' "$settings")" \
    "hooks registered with git wt"
rm "$HOME/.local/bin/git-wt"
assert_exit 1 main
assert_eq '["PostModelSwitch","PreToolUse","SessionStart","Stop","UserPromptSubmit"]' "$(jq -c '.hooks | keys' "$settings")" "hooks left after git wt went"

# Each account keeps a value of its own, and another WorktreeCreate hook keeps ours out of that
# account only
backup="$HOME/.claude-backup/settings.json"
ln -sf "$REPO_DIR/git/bin/git-wt" "$HOME/.local/bin/git-wt"
load_script ai_tools/claude-code/install.sh
rm -rf "$HOME/.claude" "$HOME/.claude-backup"
assert_exit 0 main
jq_edit "$backup" '.statusLine.refreshInterval = 11'
answer stdin
assert_exit 0 claude_code_in_backup configure_claude_code <<< n
assert_eq "11 5" "$(jq -r .statusLine.refreshInterval "$backup" "$settings" | paste -sd' ' -)" "each account's refresh interval"
answer no
jq_edit "$backup" '.hooks.WorktreeCreate += [{hooks: [{type: "command", command: "my-hook.sh"}]}]'
assert_exit 1 main
assert_eq '["my-hook.sh"]' "$(jq -c '[.hooks.WorktreeCreate[].hooks[].command]' "$backup")" "the backup account's create hooks"
assert_eq '["~/.claude/hooks/worktree-hook.sh"]' "$(jq -c '[.hooks.WorktreeCreate[].hooks[].command]' "$settings")" "main's create hooks"

# Each account trusts ~/Dev and each git repo in it, a worktree too, keeping the rest of its state
load_script ai_tools/claude-code/install.sh
state="$HOME/.claude.json"
backup_state="$HOME/.claude-backup/.claude.json"
trusted() { jq -c '[.projects | to_entries[] | select(.value.hasTrustDialogAccepted == true) | .key] | sort' "$1"; }
# The backup account's settings start afresh, without the hook above that fails the step
rm -f "$backup"
mkdir -p "$HOME/Dev/a/.git" "$HOME/Dev/js/b/.git" "$HOME/Dev/js/notes" "$HOME/Dev/js/wt" \
    "$HOME/Dev/js/b/packages/c/.git"
echo 'gitdir: elsewhere' > "$HOME/Dev/js/wt/.git"
dev_json="[\"$HOME/Dev\",\"$HOME/Dev/a\",\"$HOME/Dev/js/b\",\"$HOME/Dev/js/wt\"]"
echo '{"numStartups": 3, "projects": {"/elsewhere": {"allowedTools": ["x"]},
    "'"$HOME/Dev/a"'": {"hasTrustDialogAccepted": false, "lastCost": 1}}}' > "$state"
chmod 600 "$state"
rm -f "$backup_state"
assert_exit 0 main
assert_eq "$dev_json" "$(trusted "$state")" "main's trusted folders"
assert_eq "$dev_json" "$(trusted "$backup_state")" "the backup account's trusted folders"
assert_eq '3 ["x"] 1' "$(jq -c '[.numStartups, .projects["/elsewhere"].allowedTools, .projects["'"$HOME/Dev/a"'"].lastCost]' "$state" | jq -r 'map(tojson) | join(" ")')" \
    "the rest of main's state"
assert_eq "600 600" "$(file_mode "$state") $(file_mode "$backup_state")" "the state files' modes"

# The merge waits for Claude Code's lock, and takes over a stale one. A new repo gives it a change
# to make.
mkdir -p "$HOME/Dev/new/.git"
mkdir "$state.lock"
snapshot "$state"
# shellcheck disable=SC2034 # the step reads it
CLAUDE_CODE_LOCK_TRIES=2
assert_exit 1 claude_code_trust_dev
assert_unchanged "$state" "while Claude Code held its lock"
[ -d "$state.lock" ] || fail "the step removed Claude Code's held lock"
touch -t 202001010000 "$state.lock"
assert_exit 0 claude_code_trust_dev
assert_eq "[\"$HOME/Dev\",\"$HOME/Dev/a\",\"$HOME/Dev/js/b\",\"$HOME/Dev/js/wt\",\"$HOME/Dev/new\"]" \
    "$(trusted "$state")" "main's trusted folders after a stale lock"
[ ! -e "$state.lock" ] || fail "the step left the lock behind"
test_done
