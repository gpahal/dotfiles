#!/bin/bash
set -uo pipefail

# Claude Code's PreToolUse hook on Agent and T3 Code's delegate_task, and its PostModelSwitch hook.
# It refuses a worktree for an agent that only reads: a review or research delegate, or an Explore or
# Plan agent. Each would take minutes and gigabytes, and stay behind. The hooks also start a Fable lead's
# subagents on Opus, every other lead's on its own model, and all at the lead's effort, unless the
# call names a model or effort. Without it, a subagent runs on the lead's model at medium effort.
# Hook input carries no model, so PostModelSwitch records each switch against the Claude Code
# process; without a record, the hook reads --model from that process's arguments, then
# ANTHROPIC_MODEL, then the settings' model. Forks keep the lead's model and effort.
# A changed call returns "allow", since auto mode refuses a changed Agent call without it, so auto
# mode doesn't review that subagent's start, only its actions and its report.
# Any failure leaves the call as it was. Nothing may wait for input.

command -v jq &> /dev/null || exit 0
input="$(cat)"
exec < /dev/null

STATE_DIR="${TMPDIR:-/tmp}"
STATE_DIR="${STATE_DIR%/}/claude-subagent-hook-$(id -u)"
# The Claude Code process, which sets CLAUDE_PID in its hooks' environment
pid="${CLAUDE_PID:-}"
case "$pid" in
    '' | *[!0-9]*) pid="" ;;
esac

# A process's start time, which tells a record of an ended process from one of a new process that
# reuses its PID
started() {
    ps -o lstart= -p "$1" 2> /dev/null
}

state_dir_ok() {
    [ -d "$STATE_DIR" ] && [ ! -L "$STATE_DIR" ] && [ -O "$STATE_DIR" ]
}

# Records the model switched to, as two lines: the process's start time and the model
record_switch() {
    local model start file record
    model="$(jq -r '.to_model // "" | tostring' <<< "$input" 2> /dev/null)" || return 0
    [ -n "$model" ] && [ -n "$pid" ] || return 0
    start="$(started "$pid")" && [ -n "$start" ] || return 0
    (umask 077 && mkdir -p "$STATE_DIR") 2> /dev/null && state_dir_ok || return 0
    printf '%s\n%s\n' "$start" "$model" > "$STATE_DIR/$pid.tmp" &&
        mv -f "$STATE_DIR/$pid.tmp" "$STATE_DIR/$pid" || return 0
    # Drop the records of processes that ended
    for file in "$STATE_DIR"/*; do
        record="${file##*/}"
        case "$record" in
            '' | *[!0-9]*) continue ;;
        esac
        kill -0 "$record" 2> /dev/null || rm -f "$file"
    done
}

# The model a settings file sets, if any
settings_model() {
    [ -f "$1" ] && jq -r '.model // empty | tostring' "$1" 2> /dev/null
}

# The lead's model: the last switch recorded for this process, its --model, ANTHROPIC_MODEL, or the
# settings' model, in Claude Code's order. Prints nothing when none says.
lead_model() {
    local start="" recorded="" model="" word take=false dir file
    if [ -n "$pid" ] && state_dir_ok && [ -f "$STATE_DIR/$pid" ]; then
        { IFS= read -r start && IFS= read -r recorded; } < "$STATE_DIR/$pid"
        if [ -n "$recorded" ] && [ "$start" == "$(started "$pid")" ]; then
            echo "$recorded"
            return 0
        fi
    fi
    if [ -n "$pid" ]; then
        set -f
        # shellcheck disable=SC2046 # split into words, globbing off
        for word in $(ps -ww -o args= -p "$pid" 2> /dev/null); do
            if "$take"; then
                model="$word"
                take=false
            elif [ "$word" == --model ]; then
                take=true
            elif [ "${word#--model=}" != "$word" ]; then
                model="${word#--model=}"
            fi
        done
        set +f
        if [ -n "$model" ]; then
            echo "$model"
            return 0
        fi
    fi
    if [ -n "${ANTHROPIC_MODEL:-}" ]; then
        echo "$ANTHROPIC_MODEL"
        return 0
    fi
    dir="${CLAUDE_PROJECT_DIR:-$PWD}/.claude"
    for file in "$dir/settings.local.json" "$dir/settings.json" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"; do
        model="$(settings_model "$file")"
        if [ -n "$model" ]; then
            echo "$model"
            return 0
        fi
    done
}

refuse_worktree() {
    jq -ce 'select(.tool_input.isolation == "worktree")
        | select(if .tool_name == "Agent" then .tool_input.subagent_type | IN("Explore", "Plan")
            else .tool_input.role | IN("review", "research") end)
        | {hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
            permissionDecisionReason: "An agent that only reads gets no worktree. Leave isolation out, so it works in this checkout, tell it to change nothing, and change nothing here yourself until it is done."}}' \
        <<< "$input" 2> /dev/null
}

rewrite_agent() {
    local subagent_type="" model="" call_effort="" effort="" opus=false
    eval "$(jq -r '@sh "subagent_type=\(.tool_input.subagent_type // "" | tostring)
        model=\(.tool_input.model // "" | tostring) call_effort=\(.tool_input.effort // "" | tostring)
        effort=\(.effort.level // .effort // "" | tostring)"' <<< "$input" 2> /dev/null)" || return 0
    [ "$subagent_type" != fork ] || return 0
    # The Agent tool's effort values. A subagent with the lead's model already runs at medium.
    case "$effort" in
        low | medium | high | xhigh | max) ;;
        *) effort="" ;;
    esac
    [ -z "$call_effort" ] || effort=""
    if [ -z "$model" ]; then
        case "$(lead_model)" in
            *[Ff]able*) opus=true ;;
        esac
    fi
    "$opus" || [ "$effort" != medium ] || effort=""
    "$opus" || [ -n "$effort" ] || return 0
    jq -c --argjson opus "$opus" --arg effort "$effort" '{hookSpecificOutput: {
        hookEventName: "PreToolUse", permissionDecision: "allow",
        updatedInput: (.tool_input + (if $opus then {model: "opus"} else {} end)
            + (if $effort != "" then {effort: $effort} else {} end))}}' <<< "$input" 2> /dev/null
}

case "$(jq -r '.hook_event_name // ""' <<< "$input" 2> /dev/null)" in
    PostModelSwitch) record_switch ;;
    PreToolUse)
        refuse_worktree ||
            [ "$(jq -r '.tool_name // ""' <<< "$input" 2> /dev/null)" != Agent ] || rewrite_agent
        ;;
esac
exit 0
