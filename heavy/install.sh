#!/bin/bash
set -euo pipefail

# Copy heavy, which queues heavy commands, and on Ubuntu cap its jobs' and agents' memory.
# heavy's jobs share HEAVY_PERCENT of RAM in heavy.slice, and agent sessions SESSIONS_PERCENT in
# SESSIONS_SLICE, T3 Code's own slice: a slice can't be moved under another, so claude and codex
# from a terminal join T3 Code's for one cap to cover every session. The docker step gives
# containers heavy's share, which heavy counts them against. heavy/bin/heavy says how it queues.
# On Ubuntu it reloads your systemd user manager whatever HOME is, and with a temp HOME fails after,
# since the manager doesn't read the units there. It stops before any change while the running
# sessions hold more than their cap.

# shellcheck source=../lib/common.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"
# shellcheck source=../lib/systemd.sh
source "$DOTFILES_DIR/lib/systemd.sh"

# Not XDG_CONFIG_HOME: the user manager doesn't see the shell's
HEAVY_UNIT_DIR="$HOME/.config/systemd/user"
HEAVY_SLICE=heavy.slice
HEAVY_PERCENT=60
SESSIONS_SLICE="app-t3code.slice"
SESSIONS_PERCENT=25
MEMINFO=/proc/meminfo
CGROUP_ROOT=/sys/fs/cgroup
GIB=1073741824

heavy_files() {
    local status=0
    "$1" "$DOTFILES_DIR/heavy/bin/heavy" "$HOME/.local/bin/heavy" || status=1
    is_ubuntu || return "$status"
    "$1" "$DOTFILES_DIR/heavy/systemd/heavy.slice" "$HEAVY_UNIT_DIR/$HEAVY_SLICE" || status=1
    "$1" "$DOTFILES_DIR/heavy/systemd/sessions.conf" "$HEAVY_UNIT_DIR/$SESSIONS_SLICE.d/dotfiles.conf" || status=1
    return "$status"
}

# slice_capped <slice> <percent>: systemd holds the cap, within 1% of that share of RAM, which a
# daemon-reload it hasn't had since the files changed, or a set-property, would leave at another
slice_capped() {
    local props max total want
    props="$(systemctl --user show -p MemoryMax -p NeedDaemonReload "$1" 2>/dev/null)" || return 1
    grep -qx NeedDaemonReload=no <<< "$props" || return 1
    max="$(sed -n 's/^MemoryMax=//p' <<< "$props")"
    total="$(awk '$1 == "MemTotal:" { print $2 }' "$MEMINFO" 2>/dev/null)"
    case "$max:$total" in *[!0-9:]* | :* | *:) return 1 ;; esac
    want=$((total * 1024 * $2 / 100))
    [ "$max" -ge $((want - want / 100)) ] && [ "$max" -le $((want + want / 100)) ]
}

caps_loaded() {
    slice_capped "$HEAVY_SLICE" "$HEAVY_PERCENT" && slice_capped "$SESSIONS_SLICE" "$SESSIONS_PERCENT"
}

# Prints the bytes the running sessions hold that the kernel can't reclaim, or nothing with no
# session running
sessions_held() {
    local cgroup
    cgroup="$(systemctl --user show -p ControlGroup --value "$SESSIONS_SLICE" 2>/dev/null)" || return 0
    [ -n "$cgroup" ] && [ -r "$CGROUP_ROOT$cgroup/memory.stat" ] || return 0
    awk '$1 == "anon" || $1 == "shmem" { sum += $2 } END { printf "%.0f\n", sum }' "$CGROUP_ROOT$cgroup/memory.stat"
}

# A cap loaded below what the sessions hold makes the kernel kill some of them at once, so it
# needs a tenth of room
sessions_fit() {
    local held total cap
    ! slice_capped "$SESSIONS_SLICE" "$SESSIONS_PERCENT" || return 0
    held="$(sessions_held)"
    total="$(awk '$1 == "MemTotal:" { print $2 }' "$MEMINFO" 2>/dev/null)"
    case "$held:$total" in *[!0-9:]* | :* | *:) return 0 ;; esac
    cap=$((total * 1024 * SESSIONS_PERCENT / 100))
    [ "$held" -gt $((cap - cap / 10)) ] || return 0
    echo "  Agent sessions hold $((held / GIB)).$((held % GIB * 10 / GIB)) GiB of memory now, and this step caps them at $((cap / GIB)).$((cap % GIB * 10 / GIB)) GiB" >&2
    echo "  together ($SESSIONS_PERCENT% of RAM), so loading the cap would make the kernel kill some. Close some" >&2
    echo "  sessions, then re-run the step." >&2
    return 1
}

CAPS_TEXT="heavy's jobs at $HEAVY_PERCENT% of RAM ($HEAVY_SLICE), and agent sessions at $SESSIONS_PERCENT% ($SESSIONS_SLICE)"

load_caps() {
    if caps_loaded; then
        echo "  The memory caps are already loaded: $CAPS_TEXT"
        return 0
    fi
    user_manager_reachable "the memory caps aren't loaded" || return 0
    systemctl --user daemon-reload || return 1
    if ! caps_loaded; then
        echo "  systemd reloaded, but the memory caps aren't in effect. Check what sets MemoryMax:" >&2
        echo "    systemctl --user show -p MemoryMax -p DropInPaths $HEAVY_SLICE $SESSIONS_SLICE" >&2
        return 1
    fi
    echo "  Loaded the memory caps: $CAPS_TEXT"
}

status() {
    heavy_files status_file
    if is_ubuntu; then
        status_check "Memory caps loaded: $CAPS_TEXT" caps_loaded
    else
        status_item skipped "Memory caps: macOS has no cgroups, so heavy only queues there"
    fi
}

apply() {
    local status=0
    ! is_ubuntu || sessions_fit || return 1
    copy_step "Copying heavy..." heavy_files || status=1
    if ! is_ubuntu; then
        echo "  macOS has no cgroups to cap memory with, so heavy only queues there."
        return "$status"
    fi
    [ "$status" -ne 0 ] || load_caps || status=1
    return "$status"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
