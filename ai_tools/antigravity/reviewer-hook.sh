#!/bin/bash
set -uo pipefail

# agy's PreToolUse hook on every tool. It does nothing unless DOTFILES_AGY_REVIEWER is 1, which
# code-review-council's run-reviewer.sh sets for a Gemini reviewer. Then it lets through read_file,
# update_steps, manage_task, and run_command calls that stay in agy's terminal sandbox, and denies
# every other call: agy's settings can't stop a run_command that sets BypassSandbox, other tools,
# such as run_workflow and subagents, may run code outside the sandbox, and search_web could carry
# what the reviewer read out in its queries. agy lets a call through when a hook fails or prints
# nothing, so under the reviewer every path but an allowed call prints a deny. It adds each call's
# tool and decision to $DOTFILES_AGY_REVIEWER_AUDIT, so the runner can tell that agy ran the hook.
# Nothing may wait for input.

if [ "${DOTFILES_AGY_REVIEWER:-}" != 1 ]; then
    exec cat > /dev/null
fi
input="$(cat)"
exec < /dev/null

name=""
audit() {
    [ -z "${DOTFILES_AGY_REVIEWER_AUDIT:-}" ] ||
        printf '%s %s\n' "${name:-?}" "$1" >> "$DOTFILES_AGY_REVIEWER_AUDIT" 2> /dev/null || true
}
allow() {
    audit allow
    exit 0
}
deny() {
    audit deny
    printf '{"decision": "deny", "reason": "%s"}\n' "$1"
    exit 0
}

command -v jq &> /dev/null || deny "jq isn't installed, so this review allows no tools."
call="$(jq -r '.toolCall | [.name // "", (.args.BypassSandbox // false | tostring)] | @tsv' <<< "$input" 2> /dev/null)" ||
    deny "This review's hook couldn't read the call."
name="${call%%$'\t'*}"
bypass="${call#*$'\t'}"

case "$name" in
    read_file | update_steps | manage_task) allow ;;
    run_command)
        [ "$bypass" != false ] || allow
        deny "Commands run only in the terminal sandbox during this review."
        ;;
esac
deny "This review allows only read_file and run_command in the terminal sandbox."
