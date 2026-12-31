#!/bin/bash
set -euo pipefail

# Install Claude Code and set both accounts' settings, status line, hooks, and instructions.
# The subagent hook starts a Fable lead's subagents on Opus, and every lead's at its own effort, and
# refuses a worktree for one that only reads. The
# manager hook gives a manager's thread hq's hand-over with each message and after compaction.
#
# The main account uses Claude Code's default home, ~/.claude, and the backup account ~/.claude-backup,
# which gets the same settings and instructions. Each also trusts ~/Dev and its git repos
# (ai_tools/lib/dev-trust.sh). claude-use, copied to ~/.local/bin, picks the account that `claude`
# (zsh/functions.zsh) and new T3 Code threads use.
# On Ubuntu it installs apt packages and adds rules to AppArmor's bwrap profiles so Claude Code's
# sandbox can start, whatever HOME is; test in an Ubuntu VM.

# shellcheck source=../../lib/common.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/lib/common.sh"
# shellcheck source=../../lib/system.sh
source "$DOTFILES_DIR/lib/system.sh"
# shellcheck source=../lib/keepable.sh
source "$DOTFILES_DIR/ai_tools/lib/keepable.sh"
# shellcheck source=../lib/tool-home.sh
source "$DOTFILES_DIR/ai_tools/lib/tool-home.sh"
# shellcheck source=../lib/dev-trust.sh
source "$DOTFILES_DIR/ai_tools/lib/dev-trust.sh"
# shellcheck source=../lib/bwrap.sh
source "$DOTFILES_DIR/ai_tools/lib/bwrap.sh"
# shellcheck source=../lib/manager-hook.sh
source "$DOTFILES_DIR/ai_tools/lib/manager-hook.sh"

# shellcheck disable=SC2034 # run_steps reads it
STEP_NEEDS="homebrew"

CLAUDE_CODE_HOME="$HOME/.claude"
CLAUDE_CODE_BACKUP_HOME="$HOME/.claude-backup"
# The account's settings and instructions, which claude_code_in_backup switches. Both accounts'
# settings name the status line and hooks in ~/.claude.
CLAUDE_CODE_NAME="Claude Code"
CLAUDE_CODE_SETTINGS="$CLAUDE_CODE_HOME/settings.json"
CLAUDE_CODE_INSTRUCTIONS="$CLAUDE_CODE_HOME/CLAUDE.md"
# Claude Code's own state, which holds each folder's trust: in HOME for the default home, and in
# the home for any other
CLAUDE_CODE_STATE="$HOME/.claude.json"
CLAUDE_CODE_STATUSLINE="$CLAUDE_CODE_HOME/statusline.sh"
CLAUDE_CODE_WORKTREE_HOOK="$CLAUDE_CODE_HOME/hooks/worktree-hook.sh"
CLAUDE_CODE_SUBAGENT_HOOK="$CLAUDE_CODE_HOME/hooks/subagent-hook.sh"
CLAUDE_CODE_USE="$HOME/.local/bin/claude-use"
# Registered without git wt, every `claude -w` and isolated subagent would fail.
CLAUDE_CODE_NO_GIT_WT="git wt isn't installed, so the step didn't register the worktree hook. Run bash setup.sh git, then re-run this step."

# Ubuntu's files for site additions to the bwrap and unpriv_bwrap profiles in BWRAP_PROFILE
BWRAP_LOCAL_RULES=/etc/apparmor.d/local/bwrap-userns-restrict
UNPRIV_BWRAP_LOCAL_RULES=/etc/apparmor.d/local/unpriv_bwrap
# Claude Code's sandbox runs its seccomp helper, the claude binary itself, inside bwrap, and the
# helper makes its own user namespace, which needs capabilities that unpriv_bwrap denies. These
# rules run that one binary under bwrap's profile alone; what it runs is stacked again. They match
# the native installer's versions by path, so a self-update stays covered, and need rule priority,
# which 26.04's AppArmor has, to win over the profiles' rule for every other program.
CLAUDE_CODE_VERSIONS_RULE_PATH='@{HOME}/.local/share/claude/versions/*'
CLAUDE_CODE_BWRAP_RULE="priority=1 allow ix $CLAUDE_CODE_VERSIONS_RULE_PATH,"
CLAUDE_CODE_UNPRIV_BWRAP_RULE="priority=1 allow px $CLAUDE_CODE_VERSIONS_RULE_PATH -> bwrap,"
CLAUDE_CODE_RULES_COMMENT="# Claude Code's sandbox helper, from the dotfiles' claude-code step"

# Values of your own are kept (keepable.sh). Built when used, since tests switch the OS after loading.
claude_code_keep_list() {
    # The alias, as /model saves it. Effort is keyed by the full model ID it resolves to.
    CLAUDE_CODE_KEEP=(
        .model '"opus"' "$CLAUDE_CODE_NAME's model (model)"
        '.modelSettings["claude-opus-5-6"].effortLevel' '"high"'
        "$CLAUDE_CODE_NAME's claude-opus-5-6 effort (modelSettings.claude-opus-5-6.effortLevel)"
        '.modelSettings["claude-sonnet-5-6"].effortLevel' '"high"'
        "$CLAUDE_CODE_NAME's claude-sonnet-5-6 effort (modelSettings.claude-sonnet-5-6.effortLevel)"
        .statusLine.type '"command"' "$CLAUDE_CODE_NAME's status line type (statusLine.type)"
        .statusLine.command '"~/.claude/statusline.sh"' "$CLAUDE_CODE_NAME's status line command (statusLine.command)"
        .statusLine.refreshInterval 5 "$CLAUDE_CODE_NAME's status line refresh interval (statusLine.refreshInterval)"
    )
    # Over SSH, `auto` notifies nothing when TERM_PROGRAM didn't reach the tmux pane; ghostty's
    # OSC 777 reaches the Mac either way.
    if is_ubuntu; then
        CLAUDE_CODE_KEEP+=(.preferredNotifChannel '"ghostty"' "$CLAUDE_CODE_NAME's notification channel (preferredNotifChannel)")
    fi
}

# claude_code_in_backup <command...>: runs the command on the backup account's settings and
# instructions
claude_code_in_backup() {
    local CLAUDE_CODE_NAME="Claude Code backup" CLAUDE_CODE_SETTINGS="$CLAUDE_CODE_BACKUP_HOME/settings.json" \
        CLAUDE_CODE_INSTRUCTIONS="$CLAUDE_CODE_BACKUP_HOME/CLAUDE.md" \
        CLAUDE_CODE_STATE="$CLAUDE_CODE_BACKUP_HOME/.claude.json"
    "$@"
}

# Succeeds when CLAUDE_CONFIG_DIR is unset or either account's home, as in a session claude-use
# started on the backup account
claude_code_home_ok() {
    tool_home_is "${CLAUDE_CONFIG_DIR:-}" "$CLAUDE_CODE_HOME" ||
        tool_home_is "${CLAUDE_CONFIG_DIR:-}" "$CLAUDE_CODE_BACKUP_HOME"
}

claude_code_read_custom_values() {
    claude_code_keep_list
    read_custom_values "$(jq -c . "$CLAUDE_CODE_SETTINGS" 2>/dev/null)" "${CLAUDE_CODE_KEEP[@]}"
}

# Sets CLAUDE_CODE_REPLACE[k] to true for each value of your own you agree to replace
claude_code_choose_custom_values() {
    local k
    claude_code_read_custom_values
    CLAUDE_CODE_REPLACE=()
    for ((k = 0; k < ${#CLAUDE_CODE_KEEP[@]} / 3; k++)); do
        if replace_custom_value "${CLAUDE_CODE_KEEP[k * 3 + 2]}" "${CUSTOM_VALUES[k * 2]:-}" \
            "${CUSTOM_VALUES[k * 2 + 1]:-}"; then
            CLAUDE_CODE_REPLACE[k]=true
        fi
    done
}

claude_code_status_custom_values() {
    local k current wanted
    claude_code_read_custom_values
    for ((k = 0; k < ${#CLAUDE_CODE_KEEP[@]} / 3; k++)); do
        current="${CUSTOM_VALUES[k * 2]:-}"
        wanted="${CUSTOM_VALUES[k * 2 + 1]:-}"
        [ -z "$current" ] || [ "$current" == "$wanted" ] ||
            status_custom_value "${CLAUDE_CODE_KEEP[k * 3 + 2]}" "$current" "$wanted"
    done
}

claude_code_have_git_wt() {
    [ -x "$HOME/.local/bin/git-wt" ]
}

# shellcheck disable=SC2088 # Claude Code expands the ~
CLAUDE_CODE_WORKTREE_HOOK_COMMAND="~/.claude/hooks/worktree-hook.sh"
# shellcheck disable=SC2088 # Claude Code expands the ~
CLAUDE_CODE_SUBAGENT_HOOK_COMMAND="~/.claude/hooks/subagent-hook.sh"

# Print "<event> already runs <command>" per foreign WorktreeCreate/WorktreeRemove hook. Claude
# Code runs them all and each create hook makes its own worktree, so ours must then be removed.
claude_code_other_worktree_hooks() {
    jq -r --arg ours "$CLAUDE_CODE_WORKTREE_HOOK_COMMAND" '
        (.hooks // {}) | objects | to_entries[]
        | select(.key == "WorktreeCreate" or .key == "WorktreeRemove")
        | .key as $event | .value[]?.hooks[]?
        | select(.command != $ours)
        | "\($event) already runs \(.command // .type // "a hook")"
    ' "$CLAUDE_CODE_SETTINGS" 2>/dev/null || true
}

# ~/.local/bin may not be on PATH yet after the native installer.
claude_code_path() {
    if command -v claude; then
        return 0
    fi
    [ -x "$HOME/.local/bin/claude" ] && echo "$HOME/.local/bin/claude"
}

# claude_code_signed_in <claude> [<config dir>]: prints true, false, or nothing when unknown. auth
# status exits 1 when logged out. Without a dir it checks ~/.claude with CLAUDE_CONFIG_DIR unset,
# since Claude Code keys macOS's Keychain entry to the variable.
claude_code_signed_in() {
    (
        if [ -n "${2:-}" ]; then
            export CLAUDE_CONFIG_DIR="$2"
        else
            unset CLAUDE_CONFIG_DIR
        fi
        "$1" auth status --json 2>/dev/null
    ) | jq -r 'if .loggedIn == true or .loggedIn == false then .loggedIn else empty end' 2>/dev/null || true
}

# status_claude_code_signed_in <claude> <what> <login command> [<config dir>]
status_claude_code_signed_in() {
    case "$(claude_code_signed_in "$1" "${4:-}")" in
        true) status_item ok "$2" ;;
        false) status_item missing "$2: run $3" ;;
        *) status_item unknown "$2: claude auth status didn't say; run it to see why" ;;
    esac
}

install_claude_code() {
    # The native installer auto-updates; the cask doesn't
    local claude
    claude="$(claude_code_path)" || true
    if [ -n "$claude" ]; then
        echo "  Claude Code already installed ($("$claude" --version))."
    else
        echo "  Installing Claude Code..."
        run_installer bash https://claude.ai/install.sh "the Claude Code installer" || return 1
        if ! claude_code_path > /dev/null; then
            echo "  The Claude Code installer finished, but there's no claude on PATH or in ~/.local/bin." >&2
            return 1
        fi
    fi
}

# The real binary `claude` runs, or nothing when Claude Code isn't installed
claude_code_binary() {
    local claude
    claude="$(claude_code_path)" && readlink -f "$claude"
}

# The homes @{HOME} matches, as an extended regex
CLAUDE_CODE_RULE_HOMES='/home/[^/]+|/root'

# Succeeds for a path the AppArmor rules match
claude_code_rules_cover() {
    [[ "$1" =~ ^($CLAUDE_CODE_RULE_HOMES)/\.local/share/claude/versions/[^/]+$ ]]
}

claude_code_sandbox_packages() {
    apt_installed bubblewrap && apt_installed socat
}

# Prints a command that starts Claude Code's seccomp helper inside bwrap as Claude Code's sandbox
# does: from a shell, through an open file descriptor, with ARGV0 picking the helper in the binary
claude_code_sandbox_check() {
    printf '%s' "bwrap --unshare-user --unshare-pid --cap-drop ALL --ro-bind / / --proc /proc" \
        " --dev /dev -- /bin/sh -c 'ARGV0=apply-seccomp exec /proc/self/fd/3 /bin/true' 3< $1"
}

# claude_code_sandbox_works <claude binary>
claude_code_sandbox_works() {
    bwrap --unshare-user --unshare-pid --cap-drop ALL --ro-bind / / --proc /proc --dev /dev \
        --die-with-parent -- /bin/sh -c 'ARGV0=apply-seccomp exec /proc/self/fd/3 /bin/true' \
        3< "$1" &>/dev/null
}

# claude_code_sandbox_can_fix <claude binary>: fails, saying why, unless the rules can let the
# sandbox start
claude_code_sandbox_can_fix() {
    bwrap_profile_can_fix "Claude Code's sandbox can't start" "$(claude_code_sandbox_check "$1")" || return 1
    if ! claude_code_rules_cover "$1"; then
        echo "  Claude Code runs from $1, which AppArmor's rules for its sandbox don't match:" >&2
        echo "  they match the native installer's ~/.local/share/claude/versions. Reinstall it with" >&2
        echo "  the native installer: curl -fsSL https://claude.ai/install.sh | bash" >&2
        return 1
    fi
    require_cmd apparmor_parser
}

# claude_code_add_rule <file> <rule>: appends the rule after a comment, keeping what's there
claude_code_add_rule() {
    local file="$1" rule="$2" new status=0
    ! has_line "$rule" "$file" || return 0
    new="$(mktemp)" || return 1
    if [ -e "$file" ]; then
        cp "$file" "$new" && end_with_newline "$new" || status=1
    fi
    if [ "$status" -eq 0 ]; then
        printf '%s\n' "$CLAUDE_CODE_RULES_COMMENT" "$rule" >> "$new" && install_root_file "$new" "$file" ||
            status=1
    fi
    rm -f "$new"
    if [ "$status" -ne 0 ]; then
        echo "  Couldn't add the rule for Claude Code's sandbox to $file." >&2
        return 1
    fi
    echo "  Added the rule for Claude Code's sandbox helper to $file"
}

add_claude_code_sandbox_rules() {
    claude_code_add_rule "$BWRAP_LOCAL_RULES" "$CLAUDE_CODE_BWRAP_RULE" || return 1
    claude_code_add_rule "$UNPRIV_BWRAP_LOCAL_RULES" "$CLAUDE_CODE_UNPRIV_BWRAP_RULE" || return 1
    sudo apparmor_parser -r "$BWRAP_PROFILE"
}

# Per https://code.claude.com/docs/en/sandboxing, whose AppArmor profile for /usr/bin/bwrap would
# take the name of Ubuntu's own bwrap profile and lift its restriction for every program
setup_claude_code_sandbox() {
    echo "Setting up Claude Code's sandbox..."
    local claude pending=() packages=() rules=false
    if ! claude="$(claude_code_binary)"; then
        echo "  Claude Code isn't installed, so its sandbox can't be set up." >&2
        return 1
    fi
    apt_installed bubblewrap || packages+=(bubblewrap)
    apt_installed socat || packages+=(socat)
    if [ ${#packages[@]} -gt 0 ]; then
        pending+=("Install ${packages[*]}, which Claude Code's sandbox runs commands with")
        # Whether the sandbox needs the rules shows once bwrap is installed
        if userns_restricted; then
            claude_code_sandbox_can_fix "$claude" || return 1
            rules=true
            pending+=("Add rules to AppArmor's bwrap profiles in $(dirname "$BWRAP_LOCAL_RULES") so Claude Code's sandbox helper can make its user namespace, if it then can't, and reload them")
        fi
    elif claude_code_sandbox_works "$claude"; then
        echo "  Claude Code's sandbox already works."
        return 0
    else
        claude_code_sandbox_can_fix "$claude" || return 1
        rules=true
        pending+=("Add rules to AppArmor's bwrap profiles in $(dirname "$BWRAP_LOCAL_RULES") so Claude Code's sandbox helper can make its user namespace, and reload them")
    fi

    confirm_sudo_changes "${pending[@]}" || return 0
    if [ ${#packages[@]} -gt 0 ]; then
        apt_install_fresh "${packages[@]}" || return 1
    fi
    if "$rules" && ! claude_code_sandbox_works "$claude"; then
        add_claude_code_sandbox_rules || return 1
    fi
    if ! claude_code_sandbox_works "$claude"; then
        echo "  Claude Code's sandbox still can't start. Check:" >&2
        echo "  $(claude_code_sandbox_check "$claude")" >&2
        return 1
    fi
    echo "  Claude Code's sandbox works now."
}

# claude_code_status_sandbox <claude binary, or empty when not installed>
claude_code_status_sandbox() {
    if is_macos; then
        status_item skipped "Claude Code's sandbox: macOS's built-in sandbox needs no setup"
        return 0
    fi
    status_check "Claude Code's sandbox: bubblewrap and socat installed" claude_code_sandbox_packages
    if [ -z "$1" ]; then
        status_item unknown "Claude Code's sandbox can start: Claude Code isn't installed"
    elif ! command -v bwrap &>/dev/null; then
        status_item missing "Claude Code's sandbox can start: bubblewrap isn't installed; run bash setup.sh claude-code"
    elif claude_code_sandbox_works "$1"; then
        status_item ok "Claude Code's sandbox can start"
    elif userns_restricted && ! claude_code_rules_cover "$1"; then
        status_item missing "Claude Code's sandbox can start: Claude Code runs from $1, which the AppArmor rules don't match; reinstall it with the native installer"
    else
        status_item missing "Claude Code's sandbox can start: run bash setup.sh claude-code"
    fi
}

# Usage: claude_code_settings [<register the worktree hook: true|false> [<register the subagent
# hook: true|false>]]
claude_code_settings() {
    local register_hook="${1:-true}" register_subagent_hook="${2:-true}"
    # remoteControlAtStartup off: a connected session takes prompts from claude.ai and the phone.
    # Surveys off: they can attach the transcript. Telemetry stays on: DO_NOT_TRACK and
    # DISABLE_TELEMETRY also stop feature flags (/advisor, skill sync), and
    # CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC stops Remote Control and so mobile pushes.
    local k op keepable=""
    claude_code_keep_list
    for ((k = 0; k < ${#CLAUDE_CODE_KEEP[@]} / 3; k++)); do
        op="//="
        [ "${CLAUDE_CODE_REPLACE[k]:-}" != true ] || op="="
        keepable+="| ${CLAUDE_CODE_KEEP[k * 3]} $op ${CLAUDE_CODE_KEEP[k * 3 + 1]}"
    done
    # shellcheck disable=SC2016 # jq variables, not shell ones
    local settings='
        # Resets the timeout, since a hand-edited short one would kill the hook mid-fetch. A new
        # group gets the matcher, unless it is null.
        def add_hook($command; $timeout; $matcher):
            (. // []) as $groups
            # One with a matcher gets a group of its own, since a group it shares has a matcher for the others too
            | ($groups | map(if $matcher != null and any(.hooks[]?; .command == $command) and any(.hooks[]?; .command != $command)
                then .hooks |= map(select(.command != $command)) else . end)) as $groups
            | if any($groups[].hooks[]?; .command == $command) then
                $groups | map(if any(.hooks[]?; .command == $command) then
                        (if $matcher != null then .matcher = $matcher else . end)
                        | .hooks |= map(if .command == $command then .type = "command" | .timeout = $timeout else . end)
                    else . end)
              else $groups + [(if $matcher == null then {} else {"matcher": $matcher} end)
                  + {"hooks": [{"type": "command", "command": $command, "timeout": $timeout}]}] end;
        def add_hook($command; $timeout): add_hook($command; $timeout; null);
        def remove_hook($event; $command):
            if (.hooks | type) == "object" and (.hooks[$event] | type) == "array" then
                .hooks[$event] |= map(if (.hooks | type) == "array" then
                        .hooks |= map(select(.command != $command))
                        | select(.hooks != [])
                    else . end)
                | if .hooks[$event] == [] then del(.hooks[$event]) else . end
            else . end;

        .inputNeededNotifEnabled = true
        | .agentPushNotifEnabled = true
        | .remoteControlAtStartup = false
        | .permissions.defaultMode = "auto"
        | .autoMemoryEnabled = false
        | .cleanupPeriodDays = 90
        '"$keepable"'
        | .tui = "fullscreen"
        | .editorMode = "normal"
        | .switchModelsOnFlag = true
        | .feedbackDrafts = "off"
        | .env.DISABLE_ERROR_REPORTING = "1"
        | .env.CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1"
        | .env.DISABLE_FEEDBACK_COMMAND = "1"
    '
    local hook="$CLAUDE_CODE_WORKTREE_HOOK_COMMAND"
    if [ -n "$(claude_code_other_worktree_hooks)" ] || ! "$register_hook" || ! claude_code_have_git_wt; then
        # An earlier run may have registered ours
        settings+='| remove_hook("WorktreeCreate"; "'"$hook"'")
            | remove_hook("WorktreeRemove"; "'"$hook"'")
            | remove_hook("SessionEnd"; "'"$hook"'")'
    else
        # 120 s stops a stuck git wt holding claude -w for the default 10 min. SessionEnd hooks
        # get 1.5 s unless one sets longer, and git wt prune checks each worktree.
        settings+='| .hooks.WorktreeCreate |= add_hook("'"$hook"'"; 120)
            | .hooks.WorktreeRemove |= add_hook("'"$hook"'"; 120)
            | .hooks.SessionEnd |= add_hook("'"$hook"'"; 30)'
    fi
    hook="$CLAUDE_CODE_SUBAGENT_HOOK_COMMAND"
    if "$register_subagent_hook"; then
        settings+='| .hooks.PreToolUse |= add_hook("'"$hook"'"; 10; "Agent|mcp__t3-code__delegate_task")
            | .hooks.PostModelSwitch |= add_hook("'"$hook"'"; 10)'
    else
        settings+='| remove_hook("PreToolUse"; "'"$hook"'")
            | remove_hook("PostModelSwitch"; "'"$hook"'")'
    fi
    # No matcher: compaction is the source that matters, and the hook is silent on others
    settings+='| .hooks.SessionStart |= add_hook("'"$MANAGER_HOOK_COMMAND"'"; 10)
        | .hooks.UserPromptSubmit |= add_hook("'"$MANAGER_HOOK_COMMAND"'"; 10)'
    printf '%s\n' "$settings"
}

# Usage: configure_claude_code [<register the worktree hook: true|false> [<register the subagent
# hook: true|false>]]
configure_claude_code() {
    echo "Configuring $CLAUDE_CODE_NAME..."
    local settings
    claude_code_choose_custom_values
    settings="$(claude_code_settings "${1:-true}" "${2:-true}")"
    if json_applied "$CLAUDE_CODE_SETTINGS" "$settings"; then
        echo "  Push notifications, Remote Control off, auto mode, no auto memory, transcript retention,"
        echo "  model, TUI, hook, status line, and data-sharing settings are already set"
        return 0
    fi
    json_merge "$CLAUDE_CODE_SETTINGS" "$settings" || return 1
    echo "  Turned on push notifications and auto mode by default, turned off Remote Control at startup"
    echo "  and auto memory, kept transcripts 90 days, set the model, TUI, hook, and status line"
    echo "  settings, and opted out of error reports, surveys, and feedback"
}

# Prints the jq filter trusting each of dev_trust_dirs, or nothing without ~/Dev
claude_code_trust_filter() {
    local dir filter=""
    while IFS= read -r dir; do
        [ -z "$dir" ] || filter+=" | .projects[$(jq -n --arg d "$dir" '$d')].hasTrustDialogAccepted = true"
    done <<< "$(dev_trust_dirs)"
    [ -z "$filter" ] || printf '.%s\n' "$filter"
}

# Claude Code rewrites its state while holding proper-lockfile's lock, the directory <file>.lock,
# so the merge holds it too, waiting up to 5 s, and makes no backup, as a prompt would keep it
# held. Claude Code keeps its own backups of the file. A lock untouched for a minute is stale, as
# proper-lockfile refreshes a held one's mtime every few seconds.
CLAUDE_CODE_LOCK_TRIES=50

# claude_code_take_lock <lock>: takes it if it's free or stale. A stale one is refreshed in place,
# since deleting it could delete the lock of whoever took it over first. flock keeps two of these from
# refreshing the same one. After a second, anyone who had found it stale before the refresh has
# replaced it, which shows in its inode. Not mkdir(1): Ubuntu's, from uutils, can succeed while Claude
# Code takes the lock.
claude_code_take_lock() {
    perl -e 'use Fcntl ":DEFAULT", ":flock";
        my $lock = shift;
        exit 0 if mkdir $lock;
        sysopen my $dir, $lock, O_RDONLY or exit 1;
        flock $dir, LOCK_EX | LOCK_NB or exit 1;
        my @held = stat $dir;
        time - $held[9] > 60 or exit 1;
        utime undef, undef, $dir or exit 1;
        sleep 1;
        my @now = stat $lock or exit 1;
        exit("@now[0, 1]" eq "@held[0, 1]" ? 0 : 1)' "$1"
}

claude_code_trust_dev() {
    local filter shown dir="${CLAUDE_CODE_STATE%/*}" lock="$CLAUDE_CODE_STATE.lock" tries=0 status=0
    shown="$(shown_path "$CLAUDE_CODE_STATE")"
    filter="$(claude_code_trust_filter)"
    if [ -z "$filter" ]; then
        echo "  $(shown_path "$DEV_TRUST_DIR") doesn't exist, so no folders to trust"
        return 0
    fi
    if json_applied "$CLAUDE_CODE_STATE" "$filter"; then
        echo "  ~/Dev and its git repos are already trusted in $shown"
        return 0
    fi
    if ! mkdir -p "$dir" || [ ! -w "$dir" ]; then
        echo "  Couldn't write in $dir, so the folders aren't trusted in $shown." >&2
        return 1
    fi
    until claude_code_take_lock "$lock"; do
        if [ "$tries" -ge "$CLAUDE_CODE_LOCK_TRIES" ]; then
            echo "  Claude Code held $lock too long, so the folders aren't trusted yet; re-run the step." >&2
            return 1
        fi
        tries=$((tries + 1))
        sleep 0.1
    done
    # Readable only by you, as Claude Code makes it, since it comes to hold the account's details
    if [ ! -e "$CLAUDE_CODE_STATE" ] && ! (umask 077 && : > "$CLAUDE_CODE_STATE"); then
        echo "  Couldn't create $CLAUDE_CODE_STATE." >&2
        status=1
    else
        DOTFILES_BACKUP=no json_merge "$CLAUDE_CODE_STATE" "$filter" || status=1
    fi
    rmdir "$lock" 2>/dev/null || true
    [ "$status" -ne 0 ] || echo "  Trusted ~/Dev and its git repos in $shown"
    return "$status"
}

script_files() {
    local status=0
    "$1" "$DOTFILES_DIR/ai_tools/claude-code/statusline.sh" "$CLAUDE_CODE_STATUSLINE" || status=1
    "$1" "$DOTFILES_DIR/ai_tools/claude-code/worktree-hook.sh" "$CLAUDE_CODE_WORKTREE_HOOK" || status=1
    "$1" "$DOTFILES_DIR/ai_tools/claude-code/subagent-hook.sh" "$CLAUDE_CODE_SUBAGENT_HOOK" || status=1
    "$1" "$DOTFILES_DIR/ai_tools/claude-code/claude-use.sh" "$CLAUDE_CODE_USE" || status=1
    return "$status"
}

user_instructions_files() {
    "$1" "$DOTFILES_DIR/ai_tools/user-instructions.md" "$CLAUDE_CODE_INSTRUCTIONS"
}

install_scripts() {
    echo "  Status line script, worktree and subagent hooks, and claude-use:"
    script_files copy_file
}

claude_code_status_trust() {
    local filter name
    name="Trusted folders ~/Dev and its git repos in $(shown_path "$CLAUDE_CODE_STATE")"
    filter="$(claude_code_trust_filter)"
    if [ -z "$filter" ]; then
        status_item skipped "$name: $(shown_path "$DEV_TRUST_DIR") doesn't exist"
    else
        status_check "$name" json_applied "$CLAUDE_CODE_STATE" "$filter"
    fi
}

# One account's settings, trusted folders, worktree hook's registration, and instructions
claude_code_status_account() {
    local line shown
    shown="$(shown_path "$CLAUDE_CODE_SETTINGS")"
    if status_require_cmd jq "Settings in $shown"; then
        status_check "Settings in $shown" json_applied "$CLAUDE_CODE_SETTINGS" "$(claude_code_settings)"
        claude_code_status_custom_values
        claude_code_status_trust
    fi
    while IFS= read -r line; do
        [ -z "$line" ] || status_item missing "Worktree hook: $line, so ours isn't registered in $shown; remove it and re-run the step"
    done <<< "$(claude_code_other_worktree_hooks)"
    user_instructions_files status_file
}

status() {
    local claude
    if claude="$(claude_code_path)"; then
        status_item ok "Claude Code"
        if status_require_cmd jq "Signed in to Claude Code"; then
            status_claude_code_signed_in "$claude" "Signed in to Claude Code" "claude-main auth login"
            status_claude_code_signed_in "$claude" "Signed in to Claude Code's backup account" \
                "claude-backup auth login" "$CLAUDE_CODE_BACKUP_HOME"
        fi
    else
        status_item missing "Claude Code"
        status_item unknown "Signed in to Claude Code: Claude Code isn't installed"
    fi
    claude_code_status_sandbox "$(claude_code_binary || true)"
    if ! claude_code_home_ok && ! tool_home_guard --status "Claude Code settings, status line, and instructions" \
        "Claude Code" CLAUDE_CONFIG_DIR "$CLAUDE_CODE_HOME"; then
        return 0
    fi
    claude_code_status_account
    claude_code_in_backup claude_code_status_account
    claude_code_have_git_wt || status_item missing "Worktree hook: $CLAUDE_CODE_NO_GIT_WT"
    script_files status_file
}

apply() {
    echo "Claude Code:"
    claude_code_home_ok || tool_home_guard "Claude Code" CLAUDE_CONFIG_DIR "$CLAUDE_CODE_HOME" || return 1
    require_cmd jq || return 1
    if ! claude_code_path > /dev/null; then
        require_cmd curl || return 1
    fi
    local status=0
    install_claude_code || status=1
    install_scripts || status=1
    # Register each hook only if its copy is executable; otherwise worktree creation, or every
    # Agent call, would fail.
    local register_hook=true register_subagent_hook=true
    [ -x "$CLAUDE_CODE_WORKTREE_HOOK" ] || register_hook=false
    [ -x "$CLAUDE_CODE_SUBAGENT_HOOK" ] || register_subagent_hook=false
    claude_code_apply_account "$register_hook" "$register_subagent_hook" || status=1
    claude_code_in_backup claude_code_apply_account "$register_hook" "$register_subagent_hook" || status=1
    if is_ubuntu; then
        setup_claude_code_sandbox || status=1
    fi
    if ! claude_code_have_git_wt; then
        echo "  $CLAUDE_CODE_NO_GIT_WT" >&2
        return 1
    fi
    return "$status"
}

# claude_code_apply_account <register the worktree hook: true|false> <register the subagent hook:
# true|false>: one account's settings, trusted folders, and instructions. Fails when another
# worktree hook kept ours out.
claude_code_apply_account() {
    local status=0 others line
    configure_claude_code "$1" "$2" || status=1
    claude_code_trust_dev || status=1
    echo "  User-level instructions:"
    user_instructions_files copy_file || status=1
    others="$(claude_code_other_worktree_hooks)"
    if [ -n "$others" ]; then
        while IFS= read -r line; do
            echo "  $line, so the step didn't register the worktree hook: Claude Code would run both," >&2
        done <<< "$others"
        echo "  and each create hook makes its own worktree. Remove the other hook from" >&2
        echo "  $(shown_path "$CLAUDE_CODE_SETTINGS"), then re-run this step." >&2
        return 1
    fi
    return "$status"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
