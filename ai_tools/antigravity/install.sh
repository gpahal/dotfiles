#!/bin/bash
set -euo pipefail

# Install the Antigravity CLI and app, and set the CLI's settings, instructions, and hooks.
# The reviewer hook keeps a Gemini reviewer that code-review's run-reviewer.sh starts in agy's
# terminal sandbox, and does nothing in other sessions. The manager hook reminds a conversation
# running the manager skill of its role after compaction.
# The app is macOS only. agy finds the skills in ~/.agents/skills itself. T3 Code runs agy in a profile of its
# own, linking ~/.gemini's AGENTS.md and GEMINI.md into it, and signs in there apart from the CLI; the
# t3-code step turns its Antigravity provider on.
# Installs casks, and on Ubuntu adds an AppArmor profile so agy's terminal sandbox can make user
# namespaces, whatever HOME is; test in a macOS VM and an Ubuntu VM.

# shellcheck source=../../lib/common.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/lib/common.sh"
# shellcheck source=../../lib/system.sh
source "$DOTFILES_DIR/lib/system.sh"
# shellcheck source=../../lib/casks.sh
source "$DOTFILES_DIR/lib/casks.sh"
# shellcheck source=../lib/app-keys.sh
source "$DOTFILES_DIR/ai_tools/lib/app-keys.sh"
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

ANTIGRAVITY_DIR="$HOME/.gemini"
AGY_SETTINGS="$ANTIGRAVITY_DIR/antigravity-cli/settings.json"
AGY_INSTRUCTIONS="$ANTIGRAVITY_DIR/AGENTS.md"
# The manager hook's stand-in for T3 Code's agy, which agy sends on every turn. agy reads hooks only
# from its profile, and a hook in T3 Code's turns off T3 Code's text generation with Antigravity.
AGY_ONLY_INSTRUCTIONS="$ANTIGRAVITY_DIR/GEMINI.md"
AGY_ROLE_CHECK="$(cat "$DOTFILES_DIR/ai_tools/antigravity/GEMINI.md")"
# agy runs user hooks only from config/hooks.json: /hooks lists those in antigravity-cli/hooks.json,
# but agy never runs them. run-reviewer.sh looks for the hook at these paths.
AGY_HOOKS="$ANTIGRAVITY_DIR/config/hooks.json"
AGY_REVIEWER_HOOK="$ANTIGRAVITY_DIR/antigravity-cli/hooks/reviewer-hook.sh"
# The usage shown around the prompt, as Claude Code's status line shows it
AGY_USAGE_INDICATORS='["context", "quota", "reset"]'
# The model, by the label `agy models` shows, which also names its effort. Yours is kept.
AGY_MODEL="Gemini 4 Neon (High)"
AGY_MODEL_NAME="agy's model (model)"
AGY_REPLACE_MODEL=false
# The keys the step sets, which --status looks for in agy
AGY_SETTINGS_KEYS=(model notifications showFeedbackSurvey usageIndicators trustedWorkspaces)

# Ubuntu stops unconfined programs making user namespaces, which agy's sandbox needs. The profile
# lets the cask's binary alone make them, as Ubuntu's own profiles do for Chrome. It matches every
# version's folder, so an upgrade stays covered, and that folder is yours, as the folder Claude
# Code's rule matches is.
AGY_APPARMOR_PROFILE=/etc/apparmor.d/antigravity-cli

# Prints nothing without Homebrew's environment, rather than /bin/agy
agy_cask_path() {
    [ -z "${HOMEBREW_PREFIX:-}" ] || echo "$HOMEBREW_PREFIX/bin/agy"
}

# The binary the cask's agy wrapper runs: <version>/.homebrew-command-wrappers/agy runs
# <version>/antigravity
agy_binary() {
    local wrapper
    wrapper="$(readlink -f "$(agy_cask_path)" 2>/dev/null)" || return 1
    wrapper="${wrapper%/*}"
    echo "${wrapper%/*}/antigravity"
}

agy_apparmor_profile() {
    printf '%s\n' \
        "# Lets the Antigravity CLI's terminal sandbox make user namespaces. From the dotfiles'" \
        "# antigravity step, which rewrites it." \
        "abi <abi/4.0>," \
        "include <tunables/global>" \
        "" \
        "profile antigravity-cli $HOMEBREW_PREFIX/Caskroom/antigravity-cli/*/antigravity flags=(unconfined) {" \
        "  userns," \
        "" \
        "  include if exists <local/antigravity-cli>" \
        "}"
}

# Keys agy doesn't read from settings.json, such as its default execution mode, are left out: it
# drops a value equal to the default, so setting one would never settle. Lists keep your entries.
agy_settings_filter() {
    local dirs
    dirs="$(dev_trust_dirs | jq -R . | jq -sc .)"
    # shellcheck disable=SC2016 # jq variables, not shell ones
    printf '%s\n' 'def add_all($new): (. // []) as $have | $have + ($new - $have);
    (if (.model // "") == "" or '"$AGY_REPLACE_MODEL"' then .model = "'"$AGY_MODEL"'" else . end)
    | .notifications = true
    | .showFeedbackSurvey = false
    | .usageIndicators |= add_all('"$AGY_USAGE_INDICATORS"')
    | .trustedWorkspaces |= add_all('"$dirs"')'
}

# The model in settings.json, empty when unset
agy_model() {
    jq -r '[try .model][0] // "" | tostring' "$AGY_SETTINGS" 2>/dev/null
}

configure_agy() {
    local shown
    shown="$(shown_path "$AGY_SETTINGS")"
    AGY_REPLACE_MODEL=false
    if replace_custom_value "$AGY_MODEL_NAME" "$(agy_model)" "$AGY_MODEL"; then
        AGY_REPLACE_MODEL=true
    fi
    if json_applied "$AGY_SETTINGS" "$(agy_settings_filter)"; then
        echo "  The model, notification, survey, usage, and trusted folder settings are already set in $shown"
        return 0
    fi
    json_merge "$AGY_SETTINGS" "$(agy_settings_filter)" || return 1
    echo "  Set the model, notification, survey, usage, and trusted folder settings in $shown"
}

user_instructions_files() {
    "$1" "$DOTFILES_DIR/ai_tools/user-instructions.md" "$AGY_INSTRUCTIONS"
}

# A line of its own, since Antigravity saves your global rules in the same file
add_role_check() {
    local shown
    shown="$(shown_path "$AGY_ONLY_INSTRUCTIONS")"
    if has_line "$AGY_ROLE_CHECK" "$AGY_ONLY_INSTRUCTIONS"; then
        echo "  The manager role check is already in $shown"
        return 0
    fi
    append_line "$AGY_ROLE_CHECK" "$AGY_ONLY_INSTRUCTIONS" || return 1
    echo "  Added the manager role check to $shown"
}

reviewer_hook_files() {
    "$1" "$DOTFILES_DIR/ai_tools/antigravity/reviewer-hook.sh" "$AGY_REVIEWER_HOOK"
}

# The jq filter setting the reviewer hook, a named hook as agy's docs give it, for every tool.
# run-reviewer.sh checks for this entry exactly, so it's set whole, "enabled" included.
agy_hooks_filter() {
    # shellcheck disable=SC2016 # a jq variable, not a shell one
    printf '.["dotfiles-reviewer"] = {"enabled": true, "PreToolUse": [{"matcher": ".*", "hooks": [{"type": "command", "command": %s, "timeout": 10}]}]}\n' \
        "$(jq -n --arg hook "$AGY_REVIEWER_HOOK" '$hook')"
}

# Before each model call, since agy has no event for compaction
agy_manager_hook_filter() {
    printf '.["dotfiles-manager"] = {"enabled": true, "PreInvocation": [{"type": "command", "command": "%s", "timeout": 10}]}\n' \
        "$MANAGER_HOOK_COMMAND"
}

register_agy_manager_hook() {
    local shown
    shown="$(shown_path "$AGY_HOOKS")"
    if json_applied "$AGY_HOOKS" "$(agy_manager_hook_filter)"; then
        echo "  The manager hook is already in $shown"
        return 0
    fi
    json_merge "$AGY_HOOKS" "$(agy_manager_hook_filter)" || return 1
    echo "  Added the manager hook to $shown"
}

# Registered only once its copy is executable, as agy would otherwise fail every tool call's hook
register_agy_hook() {
    local shown
    shown="$(shown_path "$AGY_HOOKS")"
    if [ ! -x "$AGY_REVIEWER_HOOK" ]; then
        echo "  The reviewer hook isn't executable at $(shown_path "$AGY_REVIEWER_HOOK"), so it isn't in $shown." >&2
        return 1
    fi
    if json_applied "$AGY_HOOKS" "$(agy_hooks_filter)"; then
        echo "  The reviewer hook is already in $shown"
        return 0
    fi
    json_merge "$AGY_HOOKS" "$(agy_hooks_filter)" || return 1
    echo "  Added the reviewer hook to $shown"
}

agy_installed() {
    local agy
    agy="$(agy_cask_path)"
    [ -n "$agy" ] && [ -x "$agy" ]
}

agy_signed_in() {
    agy_installed && "$(agy_cask_path)" login --status &>/dev/null
}

agy_status_signed_in() {
    if ! agy_installed; then
        status_item unknown "Signed in to Antigravity: agy isn't installed"
    elif agy_signed_in; then
        status_item ok "Signed in to Antigravity"
    else
        # Over SSH agy keeps its token in a file, and elsewhere in the keyring, so each needs a login
        status_item missing "Signed in to Antigravity: run agy login (see ai_tools/README.md → Manual steps)"
    fi
}

agy_apparmor_profile_current() {
    file_is "$AGY_APPARMOR_PROFILE" "$(agy_apparmor_profile)"
}

# For the manual steps' sudo work check
agy_sandbox_ready() {
    ! is_ubuntu || ! userns_restricted || agy_apparmor_profile_current
}

agy_sandbox_items() {
    items_reset
    if is_ubuntu && userns_restricted && [ -n "${HOMEBREW_PREFIX:-}" ]; then
        item --sudo "AppArmor lets agy's sandbox make user namespaces ($AGY_APPARMOR_PROFILE)" \
            "Add the AppArmor profile $AGY_APPARMOR_PROFILE so agy's sandbox can make user namespaces, and load it" \
            agy_apparmor_profile_current add_agy_apparmor_profile
    fi
}

add_agy_apparmor_profile() {
    require_cmd apparmor_parser || return 1
    if ! write_root_file "$AGY_APPARMOR_PROFILE" "$(agy_apparmor_profile)" ||
        ! sudo apparmor_parser -r "$AGY_APPARMOR_PROFILE"; then
        echo "  Couldn't add and load $AGY_APPARMOR_PROFILE, so agy's sandbox stays off." >&2
        return 1
    fi
    echo "  Added and loaded $AGY_APPARMOR_PROFILE, so agy's sandbox can make user namespaces"
}

setup_agy_sandbox() {
    echo "Setting up agy's sandbox..."
    if is_macos; then
        echo "  macOS's built-in sandbox needs no setup."
        return 0
    fi
    if ! userns_restricted; then
        echo "  AppArmor doesn't restrict user namespaces here, so agy's sandbox needs no setup."
        return 0
    fi
    agy_sandbox_items
    items_apply_confirmed --done "  agy's sandbox already has its AppArmor profile."
}

status() {
    if status_require_cmd brew agy; then
        status_cask antigravity-cli "$(agy_cask_path)"
        if is_macos; then
            status_cask antigravity /Applications/Antigravity.app
        else
            status_item skipped "Antigravity app: the laptop's app opens this machine over SSH"
        fi
    fi
    agy_status_signed_in
    if tool_home_guard --status "Antigravity settings and instructions" Antigravity GEMINI_HOME "$ANTIGRAVITY_DIR"; then
        if status_require_cmd jq "Settings in $(shown_path "$AGY_SETTINGS")"; then
            status_check "Settings in $(shown_path "$AGY_SETTINGS")" json_applied "$AGY_SETTINGS" "$(agy_settings_filter)"
            status_custom_value "$AGY_MODEL_NAME" "$(agy_model)" "$AGY_MODEL"
            # agy is one Go binary, so the keys it reads are in it as text
            ! agy_installed ||
                status_app_keys "agy knows every settings key the step sets" "$(agy_binary)" \
                    "${AGY_SETTINGS_KEYS[@]}"
        fi
        user_instructions_files status_file
        status_check "Manager role check in $(shown_path "$AGY_ONLY_INSTRUCTIONS")" \
            has_line "$AGY_ROLE_CHECK" "$AGY_ONLY_INSTRUCTIONS"
        reviewer_hook_files status_file
        if status_require_cmd jq "Hooks in $(shown_path "$AGY_HOOKS")"; then
            status_check "Reviewer hook in $(shown_path "$AGY_HOOKS")" json_applied "$AGY_HOOKS" "$(agy_hooks_filter)"
            status_check "Manager hook in $(shown_path "$AGY_HOOKS")" json_applied "$AGY_HOOKS" "$(agy_manager_hook_filter)"
        fi
    fi
    if is_macos; then
        status_item skipped "agy's sandbox: macOS's built-in sandbox needs no setup"
    elif ! userns_restricted; then
        status_item ok "agy's sandbox: AppArmor doesn't restrict user namespaces here"
    else
        agy_sandbox_items
        items_status
    fi
}

apply() {
    echo "Setting up Antigravity..."
    tool_home_guard Antigravity GEMINI_HOME "$ANTIGRAVITY_DIR" || return 1
    require_cmd jq || return 1
    require_cmd brew || return 1
    local result=0
    install_cask antigravity-cli "$(agy_cask_path)" || result=1
    if is_macos; then
        install_cask antigravity /Applications/Antigravity.app || result=1
    fi
    configure_agy || result=1
    echo "  User-level instructions:"
    user_instructions_files copy_file || result=1
    add_role_check || result=1
    echo "  Hooks:"
    reviewer_hook_files copy_file || result=1
    register_agy_hook || result=1
    register_agy_manager_hook || result=1
    setup_agy_sandbox || result=1
    return "$result"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
