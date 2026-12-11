# shellcheck shell=bash
# What keeps the machine answering when memory runs out or it hangs: earlyoom, the hardware
# watchdog, and /tmp on disk. ubuntu/install.sh sets the constants.

earlyoom_drop_in_current() {
    cmp -s "$EARLYOOM_DROP_IN_SRC" "$EARLYOOM_DROP_IN" && unit_loaded_current "$EARLYOOM_UNIT"
}

earlyoom_ready() {
    apt_installed earlyoom && earlyoom_drop_in_current && unit_on "$EARLYOOM_UNIT"
}

# The package starts earlyoom on its own thresholds, and enable --now leaves a running or a failed
# unit as it is, so restart it
install_earlyoom() {
    local restart=false
    if ! apt_installed earlyoom; then
        apt_install_fresh earlyoom || return 1
        restart=true
    fi
    if ! earlyoom_drop_in_current; then
        install_root_unit "$EARLYOOM_DROP_IN_SRC" "$EARLYOOM_DROP_IN" || return 1
        restart=true
    fi
    enable_units_now "$EARLYOOM_UNIT" || return 1
    if "$restart" || ! unit_active "$EARLYOOM_UNIT"; then
        sudo systemctl restart "$EARLYOOM_UNIT"
    fi
}

watchdog_files_current() {
    cmp -s "$WATCHDOG_UNIT_SRC" "$WATCHDOG_UNIT_FILE" && unit_loaded_current "$WATCHDOG_UNIT" &&
        file_is "$WATCHDOG_CONF" "$WATCHDOG_CONF_CONTENT"
}

# What systemd runs with, not what the file says
watchdog_timeout_set() {
    [ "$(systemctl show -p RuntimeWatchdogUSec --value 2>/dev/null)" == "$WATCHDOG_TIMEOUT" ]
}

watchdog_no_device() {
    echo "the $WATCHDOG_MODULE driver found no watchdog on this board, so nothing resets the machine when it hangs; journalctl -k -g $WATCHDOG_MODULE says why"
}

# Sets ITEM_DETAIL to why the files in place aren't enough
watchdog_armed() {
    watchdog_files_current && unit_enabled "$WATCHDOG_UNIT" || return 1
    if [ ! -e "$WATCHDOG_DEVICE" ]; then
        # shellcheck disable=SC2034 # the item drivers read it
        ITEM_DETAIL="$(watchdog_no_device)"
        return 1
    fi
    watchdog_timeout_set && return 0
    ITEM_DETAIL="systemd hasn't taken the timeout; it does at the next reboot"
    return 1
}

# restart, since the unit stays active once it has run, even when the driver found nothing.
# daemon-reload makes systemd read the timeout as well as the unit.
arm_watchdog() {
    install_root_copy "$WATCHDOG_UNIT_SRC" "$WATCHDOG_UNIT_FILE" 0644 || return 1
    file_is "$WATCHDOG_CONF" "$WATCHDOG_CONF_CONTENT" ||
        write_root_content WATCHDOG_CONF WATCHDOG_CONF_CONTENT || return 1
    sudo systemctl daemon-reload || return 1
    sudo systemctl enable "$WATCHDOG_UNIT" && sudo systemctl restart "$WATCHDOG_UNIT" || return 1
    if [ ! -e "$WATCHDOG_DEVICE" ]; then
        echo "  No $WATCHDOG_DEVICE: $(watchdog_no_device)." >&2
        return 1
    fi
    watchdog_timeout_set && return 0
    echo "  systemd hasn't taken the watchdog's timeout; it does at the next reboot." >&2
    return 1
}

# A masked tmp.mount leaves /tmp a directory on the root disk, from the next boot. Sets ITEM_STATE
# until then.
tmp_on_disk() {
    [ "$(systemctl is-enabled "$TMP_MOUNT" 2>/dev/null)" == masked ] || return 1
    if [ "$(findmnt -n -o FSTYPE /tmp 2>/dev/null)" == tmpfs ]; then
        # shellcheck disable=SC2034 # the item drivers read them
        ITEM_STATE=info ITEM_DETAIL="from the next reboot; until then its files use memory"
    fi
    return 0
}

# Not --now: unmounting /tmp would take the files in it from running programs
move_tmp_to_disk() {
    sudo systemctl mask "$TMP_MOUNT" || return 1
    echo "  /tmp moves to disk at the next reboot. Until then its files use memory."
}
