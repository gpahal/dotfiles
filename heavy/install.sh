#!/bin/bash
set -euo pipefail

# Copy heavy, which queues heavy commands, and on Ubuntu cap its jobs' and agents' memory.
# heavy's jobs share HEAVY_PERCENT of RAM in heavy.slice, and agent sessions SESSIONS_PERCENT in
# SESSIONS_SLICE, T3 Code's own slice: a slice can't be moved under another, so claude and codex
# from a terminal join T3 Code's for one cap to cover every session. Each session also gets
# SESSION_PERCENT, so one can't take the others' room, and outlives a command the kernel kills. The
# docker step gives containers heavy's share, which heavy counts them against. The caps leave little
# for the rest of the machine, so heavy starts fewer jobs as sessions use more; heavy/bin/heavy says
# how.
# On Ubuntu it reloads your systemd user manager whatever HOME is, and with a temp HOME fails after,
# since the manager doesn't read the units there. The reload caps the running sessions too, so it
# stops before any change while one, or all together, hold more than their cap.

# shellcheck source=../lib/common.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"
# shellcheck source=../lib/systemd.sh
source "$DOTFILES_DIR/lib/systemd.sh"

# Not XDG_CONFIG_HOME: the user manager doesn't see the shell's
HEAVY_UNIT_DIR="$HOME/.config/systemd/user"
HEAVY_SLICE=heavy.slice
HEAVY_PERCENT=60
SESSIONS_SLICE="app-t3code.slice"
SESSIONS_PERCENT=35
# T3 Code runs each session in t3code-<agent>-<id>.scope, and systemd reads t3code-.scope.d for them
SESSION_SCOPES='t3code-*.scope'
SESSION_PERCENT=20
SESSION_CONF="$HEAVY_UNIT_DIR/t3code-.scope.d/dotfiles.conf"
MEMINFO=/proc/meminfo
CGROUP_ROOT=/sys/fs/cgroup
GIB=1073741824

heavy_files() {
    local status=0
    "$1" "$DOTFILES_DIR/heavy/bin/heavy" "$HOME/.local/bin/heavy" || status=1
    is_ubuntu || return "$status"
    "$1" "$DOTFILES_DIR/heavy/systemd/heavy.slice" "$HEAVY_UNIT_DIR/$HEAVY_SLICE" || status=1
    "$1" "$DOTFILES_DIR/heavy/systemd/sessions.conf" "$HEAVY_UNIT_DIR/$SESSIONS_SLICE.d/dotfiles.conf" || status=1
    "$1" "$DOTFILES_DIR/heavy/systemd/session.conf" "$SESSION_CONF" || status=1
    return "$status"
}

total_bytes() {
    awk '$1 == "MemTotal:" { printf "%.0f\n", $2 * 1024 }' "$MEMINFO" 2>/dev/null
}

# unit_capped <unit> <percent>: systemd holds the cap, within 1% of that share of RAM, which a
# daemon-reload it hasn't had since the files changed, or a set-property, would leave at another
unit_capped() {
    local props max total want
    props="$(systemctl --user show -p MemoryMax -p NeedDaemonReload "$1" 2>/dev/null)" || return 1
    grep -qx NeedDaemonReload=no <<< "$props" || return 1
    max="$(sed -n 's/^MemoryMax=//p' <<< "$props")"
    total="$(total_bytes)"
    case "$max:$total" in *[!0-9:]* | :* | *:) return 1 ;; esac
    want=$((total * $2 / 100))
    [ "$max" -ge $((want - want / 100)) ] && [ "$max" -le $((want + want / 100)) ]
}

# Every running T3 Code session has its own cap. With none running there's nothing to ask systemd.
each_session_capped() {
    local unit units
    units="$(systemctl --user list-units --type=scope --no-legend --plain "$SESSION_SCOPES" 2>/dev/null)" || return 1
    while read -r unit _; do
        # One that ended since isn't uncapped
        [ -z "$unit" ] || unit_capped "$unit" "$SESSION_PERCENT" ||
            ! systemctl --user is-active --quiet "$unit" || return 1
    done <<< "$units"
}

caps_loaded() {
    unit_capped "$HEAVY_SLICE" "$HEAVY_PERCENT" && unit_capped "$SESSIONS_SLICE" "$SESSIONS_PERCENT" &&
        each_session_capped
}

# held <cgroup dir>: the bytes in it that the kernel can't reclaim, or nothing once it's gone
held() {
    [ ! -r "$1/memory.stat" ] ||
        awk '$1 == "anon" || $1 == "shmem" { sum += $2 } END { printf "%.0f\n", sum }' "$1/memory.stat" 2>/dev/null || true
}

gib() {
    echo "$(($1 / GIB)).$(($1 % GIB * 10 / GIB)) GiB"
}

# over_cap <held> <percent>: prints the cap when the held bytes leave less than a tenth of it free,
# since the kernel kills at once what's over a cap as it loads
over_cap() {
    local total cap
    total="$(total_bytes)"
    case "$1:$total" in *[!0-9:]* | :* | *:) return 1 ;; esac
    cap=$((total * $2 / 100))
    [ "$1" -gt $((cap - cap / 10)) ] && echo "$cap"
}

sessions_fit() {
    local cgroup dir bytes cap status=0
    ! caps_loaded || return 0
    cgroup="$(systemctl --user show -p ControlGroup --value "$SESSIONS_SLICE" 2>/dev/null)" || return 0
    # Empty with no session running
    [ -n "$cgroup" ] && [ -d "$CGROUP_ROOT$cgroup" ] || return 0
    bytes="$(held "$CGROUP_ROOT$cgroup")"
    if cap="$(over_cap "$bytes" "$SESSIONS_PERCENT")"; then
        echo "  Agent sessions hold $(gib "$bytes") of memory now, and this step caps them at $(gib "$cap")" >&2
        echo "  together ($SESSIONS_PERCENT% of RAM)." >&2
        status=1
    fi
    while IFS= read -r dir; do
        bytes="$(held "$dir")"
        cap="$(over_cap "$bytes" "$SESSION_PERCENT")" || continue
        echo "  The agent session ${dir##*/} holds $(gib "$bytes") of memory now, and this step caps" >&2
        echo "  each at $(gib "$cap") ($SESSION_PERCENT% of RAM)." >&2
        status=1
    done < <(find "$CGROUP_ROOT$cgroup" -type d -name "$SESSION_SCOPES" 2>/dev/null)
    [ "$status" -eq 0 ] ||
        echo "  Loading the cap would make the kernel kill some. Close some sessions, then re-run the step." >&2
    return "$status"
}

CAPS_TEXT="heavy's jobs at $HEAVY_PERCENT% of RAM ($HEAVY_SLICE), and agent sessions at $SESSIONS_PERCENT% together ($SESSIONS_SLICE) and $SESSION_PERCENT% each"

# load_caps <changed>: with no session running, only a changed file says that systemd needs a reload
load_caps() {
    if ! "$1" && caps_loaded; then
        echo "  The memory caps are already loaded: $CAPS_TEXT"
        return 0
    fi
    user_manager_reachable "the memory caps aren't loaded" || return 0
    systemctl --user daemon-reload || return 1
    if ! caps_loaded; then
        echo "  systemd reloaded, but the memory caps aren't in effect. Check what sets MemoryMax:" >&2
        echo "    systemctl --user show -p MemoryMax -p DropInPaths $HEAVY_SLICE $SESSIONS_SLICE '$SESSION_SCOPES'" >&2
        return 1
    fi
    echo "  Loaded the memory caps: $CAPS_TEXT"
}

status() {
    heavy_files status_file
    if is_ubuntu; then
        status_check "Memory caps loaded: $CAPS_TEXT" caps_loaded
    else
        status_item skipped "Memory caps: macOS has no cgroups, so heavy watches its jobs' memory there"
    fi
}

apply() {
    local status=0 changed=false
    ! is_ubuntu || sessions_fit || return 1
    cmp -s "$DOTFILES_DIR/heavy/systemd/session.conf" "$SESSION_CONF" || changed=true
    copy_step "Copying heavy..." heavy_files || status=1
    if ! is_ubuntu; then
        echo "  macOS has no cgroups to cap memory with, so heavy watches its jobs' memory there."
        return "$status"
    fi
    [ "$status" -ne 0 ] || load_caps "$changed" || status=1
    return "$status"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
