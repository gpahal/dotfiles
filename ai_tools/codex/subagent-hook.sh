#!/bin/bash
set -uo pipefail

# Codex's PreToolUse hook on spawn_agent, which starts an Astra lead's subagents on Sol at the
# lead's effort, unless the call names a model or effort; every other lead's subagents keep its model.
# The input's model is the lead's live one. The input has no effort, so the hook reads the turn's
# from the session's rollout file, and uses high when that doesn't say, since a subagent switched
# to Sol without an effort runs at Sol's default, low. A role whose file sets a model still wins.
# Any failure leaves the call as it was. Nothing may wait for input.

SUBAGENT_MODEL="gpt-6.2-sol"
FALLBACK_EFFORT="high"

command -v jq &> /dev/null || exit 0
input="$(cat)"
exec < /dev/null

tool="" model="" call_model="" transcript="" turn=""
eval "$(jq -r '@sh "tool=\(.tool_name // "" | tostring) model=\(.model // "" | tostring)
    call_model=\(.tool_input.model // "" | tostring) transcript=\(.transcript_path // "" | tostring)
    turn=\(.turn_id // "" | tostring)"' <<< "$input" 2> /dev/null)" || exit 0

# Multi-agent v2 names the tool collaborationspawn_agent; v1, spawn_agent
case "$tool" in
    *spawn_agent) ;;
    *) exit 0 ;;
esac
case "$model" in
    *astra*) ;;
    *) exit 0 ;;
esac
[ -z "$call_model" ] || exit 0

# The effort of this turn's turn_context, or else of the last one
effort=""
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
    effort="$(grep -F '"type":"turn_context"' "$transcript" 2> /dev/null |
        jq -r --arg turn "$turn" 'select(.payload.turn_id == $turn or $turn == "") | .payload.effort // empty' 2> /dev/null |
        tail -n 1)"
    [ -n "$effort" ] || effort="$(grep -F '"type":"turn_context"' "$transcript" 2> /dev/null | tail -n 1 |
        jq -r '.payload.effort // empty' 2> /dev/null)"
fi
# Sol's efforts
case "$effort" in
    low | medium | high | xhigh | max | ultra) ;;
    *) effort="$FALLBACK_EFFORT" ;;
esac

jq -c --arg model "$SUBAGENT_MODEL" --arg effort "$effort" '{hookSpecificOutput: {
    hookEventName: "PreToolUse", permissionDecision: "allow",
    updatedInput: (.tool_input + {model: $model}
        + (if (.tool_input.reasoning_effort // "") == "" then {reasoning_effort: $effort} else {} end))}}' \
    <<< "$input" 2> /dev/null
exit 0
