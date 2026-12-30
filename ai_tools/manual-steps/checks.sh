# The checks for the AI tools' manual steps, which ai_tools/manual-steps/steps.sh names, and what
# manual-steps/install.sh opens for them on macOS. That step sources it after lib/manual.sh. Source
# it; don't run it.
# shellcheck shell=bash

CLAUDE_CHROME_EXTENSION_ID="fcoeoabgfenejglbffodgkkbkcdhcgfn"
NOTIFYING_APPS=(com.anthropic.claudefordesktop com.t3tools.t3code)
T3=("$HOME/.local/bin/t3")
# Set by the checks, for open_manual_steps
PENDING_NOTIFICATIONS=""

chrome_profile_dir() {
    if is_macos; then
        echo "$HOME/Library/Application Support/Google/Chrome"
    else
        echo "${XDG_CONFIG_HOME:-$HOME/.config}/google-chrome"
    fi
}

app_notifications() {
    PENDING_NOTIFICATIONS="$(notifications_pending "${NOTIFYING_APPS[@]}")" ||
        manual_unknown "$NOTIFICATIONS_UNREADABLE" || return
    [ -n "$PENDING_NOTIFICATIONS" ] || return 0
    MANUAL_DETAIL="not yet for $(join_lines ', ' <<< "$PENDING_NOTIFICATIONS")"
    return 1
}

claude_in_chrome() {
    claude_in_chrome_done "$(chrome_profile_dir)"
}

claude_signed_in() {
    step_check ai_tools/claude-code/install.sh claude_signed_in_now
}

# Runs inside the claude-code step. Both accounts, since one login step covers them.
claude_signed_in_now() {
    local claude
    claude="$(claude_code_path)" && [ "$(claude_code_signed_in "$claude")" == true ] &&
        [ "$(claude_code_signed_in "$claude" "$CLAUDE_CODE_BACKUP_HOME")" == true ]
}

antigravity_signed_in() {
    step_check ai_tools/antigravity/install.sh agy_signed_in
}

# T3 Code keeps its own Antigravity login, and saves what it last found about each provider in
# ~/.t3/caches/<provider instance>.json. Its auth.status is authenticated, unauthenticated, or unknown.
# shellcheck disable=SC2088 # the path as shown
t3_antigravity_signed_in() {
    local cache="$HOME/.t3/caches/antigravity.json" auth
    command -v jq &>/dev/null || manual_unknown "jq isn't installed" || return
    [ -f "$cache" ] || manual_unknown "T3 Code hasn't checked Antigravity yet" || return
    auth="$(jq -r '.auth.status // empty' "$cache" 2>/dev/null)" ||
        manual_unknown "couldn't read ~/.t3/caches/antigravity.json" || return
    case "$auth" in
        authenticated) return 0 ;;
        unauthenticated) return 1 ;;
        *) manual_unknown "T3 Code hasn't checked its Antigravity login yet" ;;
    esac
}

codex_signed_in() {
    local codex="${HOMEBREW_PREFIX:+$HOMEBREW_PREFIX/bin/codex}"
    [ -n "$codex" ] && [ -x "$codex" ] && "$codex" login status &>/dev/null
}

# Codex keeps a hook's trust in config.toml under hooks.state."<hooks.json path>:<event, as in
# pre_tool_use>:<group index>:<handler index>". A trusted_hash there that an
# edit to the entry outdated still counts, as the codex step never edits the entry.
# shellcheck disable=SC2088 # the paths as shown
codex_hooks_trusted() {
    local hooks="$HOME/.codex/hooks.json" config="$HOME/.codex/config.toml" keys state
    command -v jq &>/dev/null || manual_unknown "jq isn't installed" || return
    command -v yq &>/dev/null || manual_unknown "yq isn't installed" || return
    [ -f "$hooks" ] || manual_unknown "~/.codex/hooks.json doesn't exist; run bash setup.sh codex" || return
    # Each of our hooks' first entry, or null without one
    keys="$(jq -c --arg path "$hooks" --arg manager "$MANAGER_HOOK_COMMAND" '
        def key($event; $name; $command):
            [(.hooks[$event] // []) | to_entries[] | .key as $group | (.value.hooks // []) | to_entries[]
                | select(.value.command == $command) | "\($path):\($name):\($group):\(.key)"] | first;
        [key("PreToolUse"; "pre_tool_use"; "~/.codex/hooks/subagent-hook.sh"),
            key("SessionStart"; "session_start"; $manager),
            key("UserPromptSubmit"; "user_prompt_submit"; $manager)]' \
        "$hooks" 2>/dev/null)" || manual_unknown "couldn't read ~/.codex/hooks.json" || return
    [[ "$keys" == '["'*'"]' ]] || manual_unknown "a hook isn't in ~/.codex/hooks.json; run bash setup.sh codex" || return
    [ -f "$config" ] || return 1
    state="$(yq -p toml -o json -I=0 '.hooks.state // {}' "$config" 2>/dev/null)" ||
        manual_unknown "couldn't read ~/.codex/config.toml" || return
    jq -e --argjson keys "$keys" '. as $state | all($keys[]; $state[.].trusted_hash != null)' <<< "$state" &>/dev/null
}

# Your unarchived repositories, a page at a time
# shellcheck disable=SC2016 # GraphQL variables
GITHUB_REPOS_QUERY='query($endCursor: String) { viewer { repositories(first: 100, after: $endCursor, ownerAffiliations: OWNER, isArchived: false) { nodes { nameWithOwner squashMergeAllowed } pageInfo { hasNextPage endCursor } } } }'

# T3 Code's PRs squash-merge
github_squash_merge() {
    local repos
    command -v gh &>/dev/null || manual_unknown "gh isn't installed" || return
    repos="$(run_bounded 60 gh api graphql --paginate -f query="$GITHUB_REPOS_QUERY" \
        --jq '.data.viewer.repositories.nodes[] | select(.squashMergeAllowed | not) | .nameWithOwner' 2>/dev/null)" ||
        manual_unknown "couldn't list your GitHub repositories with gh" || return
    [ -n "$repos" ] || return 0
    MANUAL_DETAIL="off for $(join_lines ', ' <<< "$repos")"
    return 1
}

# The Ubuntu steps' sudo changes, which setup leaves undone without a terminal
ai_sudo_work_done() {
    manual_parts_start
    if has_gnome_desktop; then
        manual_part "the Claude desktop app" step_check ai_tools/claude-desktop/install.sh claude_apt_installed
        manual_part "the T3 Code desktop app" apt_installed t3code
    fi
    manual_part "bubblewrap" apt_installed bubblewrap
    manual_part "Codex's sandbox" step_check ai_tools/codex/install.sh bwrap_works
    manual_part "agy's sandbox" step_check ai_tools/antigravity/install.sh agy_sandbox_ready
    [ -x "${T3[0]}" ] || manual_part "libatomic1" apt_installed libatomic1
    manual_parts_result
}

t3_connect_linked() {
    [ -x "${T3[0]}" ] || return 1
    run_bounded 30 "${T3[@]}" connect status --json 2>/dev/null |
        jq -e '.linked == true and .publishAgentActivity == true' &>/dev/null
}

# t3 auth session list --json, cached through a memo scope once called outside a $( )
t3_sessions() {
    memo T3_SESSIONS run_bounded 30 "${T3[@]}" auth session list --json 2>/dev/null
}

# t3_session_from <jq condition on .client>: a session for such a client. Sessions expire, so
# none proves nothing.
t3_session_from() {
    [ -x "${T3[0]}" ] || manual_unknown "the t3 CLI isn't installed" || return
    t3_sessions > /dev/null || manual_unknown "t3 auth session list failed" || return
    jq -e "any(.[]?; .client | $1)" <<< "$T3_SESSIONS" &>/dev/null ||
        manual_unknown "no current session from it, and an expired one can't be seen" || return
}

t3_phone_connected() {
    t3_session_from '.deviceType == "mobile"'
}

t3_mac_paired() {
    t3_session_from '.os == "macOS"'
}

t3_desktop_paired() {
    if ! has_gnome_desktop; then
        # shellcheck disable=SC2034 # lib/manual.sh reads it
        MANUAL_DETAIL="no desktop"
        return 0
    fi
    t3_session_from '.os == "Linux" and .browser == "Electron"'
}

# MagicDNS lists the tailnet's certificate domains once HTTPS certificates are on
tailscale_https_on() {
    command -v tailscale &>/dev/null || manual_unknown "Tailscale isn't installed" || return
    tailscale_status_json > /dev/null || manual_unknown "tailscale status failed" || return
    jq -e '(.CertDomains // []) | length > 0' <<< "$TAILSCALE_STATUS_JSON" &>/dev/null
}

# Without sudo, t3 browser setup changes nothing
t3_browser_ready() {
    local report
    [ -x "${T3[0]}" ] || return 1
    report="$(run_bounded 60 "${T3[@]}" browser setup 2>&1)" || manual_unknown "t3 browser setup failed" || return
    [[ "$report" != *"needs root"* ]]
}

# Opens what the checks found left: the notification settings of each app not set, and the Claude
# in Chrome extension's page while it isn't installed
open_manual_steps() {
    local bundle_id open_extension=false targets="" notifications=0
    if ! compgen -G "$(chrome_profile_dir)/*/Extensions/$CLAUDE_CHROME_EXTENSION_ID" > /dev/null &&
        [ -d "/Applications/Google Chrome.app" ]; then
        open_extension=true
    fi
    manual_result macos app-notifications || notifications=$?
    [ "$notifications" -ne 1 ] || targets="the notification settings"
    "$open_extension" && targets="${targets:+$targets and }the Chrome extension page"
    [ -n "$targets" ] || return 0
    echo ""
    # DOTFILES_ASSUME_YES means a test machine, where nobody is there to set anything.
    if [ "${DOTFILES_ASSUME_YES:-}" == 1 ] && on_test_machine; then
        echo "  Not opening $targets: DOTFILES_ASSUME_YES is set."
        return 0
    fi
    confirm "Open $targets now?" || return 0
    if [[ "$targets" == *notification* ]]; then
        for bundle_id in $PENDING_NOTIFICATIONS; do
            open "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=$bundle_id"
            read -r -p "  Set $bundle_id to Allow notifications + Persistent, then press Enter..." _
        done
        echo "  Test a notification from your terminal with: $DOTFILES_DIR/scripts/test-notification.sh"
    fi
    if "$open_extension"; then
        open -a "Google Chrome" "https://chromewebstore.google.com/detail/claude/$CLAUDE_CHROME_EXTENSION_ID"
    fi
}
