#!/bin/bash
# shellcheck disable=SC2329

# The ubuntu step's UPS part (ubuntu/lib/ups.sh). It finds a UPS in udev's database, and NUT's
# config, which holds upsmon's password, stays readable only by root and the nut group, with any
# wrong owner, group, or mode put back. upsd listens only on loopback, upsmon's password survives
# re-runs and a new UPS, and the RTC wake hook acts only after a UPS shutdown.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
# shellcheck source=ubuntu-sandbox.sh
source "$TESTS_DIR/ubuntu-sandbox.sh"

load_script ubuntu/install.sh
ubuntu_sandbox_paths
as_os ubuntu

file_group() { owner_group_mode "$1" | awk '{ print $2 }'; }
mkdir -p "$NUT_DIR" "$SANDBOX/udev" "$(dirname "$UPOWER_HWDB")"
touch "$UPOWER_HWDB"

stub udevadm '[ "$1 $2" == "info --export-db" ] || exit 0
for f in "$SANDBOX"/udev/*; do [ ! -e "$f" ] || { cat "$f"; echo; }; done'
# upower's hwdb tags a UPS's hiddev child too, without the IDs
usb_device() {
    {
        echo "P: /devices/pci0000:00/0000:00:14.0/usb1/$1"
        echo "E: DEVPATH=/devices/pci0000:00/0000:00:14.0/usb1/$1"
        echo "E: SUBSYSTEM=usb"
        echo "E: DEVTYPE=usb_device"
        echo "E: ID_VENDOR_ID=$2"
        echo "E: ID_MODEL_ID=$3"
        [ "${4:-}" != ups ] || printf '%s\n' "E: UPOWER_BATTERY_TYPE=ups" "E: UPOWER_VENDOR=Cyber Power Systems"
    } > "$SANDBOX/udev/$1"
    [ "${4:-}" == ups ] || return 0
    printf '%s\n' "P: /devices/pci0000:00/0000:00:14.0/usb1/$1/$1:1.0/usbmisc/hiddev0" \
        "E: SUBSYSTEM=usbmisc" "E: UPOWER_BATTERY_TYPE=ups" "E: ID_VENDOR=CPS" > "$SANDBOX/udev/$1-hiddev"
}
unplug() { rm -f "$SANDBOX/udev/$1" "$SANDBOX/udev/$1-hiddev"; }
usb_device usb1 1d6b 0002
usb_device 1-2 abcd ef02

stub_sudo_cacheable
cache_sudo yes
stub nut-scanner 'cat "$SANDBOX/scan" 2> /dev/null || true'
# NUT 2.8.2 and later name alternative drivers in a trailing comment
ups_scan() {
    printf '%s\n' "[nutdev-usb1]" "	driver = \"$1\"	# alternately: apc_modbus" '	port = "auto"' "	vendorid = \"$2\"" \
        "	productid = \"$3\"" '	product = "CP1500PFCLCD"' '	serial = "CXXNV2000123"' '	vendor = "CPS"' \
        '	# bus = "001"' '	# device = "004"' '	# busport = "002"' > "$SANDBOX/scan"
}
stub_apt_packages '*'
stub upsc '[ -e "$SANDBOX/upsc" ] || { echo "Error: Driver not connected" >&2; exit 1; }
sed -n "s/^$2: //p" "$SANDBOX/upsc"'
upsc_answers() {
    printf '%s\n' "ups.status: $1" "battery.charge: 100" "ups.vendorid: $2" "ups.productid: $3" > "$SANDBOX/upsc"
}
stub_systemctl_units "$SANDBOX/units"
stub systemd-detect-virt 'exit 1'

# Only a device upower tags as a UPS counts, by its USB IDs
assert_eq "" "$(ups_todo)" "what the UPS part needs with no UPS on USB"
usb_device 1-3 0764 0501 ups
assert_contains "$(ups_todo)" "UPS: set up NUT for the UPS on USB (0764:0501)"

ups_scan usbhid-ups 0764 0501
assert_exit 0 setup_ups
# upsd answers only this machine, for the UPS found
assert_file_contains "$NUT_DIR/upsd.conf" "LISTEN 127.0.0.1"
assert_file_contains "$NUT_DIR/ups.conf" 'vendorid = "0764"'
assert_file_contains "$NUT_DIR/ups.conf" 'productid = "0501"'
upsmon_password() { nut_value password < "$NUT_DIR/upsd.users"; }
PASSWORD="$(upsmon_password)"
[ "${#PASSWORD}" -ge 24 ] || fail "upsmon's password is short: '$PASSWORD'"
# Root and the nut group only, since two files hold upsmon's password, with no chgrp after the
# file is written
for file in nut.conf ups.conf upsd.conf upsd.users upsmon.conf; do
    assert_eq 640 "$(file_mode "$NUT_DIR/$file")" "$file's mode"
    assert_eq "$NUT_GROUP" "$(file_group "$NUT_DIR/$file")" "$file's group"
done
assert_eq 5 "$(grep -c "install -m 0640 -g $NUT_GROUP " "$STUB_LOG")" "NUT's files installed with their group"
assert_file_not_contains "$STUB_LOG" "chgrp"
# No POWEROFF_WAIT: systemd-shutdown kills hooks after 90 s, so the RTC wake hook covers a UPS
# that keeps power. It acts only after a UPS shutdown, which leaves /etc/killpower.
assert_file_contains "$NUT_DIR/upsmon.conf" "POWERDOWNFLAG /etc/killpower"
stub rtcwake
HOOK_COPY="$SANDBOX/rtc-hook-copy"
sed -e "s|/etc/killpower|$SANDBOX/killpower|g" -e "s|/usr/sbin/rtcwake|rtcwake|" "$UPS_RTC_HOOK" > "$HOOK_COPY"
assert_exit 0 sh "$HOOK_COPY" poweroff
assert_file_not_contains "$STUB_LOG" "rtcwake"
touch "$SANDBOX/killpower"
assert_exit 0 sh "$HOOK_COPY" poweroff
assert_file_contains "$STUB_LOG" "rtcwake -m no -s 900"

upsc_answers OL 0764 0501
assert_exit 0 setup_ups
assert_eq "$PASSWORD" "$(upsmon_password)" "upsmon's password after a second run"

# A wrong owner, group, or mode gets only that file rewritten. A test can't chown or chgrp to
# another user or group, so $SANDBOX/upsmon-meta stands in for upsmon.conf's owner, group, and
# mode until the step rewrites it.
wrap_fn owner_group_mode 'if [ "$1" == "$NUT_DIR/upsmon.conf" ] && [ -e "$SANDBOX/upsmon-meta" ]; then
    cat "$SANDBOX/upsmon-meta"
else
    real_owner_group_mode "$@"
fi'
# rewritten <what broke>: as a failed chown or chgrp leaves it, the stand-in goes once rewritten
rewritten() {
    assert_exit 0 setup_ups
    assert_eq 1 "$(grep -c 'install -m 0640' "$STUB_LOG")" "NUT files rewritten after $1"
    rm -f "$SANDBOX/upsmon-meta"
    assert_eq "" "$(ups_todo)" "what the UPS part needs after re-running for $1"
}
echo "nobody $NUT_GROUP 640" > "$SANDBOX/upsmon-meta"
rewritten "a wrong owner"
echo "$NUT_OWNER other 640" > "$SANDBOX/upsmon-meta"
rewritten "a wrong group"
# 0644 and 0666 leak the password, 0600 locks out the nut group
for mode in 644 666 600; do
    chmod "$mode" "$NUT_DIR/upsd.users"
    rewritten "mode $mode"
    assert_eq 640 "$(file_mode "$NUT_DIR/upsd.users")" "upsd.users's mode after a re-run from $mode"
done

# A new UPS rewrites only ups.conf, keeping upsmon's password
unplug 1-3
usb_device 1-4 0463 ffff ups
ups_scan usbhid-ups 0463 ffff
rm "$SANDBOX/upsc"
assert_exit 0 setup_ups
assert_file_contains "$NUT_DIR/ups.conf" 'vendorid = "0463"'
assert_file_contains "$NUT_DIR/ups.conf" 'productid = "ffff"'
assert_file_not_contains "$NUT_DIR/ups.conf" "0764"
assert_eq "$PASSWORD" "$(upsmon_password)" "upsmon's password after a new UPS"
assert_eq 1 "$(grep -c 'install -m 0640' "$STUB_LOG")" "files rewritten for a new UPS"
test_done
