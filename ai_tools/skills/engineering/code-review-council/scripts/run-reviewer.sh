#!/bin/bash
set -euo pipefail

# Run one reviewer through the Claude Code or Codex CLI, read-only unless --write, and save its
# final answer.
# Usage: run-reviewer.sh [--write <worktree>] <claude|codex> <model> <effort> <prompt-file> <out-file>
#
# Run it from inside the repo under review: the reviewer works from the repo's root. Claude runs
# in restricted mode, which confines its file tools to the repo and the prompt file's directory
# (where the lead puts the diff files and any materialized head). It gets only the Read, Grep, and
# Glob tools, with no settings files or MCP servers loaded, since the user's allow rules would
# otherwise apply.
# Codex runs in its read-only sandbox, which blocks writes but not reads. It skips the user's
# config.toml and rules files, so no MCP servers, plugins, or auto-reviewer load, and it never
# asks for approval, so a command the sandbox blocks stays blocked.
# Both need network access to reach their model, so a sandboxed caller must run this outside the
# sandbox. The out-file goes outside the prompt file's directory and the repo, so Claude can't
# read another run's answer, and Codex, which can read anything, won't come across one while
# searching the repo. The CLI's own log goes to <out-file>.log. A run that takes longer than
# REVIEWER_TIMEOUT seconds (default 1800, or 3600 at high effort and above) is stopped and counts
# as failed.
#
# With --write, the reviewer works from <worktree>, a worktree of the repo under review, where it
# may write files and run commands, with no network. The worktree's parent directory must hold
# only worktrees of this repo, one per reviewer, since the reviewer can't read that directory
# apart from its own worktree, nor the out-file's directory. Claude also gets Bash, which Claude
# Code's sandbox confines to writing in the worktree. Only those sandbox settings allow Bash, so a
# Claude that dropped them would deny Bash rather than run it unsandboxed. Codex runs under a
# permission profile in place of its read-only sandbox. Either can read any other file you can
# through its commands.

usage() {
    echo "usage: run-reviewer.sh [--write <worktree>] <claude|codex> <model> <effort> <prompt-file> <out-file>" >&2
    exit 2
}
worktree=""
if [[ "${1:-}" == --write ]]; then
    [[ $# -ge 2 ]] || usage
    worktree="$2"
    shift 2
fi
[[ $# -eq 5 ]] || usage

family="$1"
model="$2"
effort="$3"
prompt="$4"
out="$5"

# Both CLIs accept these five efforts, so one list covers both families.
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
# A JSON or TOML string, for a path the --write checks let through
quoted() {
    printf '"%s"' "$1"
}
dir="$root"
if [[ -n "$worktree" ]]; then
    if ! wt="$(real "$worktree" 2>/dev/null)"; then
        echo "run-reviewer.sh: the worktree '$worktree' doesn't exist" >&2
        exit 2
    fi
    root_real="$(real "$root")"
    common="$(real "$(git rev-parse --path-format=absolute --git-common-dir)")"
    # The top of a checkout of this repo, other than the one this runs from
    is_worktree() {
        local top
        top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
        [[ "$(real "$top")" == "$(real "$1")" && "$(real "$1")" != "$root_real" ]] || return 1
        [[ "$(real "$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)")" == "$common" ]]
    }
    if ! is_worktree "$wt"; then
        echo "run-reviewer.sh: '$worktree' isn't the top of a worktree of this repo, apart from the checkout you run this from" >&2
        exit 2
    fi
    runs="$(dirname "$wt")"
    for entry in "$runs"/* "$runs"/.[!.]* "$runs"/..?*; do
        [[ -e "$entry" || -L "$entry" ]] || continue
        if ! is_worktree "$entry"; then
            echo "run-reviewer.sh: '$entry' isn't a worktree of this repo, but sits beside the reviewer's worktree, where the reviewer can't read. Give the reviewers' worktrees a directory of their own." >&2
            exit 2
        fi
    done
    prompt_real="$(real "$prompt_dir")"
    for path in "$prompt" "$out"; do
        case "$(real "$(dirname "$path")")/" in
            "$runs"/*)
                echo "run-reviewer.sh: '$path' is inside the worktrees' directory. Keep the prompt and the answers out of it." >&2
                exit 2
                ;;
        esac
    done
    # Claude drops settings that don't parse, and Bash with them, so refuse what quoted() would
    # have to escape
    case "$wt$out_real$prompt_real" in
        *[[:cntrl:]\\\"]*)
            echo "run-reviewer.sh: a path the reviewer's sandbox names has a backslash, a double quote, or a control character in it" >&2
            exit 2
            ;;
    esac
    dir="$wt"
fi
# The flag check in scripts/check-ai-settings.sh reads each family's flags from its case branch
writable=false
[[ -z "$worktree" ]] || writable=true

# A retry reuses the same out-file, so clear the last attempt's answer first.
rm -f "$out" "$log"

fail() {
    echo "run-reviewer.sh: $1" >&2
    [[ -s "$log" ]] && tail -n 20 "$log" >&2
    exit 1
}

# Give the reviewer its own process group, so timeout and cancellation reach descendants even
# after their parent exits. This works in Bash 3.2 without Linux-only setsid.
set -m
case "$family" in
    claude)
        tools=(Read Grep Glob)
        sandbox=()
        if "$writable"; then
            # Bash isn't in --allowedTools: autoAllowBashIfSandboxed allows it only in the sandbox
            tools+=(Bash)
            sandbox=(
                --settings "{\"sandbox\":{\"enabled\":true,\"failIfUnavailable\":true,\"allowUnsandboxedCommands\":false,\"autoAllowBashIfSandboxed\":true,\"filesystem\":{\"denyRead\":[$(quoted "$runs"),$(quoted "${out_real%/}")],\"allowRead\":[$(quoted "$wt")],\"denyWrite\":[$(quoted "$prompt_real")]}}}"
            )
        fi
        (cd "$dir" && exec claude -p --model "$model" --effort "$effort" \
            --restricted --strict-mcp-config \
            --tools "${tools[@]}" --permission-mode dontAsk --allowedTools Read Grep Glob \
            ${sandbox[@]+"${sandbox[@]}"} \
            --add-dir "$prompt_dir" --no-session-persistence --output-format text \
            <"$prompt" >"$out" 2>"$log") &
        ;;
    codex)
        sandbox=(
            --sandbox read-only
        )
        if "$writable"; then
            # The most specific path wins, so the worktree stays writable inside the hidden $runs
            sandbox=(
                -c 'default_permissions="review"'
                -c "permissions.review.filesystem={\"/\" = \"read\", $(quoted "$runs") = \"none\", $(quoted "${out_real%/}") = \"none\", $(quoted "$wt") = \"write\"}"
            )
        fi
        # multi_agent is off because --ephemeral sessions can't start sub-agents. Auth still
        # works without the user config: it lives in $CODEX_HOME/auth.json.
        codex exec --model "$model" -c "model_reasoning_effort=\"$effort\"" \
            -c 'approval_policy="never"' --ignore-user-config --ignore-rules \
            "${sandbox[@]}" --disable multi_agent --ephemeral --cd "$dir" \
            --output-last-message "$out" - \
            <"$prompt" >"$log" 2>&1 &
        ;;
    *)
        echo "run-reviewer.sh: unknown family '$family' (want claude or codex)" >&2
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
trap 'trap - EXIT; cleanup; exit 130' INT
trap 'trap - EXIT; cleanup; exit 143' TERM
trap 'trap - EXIT; cleanup; exit 129' HUP

status=0
wait "$pid" || status=$?
cleanup
trap - EXIT INT TERM HUP

if [[ $status -ne 0 ]]; then
    # claude -p prints some errors to stdout, which went to the out-file.
    [[ "$family" == claude && -s "$out" ]] && cat "$out" >>"$log"
    rm -f "$out"
    fail "$family exited with status $status (a status of 143 means it ran past ${timeout}s)"
fi
[[ -s "$out" ]] || fail "$family reviewer wrote no answer to '$out'"
