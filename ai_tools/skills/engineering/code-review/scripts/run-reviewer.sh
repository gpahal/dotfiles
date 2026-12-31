#!/bin/bash
set -euo pipefail

# Run one reviewer through the Claude Code, Codex, or Antigravity CLI, read-only, and save its
# final answer.
# Usage: run-reviewer.sh <claude|codex|antigravity> <model> <effort> <prompt-file> <out-file>
#
# Run it from inside the repo under review: the reviewer works from the repo's root. Claude runs
# in restricted mode, which confines its file tools to the repo and the prompt file's directory
# (where the lead puts the diff files and any materialized head). It gets only the Read, Grep, and
# Glob tools, with no settings files or MCP servers loaded, since the user's allow rules would
# otherwise apply.
# Codex runs in its read-only sandbox, which blocks writes but not reads. It skips the user's
# config.toml and rules files, so no MCP servers, plugins, or auto-reviewer load, and it never
# asks for approval, so a command the sandbox blocks stays blocked.
# Antigravity (agy) gets read_file and commands in its terminal sandbox, which keeps the root and
# $HOME read-only, apart from caches, and has no network. It leaves /tmp writable, so the prompt
# file and the out-file must sit under ~/.local/state/code-review-council. Its settings for the run
# allow every command, so the guards run first: an allowed command runs unsandboxed when it sets
# BypassSandbox, or when the sandbox can't start, as under Ubuntu's AppArmor user-namespace
# restriction without the antigravity step's profile. The antigravity step's reviewer hook, which
# DOTFILES_AGY_REVIEWER=1 turns on, denies the bypass, web search, and every other tool but a few,
# so agy runs only once ~/.gemini/config/hooks.json runs the hook for every tool, the hook answers
# a bypass with a deny, the repo has no hooks of its own for agy to run outside the sandbox, and a
# run with no model call shows the sandbox starting. agy offers no way to see a hook fire without
# a model call, so the hook logs each call it judges: a run whose log shows no call, which can only
# mean agy skipped the hook, since the first call reads the prompt file, or whose agy log shows the
# sandbox off, is refused like a failed guard, so the lead doesn't retry it. The hook's log and
# agy's sit in a directory of their own, since the commands see the hook's path in their
# environment. The settings also deny file writes, MCP tools, URL fetches, and reads of the
# out-file's directory. The prompt file's directory gets a read rule rather than a place in agy's
# workspace, which would make it the commands' working directory. Headless agy ends the run when a
# tool would ask for approval, so nothing is left to ask. agy saves the run as a conversation, as
# it saves every run.
# Both need network access to reach their model, so a sandboxed caller must run this outside the
# sandbox. The out-file goes outside the prompt file's directory and the repo, so Claude can't
# read another run's answer, and Codex, which can read anything, won't come across one while
# searching the repo. The CLI's own log goes to <out-file>.log. A run that takes longer than
# REVIEWER_TIMEOUT seconds (default 1800, or 3600 at high effort and above) is stopped and counts
# as failed.

usage() {
    echo "usage: run-reviewer.sh <claude|codex|antigravity> <model> <effort> <prompt-file> <out-file>" >&2
    exit 2
}
[[ $# -eq 5 ]] || usage

family="$1"
model="$2"
effort="$3"
prompt="$4"
out="$5"

# Every CLI accepts these five efforts, apart from Gemini's models, which stop at xhigh.
case "$effort" in
    low | medium) default_timeout=1800 ;;
    high | xhigh | max) default_timeout=3600 ;;
    *)
        echo "run-reviewer.sh: unknown effort '$effort' (want low, medium, high, xhigh, or max)" >&2
        exit 2
        ;;
esac
timeout="${REVIEWER_TIMEOUT:-$default_timeout}"

if [[ ! -s "$prompt" ]]; then
    echo "run-reviewer.sh: prompt file '$prompt' is missing or empty" >&2
    exit 2
fi
if ! root="$(git rev-parse --show-toplevel 2>/dev/null)"; then
    echo "run-reviewer.sh: run this from inside the repo under review" >&2
    exit 2
fi
# Both CLIs run from the repo root, so a path relative to the caller's directory would miss.
# CDPATH could send cd elsewhere and make it print the path.
prompt_dir="$(CDPATH='' cd "$(dirname "$prompt")" && pwd)"
prompt="$prompt_dir/$(basename "$prompt")"
if ! out_dir="$(CDPATH='' cd "$(dirname "$out")" 2>/dev/null && pwd)"; then
    echo "run-reviewer.sh: the out-file's directory '$(dirname "$out")' doesn't exist" >&2
    exit 2
fi
out="$out_dir/$(basename "$out")"
log="$out.log"
# pwd -P, so a symlinked path to the same directory can't slip past
out_real="$(CDPATH='' cd "$out_dir" && pwd -P)/"
case "$out_real" in
    "$(CDPATH='' cd "$prompt_dir" && pwd -P)"/*)
        echo "run-reviewer.sh: the out-file '$out' is inside the prompt file's directory, which the reviewer can read. Put answers in a separate temp dir." >&2
        exit 2
        ;;
    "$(CDPATH='' cd "$root" && pwd -P)"/*)
        echo "run-reviewer.sh: the out-file '$out' is inside the repo under review, which the reviewer can read. Put answers in a separate temp dir." >&2
        exit 2
        ;;
esac

real() {
    CDPATH='' cd "$1" && pwd -P
}
agy_hooks="$HOME/.gemini/config/hooks.json"
agy_hook="$HOME/.gemini/antigravity-cli/hooks/reviewer-hook.sh"
# Whether agy's log shows its terminal sandbox on
agy_sandboxed() {
    grep -q "enabling terminal sandbox" "$1" 2>/dev/null && ! grep -q "Terminal sandbox unavailable" "$1"
}
if [[ "$family" == antigravity ]]; then
    state="$HOME/.local/state/code-review-council"
    state_real="$(real "$state" 2>/dev/null)" || state_real=""
    for path in "$prompt_dir" "$out_dir"; do
        case "$(real "$path")/" in
            "$state_real"/?*) [[ -n "$state_real" ]] && continue ;;
        esac
        echo "run-reviewer.sh: '$path' isn't under $state, so agy's sandbox could write there. Make the prompt's and the answers' directories there." >&2
        exit 2
    done
    # agy matches rules against resolved paths
    prompt_dir_real="$(real "$prompt_dir")"
    # agy's settings name both directories in JSON strings, inside rules' parentheses
    case "$out_real$prompt_dir_real" in
        *[[:cntrl:]\\\"\(\)]*)
            echo "run-reviewer.sh: the prompt's or the out-file's directory has a backslash, a double quote, a parenthesis, or a control character in it" >&2
            exit 2
            ;;
    esac
    if [[ -n "${GEMINI_HOME:-}" && "$GEMINI_HOME" != "$HOME/.gemini" ]]; then
        echo "run-reviewer.sh: GEMINI_HOME points away from ~/.gemini, where the antigravity step puts the reviewer hook" >&2
        exit 2
    fi
    # The entry the antigravity step sets, which a user could switch off with "enabled": false
    if ! command -v jq &>/dev/null ||
        ! jq -e --arg hook "$agy_hook" '.["dotfiles-reviewer"] == {"enabled": true, "PreToolUse":
            [{"matcher": ".*", "hooks": [{"type": "command", "command": $hook, "timeout": 10}]}]}' \
            "$agy_hooks" &>/dev/null ||
        ! DOTFILES_AGY_REVIEWER=1 "$agy_hook" <<<'{"toolCall": {"name": "run_command", "args": {"BypassSandbox": true}}}' 2>/dev/null |
        jq -e '.decision == "deny"' &>/dev/null; then
        echo "run-reviewer.sh: the reviewer hook in ~/.gemini/config/hooks.json isn't on for every tool, or doesn't deny sandbox bypass. Run: bash setup.sh antigravity, and check agy's /hooks" >&2
        exit 2
    fi
    for agy_repo_dir in .agents .agent _agents _agent; do
        if [[ -e "$root/$agy_repo_dir/hooks.json" ]]; then
            echo "run-reviewer.sh: the repo has $agy_repo_dir/hooks.json, which agy would run outside its sandbox" >&2
            exit 2
        fi
    done
    [[ "$effort" != max ]] || effort=xhigh
    # An empty agentMode is Default, where the workspace stays read-only in the sandbox: headless
    # runs otherwise start in Auto. request-review overrides a user's always-proceed.
    settings="{\"agentMode\":\"\",\"toolPermission\":\"request-review\",\"enableTerminalSandbox\":true,\"permissions\":{\"allow\":[\"command(*)\",\"read_file(${prompt_dir_real})\"],\"deny\":[\"write_file(*)\",\"mcp(*)\",\"read_url(*)\",\"read_file(${out_real%/})\"]}}"
    # Of the user's own directories, the sandbox shows commands only the workspace, so a linked
    # worktree's git needs the repo's .git added, read-only like the rest
    common_dir="$(real "$(git rev-parse --path-format=absolute --git-common-dir)")"
    case "$common_dir/" in
        "$(real "$root")"/*) common_dir="" ;;
    esac
    # The hook's log and agy's, apart from the answers, and removed after the run
    agy_run_dir="$(mktemp -d "$state_real/run.XXXXXX")"
    # /usage makes no model call, but starts the session that sets up the sandbox
    probe="$agy_run_dir/probe.log"
    (cd "$root" && agy --sandbox --settings "$settings" --log-file "$probe" --print-timeout 60s \
        --print /usage) </dev/null >/dev/null 2>"$probe.err" || true
    if ! agy_sandboxed "$probe"; then
        if grep -q "Terminal sandbox unavailable" "$probe" 2>/dev/null; then
            grep -h "Terminal sandbox unavailable" "$probe" >&2
            echo "run-reviewer.sh: agy's terminal sandbox doesn't start here, so its commands would run unsandboxed. Run: bash setup.sh antigravity" >&2
        else
            tail -n 5 "$probe.err" >&2 2>/dev/null || true
            echo "run-reviewer.sh: agy's sandbox check, a run of agy --print /usage, didn't show the sandbox starting" >&2
        fi
        rm -rf "$agy_run_dir"
        exit 2
    fi
fi
# The flag check in scripts/check-ai-settings.sh reads each family's flags from its case branch

# A retry reuses the same out-file, so clear the last attempt's answer first.
rm -f "$out" "$log"

drop_agy_run() {
    [[ -z "${agy_run_dir:-}" ]] || rm -rf "$agy_run_dir"
}
# $2 is the exit status: 2 for a guard that failed, which the lead doesn't retry
fail() {
    echo "run-reviewer.sh: $1" >&2
    [[ -s "$log" ]] && tail -n 20 "$log" >&2
    drop_agy_run
    exit "${2:-1}"
}

# Give the reviewer its own process group, so timeout and cancellation reach descendants even
# after their parent exits. This works in Bash 3.2 without Linux-only setsid.
set -m
case "$family" in
    claude)
        (cd "$root" && exec claude -p --model "$model" --effort "$effort" \
            --restricted --strict-mcp-config \
            --tools Read Grep Glob --permission-mode dontAsk --allowedTools Read Grep Glob \
            --add-dir "$prompt_dir" --no-session-persistence --output-format text \
            <"$prompt" >"$out" 2>"$log") &
        ;;
    codex)
        # multi_agent is off because --ephemeral sessions can't start sub-agents. Auth still
        # works without the user config: it lives in $CODEX_HOME/auth.json.
        codex exec --model "$model" -c "model_reasoning_effort=\"$effort\"" \
            -c 'approval_policy="never"' --ignore-user-config --ignore-rules \
            --sandbox read-only --disable multi_agent --ephemeral --cd "$root" \
            --output-last-message "$out" - \
            <"$prompt" >"$log" 2>&1 &
        ;;
    antigravity)
        add_dir=()
        [[ "$common_dir" == "" ]] || add_dir=(
            --add-dir "$common_dir"
        )
        # agy takes its prompt only as an argument, so it gets the prompt file's path
        # macOS's sandbox stops git reading files the user's git config includes, such as the
        # dotfiles' ~/.config/git/fsmonitor, and a review needs none of that config
        (cd "$root" && DOTFILES_AGY_REVIEWER=1 DOTFILES_AGY_REVIEWER_AUDIT="$agy_run_dir/hook.log" \
            GIT_CONFIG_GLOBAL=/dev/null exec agy --model "$model" --effort "$effort" --sandbox \
            --settings "$settings" --log-file "$agy_run_dir/agy.log" \
            ${add_dir[@]+"${add_dir[@]}"} \
            --disable-slash-commands --output-format text \
            --print "Read the file $prompt_dir_real/$(basename "$prompt") and do what it says." \
            </dev/null >"$out" 2>"$log") &
        ;;
    *)
        echo "run-reviewer.sh: unknown family '$family' (want claude, codex, or antigravity)" >&2
        exit 2
        ;;
esac
pid=$!
set +m

# The watchdog drops this script's stdout and stderr, and kills its sleep when it's stopped, so
# no leftover process keeps a caller's pipe open until the timeout. The trap is set before the
# sleep starts, and finds it with jobs -p rather than a variable, so a stop that arrives as the
# sleep starts still kills it. wait returns early when the trap's signal arrives.
(
    exec >/dev/null 2>&1 </dev/null
    trap 'kill $(jobs -p) 2>/dev/null; exit 0' TERM
    sleep "$timeout" &
    if wait "$!"; then
        kill -TERM -- "-$pid" 2>/dev/null || true
        sleep 1
        kill -KILL -- "-$pid" 2>/dev/null || true
    fi
) &
watchdog=$!

# A cancelled runner (the lead's tool call stopped, or its terminal closed) stops the reviewer and
# the watchdog too, instead of leaving them running until the timeout.
cleanup() {
    kill -TERM -- "-$pid" 2>/dev/null || true
    kill -KILL -- "-$pid" 2>/dev/null || true
    kill "$watchdog" 2>/dev/null || true
    wait "$pid" "$watchdog" 2>/dev/null || true
}
trap cleanup EXIT
trap 'trap - EXIT; cleanup; drop_agy_run; exit 130' INT
trap 'trap - EXIT; cleanup; drop_agy_run; exit 143' TERM
trap 'trap - EXIT; cleanup; drop_agy_run; exit 129' HUP

status=0
wait "$pid" || status=$?
cleanup
trap - EXIT INT TERM HUP

if [[ $status -ne 0 ]]; then
    # claude -p and agy --print can print errors to stdout, which went to the out-file.
    [[ "$family" != codex && -s "$out" ]] && cat "$out" >>"$log"
    rm -f "$out"
    fail "$family exited with status $status (a status of 143 means it ran past ${timeout}s)"
fi
[[ -s "$out" ]] || fail "$family reviewer wrote no answer to '$out'"
if [[ "$family" == antigravity ]]; then
    if [[ ! -s "$agy_run_dir/hook.log" ]]; then
        rm -f "$out"
        fail "agy didn't run the reviewer hook, so its commands could have left the sandbox. Its answer is dropped. Check ~/.gemini/config/hooks.json with agy's /hooks" 2
    fi
    if ! agy_sandboxed "$agy_run_dir/agy.log"; then
        rm -f "$out"
        fail "agy's log doesn't show its terminal sandbox on for the run, so its answer is dropped" 2
    fi
    drop_agy_run
fi
