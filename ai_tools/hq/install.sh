#!/bin/bash
set -euo pipefail

# Run hq, which runs your managers' agents, as a service with a panel on the tailnet.
# It signs hq in to T3 Code, once you agree. The t3-code step gives T3 Code's threads its tools.
# It starts a user service and runs tailscale serve, whatever HOME is: test it in an Ubuntu VM with
# systemd.

# shellcheck source=../../lib/common.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/lib/common.sh"
# shellcheck source=../../lib/system.sh
source "$DOTFILES_DIR/lib/system.sh"
# shellcheck source=../../lib/systemd.sh
source "$DOTFILES_DIR/lib/systemd.sh"
# shellcheck source=../../ubuntu/lib/paths.sh
source "$DOTFILES_DIR/ubuntu/lib/paths.sh"
# For ntfy_host and ntfy_tailscale_status, which ask Tailscale about this machine
# shellcheck source=../../ntfy/lib/server.sh
source "$DOTFILES_DIR/ntfy/lib/server.sh"

# shellcheck disable=SC2034 # main reads it
STEP_OS=ubuntu
# Tailscale and linger come from ubuntu, the server that takes its alerts from ntfy, and t3 from t3-code
# shellcheck disable=SC2034 # run_steps reads it
STEP_NEEDS="homebrew ubuntu ntfy t3-code"

HQ_DIR="$HOME/.local/share/dotfiles/hq"
HQ_COMMAND="$HOME/.local/bin/hq"
# Not XDG_DATA_HOME or XDG_CONFIG_HOME: the service doesn't see the shell's
HQ_BACKUPS="$HOME/.local/share/hq/backups"
HQ_SIGN_IN="$HOME/.local/share/hq/sign-in"
HQ_UNIT_NAME=hq.service
HQ_UNIT="$HOME/.config/systemd/user/$HQ_UNIT_NAME"
# Alerts your phone once hq.service gave up
HQ_STOPPED_UNIT="$HOME/.config/systemd/user/hq-stopped.service"
HQ_LOCAL_URL=http://127.0.0.1:3774
# Not 443, which is left for T3 Code, or 8443, which Funnel gives to the internet for ntfy
HQ_PORT=8444
HQ_BACKUP_DAYS=3
# hq's own alerts begin then too
HQ_SIGN_IN_DAYS=5

hq_files() {
    local file status=0
    for file in hq/__main__.py hq/alerts.py hq/engine.py hq/handover.py hq/manager.md hq/models.json hq/models.py \
        hq/prompts.py hq/repo.py hq/schema.sql hq/steps.py hq/store.py hq/t3.py hq/times.py hq/tools.py hq/web.py \
        page/app.js page/index.html page/style.css; do
        "$1" "$DOTFILES_DIR/ai_tools/hq/$file" "$HQ_DIR/$file" || status=1
    done
    "$1" "$DOTFILES_DIR/ai_tools/hq/hq-command.sh" "$HQ_COMMAND" || status=1
    return "$status"
}

# Its own unit, so agents running out of memory don't take it down
hq_unit() {
    printf '%s\n' "# From the dotfiles hq step" \
        "[Unit]" "Description=hq, which runs your managers' agents" \
        "OnFailure=hq-stopped.service" "StartLimitIntervalSec=300" "StartLimitBurst=5" "" \
        "[Service]" \
        "Environment=PATH=$HOME/.local/bin:${HOMEBREW_PREFIX:-/home/linuxbrew/.linuxbrew}/bin:/usr/local/bin:/usr/bin:/bin" \
        "ExecStart=/usr/bin/python3 $(systemd_quote "$HQ_DIR/hq") serve --url https://$1:$HQ_PORT" \
        "Restart=always" "RestartSec=5" "UMask=0077" "" \
        "[Install]" "WantedBy=default.target"
}

hq_stopped_unit() {
    printf '%s\n' "# From the dotfiles hq step" \
        "[Unit]" "Description=An alert that hq stopped" "" \
        "[Service]" "Type=oneshot" \
        "ExecStart=/usr/bin/python3 $(systemd_quote "$HQ_DIR/hq") stopped"
}

# hq_panel <jq filter>: the filter's answer about what the panel shows
hq_panel() {
    curl -fsS --noproxy '*' --max-time 5 "$HQ_LOCAL_URL/api/panel" 2>/dev/null | jq -r "$1" 2>/dev/null
}

hq_answers() {
    [ "$(hq_panel 'has("projects")')" == true ]
}

# For at least a few more days
hq_signed_in() {
    local ends
    ends="$(jq -r '.ends_at // 0' "$HQ_SIGN_IN" 2>/dev/null)" || return 1
    [ "${ends:-0}" -gt $(($(date +%s) + HQ_SIGN_IN_DAYS * 86400)) ]
}

sign_in_hq() {
    hq_signed_in && return 0
    if ! confirm "  Sign hq in to T3 Code? For 30 days it can start, read and stop threads, with Auto's permissions."; then
        echo "  hq isn't signed in to T3 Code, so no manager can start. Run hq sign-in."
        return 0
    fi
    "$HQ_COMMAND" sign-in | sed 's/^/  /'
}

hq_wait() {
    local _
    for _ in $(seq 1 20); do
        ! hq_answers || return 0
        sleep 0.5
    done
    echo "  hq doesn't answer on $HQ_LOCAL_URL. journalctl --user -u hq says why." >&2
    return 1
}

# On the tailnet, and never on the internet through Funnel
hq_served() {
    local host config
    host="$(ntfy_host)" || return 1
    config="$(tailscale serve status --json 2>/dev/null)" || return 1
    jq -e --arg hp "$host:$HQ_PORT" --arg target "$HQ_LOCAL_URL" \
        '.AllowFunnel[$hp] != true and .Web[$hp].Handlers["/"].Proxy == $target' <<< "$config" &>/dev/null
}

serve_hq() {
    tailscale serve --bg --yes --https="$HQ_PORT" "$HQ_LOCAL_URL" > /dev/null
}

hq_items() {
    items_reset
    item "hq's panel on the tailnet (https://$(ntfy_host || echo '<desktop>'):$HQ_PORT)" \
        "Give the tailnet hq's panel" hq_served serve_hq
}

start_hq() {
    local host="$1" COPIED=false changed=false
    hq_files copy_file || return 1
    "$COPIED" && changed=true
    mkdir -p "$(dirname "$HQ_UNIT")" || return 1
    if ! file_is "$HQ_UNIT" "$(hq_unit "$host")"; then
        write_content "$HQ_UNIT" "$(hq_unit "$host")" || return 1
        changed=true
    fi
    if ! file_is "$HQ_STOPPED_UNIT" "$(hq_stopped_unit)"; then
        write_content "$HQ_STOPPED_UNIT" "$(hq_stopped_unit)" || return 1
        changed=true
    fi
    user_manager_reachable "hq isn't running" || return 0
    if "$changed" || ! unit_loaded_current --user "$HQ_UNIT_NAME"; then
        systemctl --user daemon-reload || return 1
    fi
    unit_enabled --user "$HQ_UNIT_NAME" || systemctl --user enable "$HQ_UNIT_NAME" || return 1
    if "$changed"; then
        systemctl --user restart "$HQ_UNIT_NAME" || return 1
    elif ! unit_active --user "$HQ_UNIT_NAME"; then
        systemctl --user start "$HQ_UNIT_NAME" || return 1
    else
        echo "  hq is already running."
        return 0
    fi
    hq_wait || return 1
    echo "  Started hq."
}

apply() {
    local host result=0 MEMO_SCOPE="${MEMO_SCOPE:-$((MEMO_SEQ += 1))}"
    echo "Setting up hq..."
    # Where the t3-code step puts t3, which a shell from before doesn't have on its PATH
    local PATH="$HOME/.local/bin:$PATH"
    require_cmd jq || return 1
    require_cmd curl || return 1
    require_cmd tailscale || return 1
    require_cmd t3 || return 1
    # Cached for the checks below, which ask inside $( )
    ntfy_tailscale_status > /dev/null || true
    if ! host="$(ntfy_host)"; then
        echo "  This machine has no name on the tailnet. Run sudo tailscale up, and turn on MagicDNS in the" >&2
        echo "  Tailscale admin console's DNS page, then re-run bash setup.sh hq." >&2
        return 1
    fi
    lingering || echo "  Linger is off, so hq only starts once you log in. Run bash setup.sh ubuntu."
    start_hq "$host" || return 1
    sign_in_hq || result=1
    if ! tailscale_cap https; then
        echo "  hq's panel isn't on the tailnet yet: turn on HTTPS certificates in the Tailscale admin" >&2
        echo "  console's DNS page, then re-run bash setup.sh hq." >&2
        return 1
    fi
    hq_items
    items_apply_confirmed --done "  hq's panel is already on the tailnet." || result=1
    return "$result"
}

status_hq_backup() {
    local text="hq's nightly backup" newest="" file
    for file in "$HQ_BACKUPS"/hq-*.db; do
        [ ! -e "$file" ] || newest="$file"
    done
    if [ -z "$newest" ]; then
        status_item info "$text: none yet; the first is made after 3:00"
    elif [ -n "$(find "$newest" -mtime "-$HQ_BACKUP_DAYS")" ]; then
        status_item ok "$text"
    else
        status_item missing "$text: the newest is over $HQ_BACKUP_DAYS days old; journalctl --user -u hq says why"
    fi
}

status() {
    local host MEMO_SCOPE="${MEMO_SCOPE:-$((MEMO_SEQ += 1))}"
    status_require_cmd jq "hq" || return 0
    status_require_cmd tailscale "hq's panel on the tailnet" || return 0
    # Cached for the checks below, which ask inside $( )
    ntfy_tailscale_status > /dev/null || true
    hq_files status_file
    if host="$(ntfy_host)" && file_is "$HQ_UNIT" "$(hq_unit "$host")"; then
        status_item ok "$(shown_path "$HQ_UNIT")"
    else
        status_item missing "$(shown_path "$HQ_UNIT"): not as the step writes it; re-run bash setup.sh hq"
    fi
    file_is "$HQ_STOPPED_UNIT" "$(hq_stopped_unit)" ||
        status_item missing "$(shown_path "$HQ_STOPPED_UNIT"): not as the step writes it; re-run bash setup.sh hq"
    status_check "hq starts at boot" unit_enabled --user "$HQ_UNIT_NAME"
    hq_items
    items_status
    if ! hq_answers; then
        status_item missing "hq answers on $HQ_LOCAL_URL; journalctl --user -u hq says why it doesn't"
        return 0
    fi
    status_item ok "hq answers on $HQ_LOCAL_URL"
    if hq_signed_in; then
        status_item ok "hq is signed in to T3 Code"
        # Signed out, that is its trouble
        [ "$(hq_panel '.problem')" == null ] || status_item missing "hq's own work goes through; now: $(hq_panel '.problem')"
    else
        status_item missing "hq is signed in to T3 Code for $HQ_SIGN_IN_DAYS more days; run hq sign-in"
    fi
    status_hq_backup
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
