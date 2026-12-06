#!/bin/bash
# shellcheck disable=SC2329

# The codex step's config.toml edit through yq: its keys set, the rest of the file kept, comments
# included, values of your own kept, and no edit when yq would drop comments or change values.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

load_script ai_tools/codex/install.sh
# Keep the real ChatGPT app out of status
CHATGPT_BUNDLE="$SANDBOX/no-chatgpt-app.asar"
stub pgrep 'exit 1'
stub bwrap
stub codex 'echo "Logged in using ChatGPT" >&2'
as_os macos

# The step checks for mikefarah's yq $YQ_MIN_VERSION or newer first
codex_yq_new_enough || skip "mikefarah's yq $YQ_MIN_VERSION or newer isn't installed"

mkdir -p "$HOME/.codex"

get() {
    yq -p toml -o json -I=0 "$1" "$CODEX_CONFIG"
}

set_key() {
    yq -i -p toml -o toml "$1 = $2" "$CODEX_CONFIG"
}

# yq with its TOML output piped through the given command, as a yq bug would change it; unset -f
# yq restores it
yq_filtering() {
    YQ_FILTER=("$@")
    yq() {
        case "$*" in
            *"-o toml"*) command yq "$@" | "${YQ_FILTER[@]}" ;;
            *) command yq "$@" ;;
        esac
    }
}

# yq must keep every value and full-line comment through its rewrite
cat > "$CODEX_CONFIG" << 'EOF_CONFIG'
# Mine, at the top
notify = ["notify-send", "Codex"]
model = "x" # end-of-line comment
tui = { theme = "dark" }
developer_instructions = """
line one
line two"""
profile.fast = { model = "a", model_reasoning_effort = "low" }
analytics.enabled = true

[sandbox_workspace_write]
writable_roots = [
    "/a", # mine
    "/b",
]

[permissions.mine]
extends = ":workspace"

# A full-line comment
[mcp_servers.docs]
command = "npx"
args = ["-y", "docs-mcp"]
env = { A = "1", B = "2" }

[projects."/Users/me/Dev/x"]
trust_level = "trusted"

["a.b"]
k = 1

[[skills.config]]
path = "/a/SKILL.md"
enabled = false

[[skills.config]]
path = "/b/SKILL.md"
enabled = true
EOF_CONFIG
step_keys='del(.model_reasoning_effort, .model_verbosity, .model_reasoning_summary, .approval_policy,
    .approvals_reviewer, .sandbox_mode, .analytics, .feedback, .tui.status_line,
    .tui.notification_method, .mcp_oauth_credentials_store, .desktop)'
before="$(yq -p toml -o json -I=0 "$step_keys | sort_keys(..)" "$CODEX_CONFIG")"
assert_exit 0 configure_codex
assert_eq "$before" "$(yq -p toml -o json -I=0 "$step_keys | sort_keys(..)" "$CODEX_CONFIG")" \
    "the config's own values after the edit"
assert_file_contains "$CODEX_CONFIG" "# Mine, at the top"
assert_file_contains "$CODEX_CONFIG" "# A full-line comment"
assert_eq '"line one\nline two"' "$(get .developer_instructions)" "a multi-line string"
assert_eq 'false "dark"' "$(get .analytics.enabled) $(get .tui.theme)" "dotted and inline tables the step sets"
first="$(cat "$CODEX_CONFIG")"
assert_exit 0 configure_codex
assert_contains "$RUN_OUTPUT" "already set"
assert_eq "$first" "$(cat "$CODEX_CONFIG")" "config.toml after a second run"

rm -f "$CODEX_CONFIG"
assert_exit 0 configure_codex
assert_eq '"workspace-write"' "$(get .sandbox_mode)" "sandbox_mode on a fresh install"
assert_eq '"on-request"' "$(get .approval_policy)" "approval_policy on a fresh install"
assert_eq '"auto_review"' "$(get .approvals_reviewer)" "approvals_reviewer on a fresh install"

as_os ubuntu
rm -f "$CODEX_CONFIG"
assert_exit 0 configure_codex
replace_fn bwrap_works 'true'
stub brew 'exit 1'
set_key .desktop.followUpQueueMode '"queue"'
run status
assert_contains "$RUN_OUTPUT" "ok         Settings in ~/.codex/config.toml"
assert_not_contains "$RUN_OUTPUT" "followUpQueueMode"
assert_exit 0 configure_codex
assert_contains "$RUN_OUTPUT" "already set"
assert_eq '"queue"' "$(get .desktop.followUpQueueMode)" "a [desktop] key already there on Ubuntu"
run status
assert_not_contains "$RUN_OUTPUT" ".credentials.json"
echo '{}' > "$CODEX_CREDENTIALS"
chmod 644 "$CODEX_CREDENTIALS"
run status
assert_contains "$RUN_OUTPUT" "missing    Codex's MCP tokens, ~/.codex/.credentials.json, readable only by you"
codex_items
assert_exit 0 items_apply codex_credentials_private
assert_contains "$RUN_OUTPUT" "Made Codex's MCP tokens, ~/.codex/.credentials.json, readable only by you"
assert_eq 600 "$(file_mode "$CODEX_CREDENTIALS")" "the tokens' mode after the step"
assert_exit 0 items_apply codex_credentials_private
assert_eq "" "$RUN_OUTPUT" "a second run's output"
run status
assert_contains "$RUN_OUTPUT" "ok         Codex's MCP tokens, ~/.codex/.credentials.json, readable only by you"
rm -f "$CODEX_CREDENTIALS"

printf 'model = "x"\n\n[tui.model_availability_nux]\n"gpt-6" = 1\n' > "$CODEX_CONFIG"
assert_exit 0 configure_codex
assert_eq '{"gpt-6":1}' "$(get .tui.model_availability_nux)" "[tui.model_availability_nux] beside a new [tui]"
assert_eq '["model-with-reasoning","current-dir","git-branch","context-used"]' "$(get .tui.status_line)" \
    "the status line beside it"

printf 'developer_instructions = """\n# Style\nBe brief.\n"""\nx = '"'''"'\n# raw\n'"'''"'\n# real\n[tui]\nnotifications = true\n' \
    > "$CODEX_CONFIG"
assert_exit 0 configure_codex
assert_eq '"# Style\nBe brief.\n"' "$(get .developer_instructions)" "a multi-line string holding a heading"
assert_file_contains "$CODEX_CONFIG" "# real"
assert_exit 0 configure_codex
assert_contains "$RUN_OUTPUT" "already set"
# Quotes that look like a multi-line string mustn't hide the comment after them
for repro in 'model = "o" # wrap in """ if needed\n# keep me\nz = 1\n' \
    'note = "it'"'''"'s"\n[tui]\nnotifications = true\n# keep me\nz = 1\n' \
    "lit = 'say \"\"\"'\n# keep me\nz = 1\n" 'esc = "a\\\\" # """\n# keep me\nz = 1\n'; do
    # shellcheck disable=SC2059 # the fixture's escapes
    printf "$repro" > "$CODEX_CONFIG"
    assert_exit 0 configure_codex
    assert_file_contains "$CODEX_CONFIG" "# keep me"
done
printf 'model = "x"\n# keep me\n[tui]\nnotifications = true\n' > "$CODEX_CONFIG"
snapshot "$CODEX_CONFIG"
yq_filtering grep -v '^# keep me'
assert_exit 1 configure_codex
assert_contains "$RUN_OUTPUT" "yq would drop comments from $CODEX_CONFIG while editing it; leaving it unchanged."
assert_unchanged "$CODEX_CONFIG" "though the step left it unchanged"
# A changed comment fails even when the comment count matches
printf 'model = "x"\n# keep me\n[tui]\nnotifications = true\n# tail\n' > "$CODEX_CONFIG"
snapshot "$CODEX_CONFIG"
yq_filtering sed 's/^# keep me$/# other/'
assert_exit 1 configure_codex
assert_contains "$RUN_OUTPUT" "yq would drop comments from $CODEX_CONFIG while editing it; leaving it unchanged."
assert_unchanged "$CODEX_CONFIG" "though the step left it unchanged"
unset -f yq

# yq 4.54.1 changes a top-level inline table after a dotted key; the stub stands in for that
printf 'model = "x"\n\n[tui.model_availability_nux]\n"gpt-6" = 1\n' > "$CODEX_CONFIG"
snapshot "$CODEX_CONFIG"
yq_filtering sed 's/"gpt-6"/"gpt-7"/; s/^gpt-6 /gpt-7 /'
assert_exit 1 configure_codex
assert_contains "$RUN_OUTPUT" "yq would change other values in $CODEX_CONFIG while editing it; leaving it unchanged."
assert_unchanged "$CODEX_CONFIG" "though the step left it unchanged"
unset -f yq

printf 'model = "x"\n[tui\n' > "$CODEX_CONFIG"
snapshot "$CODEX_CONFIG"
assert_exit 1 configure_codex
assert_contains "$RUN_OUTPUT" "is it valid TOML? Leaving it unchanged."
assert_unchanged "$CODEX_CONFIG" "though the step left it unchanged"

# A value of your own is replaced on yes; test-claude-settings.sh covers the rest of the consent
# matrix, which both steps share
repo_line='["model-with-reasoning","current-dir","git-branch","context-used"]'
printf 'model = "gpt-6.2-sol"\n' > "$CODEX_CONFIG"
set_key .tui.status_line '["model", "git-branch"]'
answer yes
assert_exit 0 configure_codex
assert_contains "$RUN_OUTPUT" "Codex's status line (tui.status_line) is [\"model\",\"git-branch\"], not the repo's"
assert_eq "$repo_line" "$(get .tui.status_line)" "the status line after yes"
load_script ai_tools/codex/install.sh
as_os macos
CHATGPT_BUNDLE="$SANDBOX/chatgpt-app.asar"
codex_desktop_keys > "$CHATGPT_BUNDLE"
[ -s "$CHATGPT_BUNDLE" ] || fail "no [desktop] keys found to check in the ChatGPT app"

stub brew 'exit 1'
replace_fn codex_cask_path 'echo "$STUB_DIR/codex"'
stub codex 'echo "Not logged in" >&2; exit 1'
run main --status
assert_contains "$RUN_OUTPUT" "missing    Signed in to Codex: run codex login"
assert_eq 3 "$RUN_STATUS" "status's exit when signed out"
assert_contains "$RUN_OUTPUT" "ok         ChatGPT app knows every [desktop] key the step sets"
# Without the app there's nothing to check the keys against, and the step doesn't install it
CHATGPT_BUNDLE="$SANDBOX/no-chatgpt-app.asar"
run main --status
assert_not_contains "$RUN_OUTPUT" "ChatGPT app"
assert_file_not_contains "$STUB_LOG" "chatgpt"

# ChatGPT may rewrite the config as it quits, so the step reads it after
printf '%s\n' 'model = "mine"' > "$CODEX_CONFIG"
replace_fn ensure_app_quit 'yq -i -p toml -o toml "del(.model)" "$CODEX_CONFIG"'
assert_exit 0 configure_codex
assert_eq '"gpt-6.2-sol"' "$(get .model)" "the model after ChatGPT removed yours as it quit"
load_script ai_tools/codex/install.sh

stub yq "echo 'yq (https://github.com/mikefarah/yq/) version v4.54.1'"
codex_yq_new_enough || fail "yq 4.54.1 counts as too old"
stub yq "echo 'yq (https://github.com/mikefarah/yq/) version v4.54.0'"
codex_yq_new_enough && fail "yq 4.54.0 counts as new enough"
run apply
assert_eq 1 "$RUN_STATUS" "apply's exit with yq 4.54.0"
assert_contains "$RUN_OUTPUT" "yq 4.54.0 isn't mikefarah's yq 4.54.1 or newer"
assert_file_not_contains "$STUB_LOG" "brew"
stub yq 'echo "yq 3.4.3"'
run main --status
assert_contains "$RUN_OUTPUT" "unknown    Settings in ~/.codex/config.toml: yq on PATH isn't mikefarah's yq 4.54.1 or newer"
assert_eq 3 "$RUN_STATUS" "status's exit with another yq"
rm -f "$STUB_DIR/yq"

# ~/Dev and each git repo in it are trusted, apart from one you marked untrusted
load_script ai_tools/codex/install.sh
as_os ubuntu
replace_fn bwrap_works 'true'
mkdir -p "$HOME/Dev/a/.git" "$HOME/Dev/js/b/.git" "$HOME/Dev/js/c/.git" "$HOME/Dev/js/notes"
printf '[projects."%s"]\ntrust_level = "untrusted"\n\n[projects."/elsewhere"]\ntrust_level = "trusted"\n' \
    "$HOME/Dev/js/c" > "$CODEX_CONFIG"
trust='.projects | to_entries | map("\(.key) \(.value.trust_level)") | sort | join(",")'
assert_exit 0 configure_codex
assert_eq "\"/elsewhere trusted,$HOME/Dev trusted,$HOME/Dev/a trusted,$HOME/Dev/js/b trusted,$HOME/Dev/js/c untrusted\"" \
    "$(get "$trust")" "the projects after the step"
first="$(cat "$CODEX_CONFIG")"
assert_exit 0 configure_codex
assert_contains "$RUN_OUTPUT" "already set"
assert_eq "$first" "$(cat "$CODEX_CONFIG")" "config.toml after a second run"
stub brew 'exit 1'
run status
assert_contains "$RUN_OUTPUT" "ok         Settings in ~/.codex/config.toml"
# A repo cloned later shows as missing until the step runs again
mkdir -p "$HOME/Dev/new/.git"
run status
assert_contains "$RUN_OUTPUT" "missing    Settings in ~/.codex/config.toml"

# The subagent hook joins hooks.json once its copy is executable, beside your hooks, and its entry
# is never edited after, as Codex's trust covers the entry
hooks="$HOME/.codex/hooks.json"
echo '{"hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "mine.sh"}]}]}}' > "$hooks"
assert_exit 1 register_codex_hook
assert_contains "$RUN_OUTPUT" "isn't executable"
run status
assert_contains "$RUN_OUTPUT" "missing    Subagent hook in ~/.codex/hooks.json"
hook_files copy_file > /dev/null
assert_exit 0 register_codex_hook
assert_eq '["Bash","spawn_agent$"] ["mine.sh","~/.codex/hooks/subagent-hook.sh"]' \
    "$(jq -r '[.hooks.PreToolUse[].matcher], [.hooks.PreToolUse[].hooks[].command] | tojson' "$hooks" | paste -sd' ' -)" \
    "PreToolUse hooks after the step"
jq_edit "$hooks" '.hooks.PreToolUse[1].hooks[0].timeout = 30'
assert_exit 0 register_codex_hook
assert_contains "$RUN_OUTPUT" "already in"
assert_eq 30 "$(jq '.hooks.PreToolUse[1].hooks[0].timeout' "$hooks")" "the timeout you set"
run status
assert_contains "$RUN_OUTPUT" "ok         Subagent hook in ~/.codex/hooks.json"
test_done
