#!/bin/bash

# The Claude Code and Codex subagent hooks: which spawn calls they change, and to what model and
# effort, from the lead's model and effort. test-claude-settings.sh and test-codex-config.sh cover
# their registration.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

command -v jq &> /dev/null || skip "jq isn't installed"
unset ANTHROPIC_MODEL CLAUDE_PROJECT_DIR CLAUDE_CONFIG_DIR CLAUDE_PID
export TMPDIR="$SANDBOX/tmp"
mkdir -p "$TMPDIR"
cd "$SANDBOX" || exit 1

claude_hook="$REPO_DIR/ai_tools/claude-code/subagent-hook.sh"
codex_hook="$REPO_DIR/ai_tools/codex/subagent-hook.sh"

# claude_call <effort> <tool_input JSON>: the hook's output for an Agent call
claude_call() {
    jq -nc --arg effort "$1" --argjson input "$2" \
        '{hook_event_name: "PreToolUse", tool_name: "Agent", effort: {level: $effort}, tool_input: $input}' |
        bash "$claude_hook"
}

# The changed call's model and effort, or "unchanged"
changed() {
    if [ -z "$1" ]; then
        echo unchanged
    else
        jq -r '.hookSpecificOutput | "\(.permissionDecision) \(.updatedInput.model) \(.updatedInput.effort) \(.updatedInput.prompt)"' <<< "$1"
    fi
}

# A process standing in for Claude Code, started with the lead's --model
lead() {
    bash -c 'sleep 60; :' claude --model="$1" &
    export CLAUDE_PID=$!
}

stop_lead() {
    kill "$CLAUDE_PID"
    wait "$CLAUDE_PID" 2> /dev/null || true
}

call='{"prompt": "p", "subagent_type": "general-purpose"}'

lead claude-fable-5-2
assert_eq "allow opus high p" "$(changed "$(claude_call high "$call")")" "a Fable lead's subagent"
# What the call names stays
assert_eq "allow sonnet high p" \
    "$(changed "$(claude_call high '{"prompt": "p", "model": "sonnet"}')")" "a Fable lead's call naming a model"
assert_eq "allow opus low p" \
    "$(changed "$(claude_call high '{"prompt": "p", "effort": "low"}')")" "a Fable lead's call naming an effort"
assert_eq unchanged "$(changed "$(claude_call high '{"prompt": "p", "subagent_type": "fork"}')")" "a fork"

# An agent that only reads gets no worktree, and one that writes keeps its own
decision() {
    jq -nc --arg tool "$1" --argjson input "$2" '{hook_event_name: "PreToolUse", tool_name: $tool, tool_input: $input}' |
        bash "$claude_hook" | jq -r '.hookSpecificOutput.permissionDecision'
}
t3=mcp__t3-code__delegate_task
assert_eq deny "$(decision "$t3" '{"task": "t", "role": "review", "isolation": "worktree"}')" "a reviewer with a worktree"
assert_eq deny "$(decision Agent '{"prompt": "p", "subagent_type": "Explore", "isolation": "worktree"}')" "an Explore agent with a worktree"
assert_eq "" "$(decision "$t3" '{"task": "t", "role": "review"}')" "a reviewer in the shared checkout"
assert_eq "" "$(decision "$t3" '{"task": "t", "role": "implementation", "isolation": "worktree"}')" "a builder with a worktree"

# A switch recorded for the process wins over its --model, and a switch back is recorded too
switch() {
    jq -nc --arg to "$1" '{hook_event_name: "PostModelSwitch", from_model: "x", to_model: $to}' | bash "$claude_hook"
}
switch claude-sonnet-5-5
assert_eq "allow null high p" "$(changed "$(claude_call high "$call")")" "after a switch from Fable to Sonnet"
assert_eq unchanged "$(changed "$(claude_call medium "$call")")" "a Sonnet lead at medium, the subagents' own effort"
switch fable
assert_eq "allow opus medium p" "$(changed "$(claude_call medium "$call")")" "after a switch to the fable alias"
ended="$CLAUDE_PID"
stop_lead

# Another process's record doesn't count, and the next switch drops an ended process's
lead claude-opus-5-5
assert_eq "allow null xhigh p" "$(changed "$(claude_call xhigh "$call")")" "an Opus lead at xhigh"
assert_eq unchanged "$(changed "$(claude_call ultrathink "$call")")" "an effort the Agent tool doesn't take"
switch claude-opus-5-5
records="$TMPDIR/claude-subagent-hook-$(id -u)"
[ -f "$records/$CLAUDE_PID" ] || fail "the switch wasn't recorded"
[ ! -e "$records/$ended" ] || fail "the record of an ended process wasn't dropped"
stop_lead

# Without a process, the settings' model counts
unset CLAUDE_PID
mkdir -p "$HOME/.claude"
echo '{"model": "fable"}' > "$HOME/.claude/settings.json"
assert_eq "allow opus high p" "$(changed "$(claude_call high "$call")")" "a Fable lead set in the settings"
assert_eq unchanged "$(changed "$(printf 'not json' | bash "$claude_hook")")" "input that isn't JSON"

# codex_call <model> <tool_name> <tool_input JSON> [<transcript>]
codex_call() {
    jq -nc --arg model "$1" --arg tool "$2" --argjson input "$3" --arg transcript "${4:-}" \
        '{hook_event_name: "PreToolUse", model: $model, tool_name: $tool, turn_id: "t2",
          transcript_path: $transcript, tool_input: $input}' | bash "$codex_hook"
}

codex_changed() {
    if [ -z "$1" ]; then
        echo unchanged
    else
        jq -r '.hookSpecificOutput | "\(.permissionDecision) \(.updatedInput.model) \(.updatedInput.reasoning_effort) \(.updatedInput.message)"' <<< "$1"
    fi
}

rollout="$SANDBOX/rollout.jsonl"
{
    echo '{"type":"turn_context","payload":{"turn_id":"t1","model":"gpt-6.2-astra","effort":"medium"}}'
    echo '{"type":"turn_context","payload":{"turn_id":"t2","model":"gpt-6.2-astra","effort":"xhigh"}}'
    echo '{"type":"turn_context","payload":{"turn_id":"t3","model":"gpt-6.2-astra","effort":"low"}}'
} > "$rollout"
spawn='{"task_name": "a", "message": "m"}'
assert_eq "allow gpt-6.2-sol xhigh m" \
    "$(codex_changed "$(codex_call gpt-6.2-astra collaborationspawn_agent "$spawn" "$rollout")")" \
    "an Astra lead's v2 spawn, at the turn's effort"
assert_eq "allow gpt-6.2-sol high m" "$(codex_changed "$(codex_call gpt-6.2-astra spawn_agent "$spawn")")" \
    "an Astra lead's v1 spawn without a rollout"
assert_eq "allow gpt-6.2-sol low m" \
    "$(codex_changed "$(codex_call gpt-6.2-astra spawn_agent '{"message": "m", "reasoning_effort": "low"}' "$rollout")")" \
    "a spawn naming an effort"
assert_eq unchanged "$(codex_changed "$(codex_call gpt-6.2-astra spawn_agent '{"message": "m", "model": "gpt-6.2-astra"}')")" \
    "a spawn naming a model"
assert_eq unchanged "$(codex_changed "$(codex_call gpt-6.2-sol collaborationspawn_agent "$spawn")")" "a Sol lead's spawn"
assert_eq unchanged "$(codex_changed "$(codex_call gpt-6.2-astra exec_command '{"cmd": "ls"}')")" "another tool"
test_done
