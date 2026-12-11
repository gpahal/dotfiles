#!/bin/bash
# shellcheck disable=SC2329 # the step calls the functions this test replaces

# The docker step. A declined run writes no source, and the root-equivalent docker group gets its
# own question, asked only by the run that installs Docker. Status never starts a stopped daemon,
# and reports container ports published on every address, which ufw doesn't filter. daemon.json
# keeps your settings and starts containers in docker.slice, where they're capped together, and
# the old file comes back when Docker rejects the new one.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

command -v jq &>/dev/null || skip "jq isn't installed"
# apt-config stays a sentinel: only the ubuntu step checks the upgrade schedule
load_script docker/install.sh
as_os ubuntu
sandbox_paths docker/install.sh
stub pgrep 'exit 1'
# id says you're me, in the docker group while $SANDBOX/in-group exists
stub id 'case "$1" in -un) echo me ;; -nG) [ -e "$SANDBOX/in-group" ] && echo "me docker" || echo me ;; esac'
# shellcheck disable=SC2034 # the docker step reads it
CURRENT_USER=me
stub_dpkg_arch
# install-fails fails the packages' install; update-fails fails the full update
stub_apt_packages --apt-get 'case "$*" in
    *"install -y docker-ce"*) [ ! -e "$SANDBOX/install-fails" ] || exit 100 ;;
    *" update") [ ! -e "$SANDBOX/update-fails" ] || exit 100 ;;
esac'
# Both units start enabled and running
UNITS="$SANDBOX/units"
stub_systemctl_units "$UNITS"
touch "$UNITS"/docker.service.{enabled,active} "$UNITS"/docker.socket.{enabled,active}
# docker prints $SANDBOX/docker-df or docker-ps, and exits with its .status file
stub docker 'case "$1 $2" in
    "system df") out=docker-df ;;
    "ps --format") out=docker-ps ;;
    *) exit 1 ;;
esac
cat "$SANDBOX/$out" 2> /dev/null
exit "$(cat "$SANDBOX/$out.status" 2> /dev/null || echo 0)"'
stub dockerd
stub_sudo_cacheable
# fetch gives the key the step pins
stub_fetch
stub_gpg_fpr "$DOCKER_KEY_FPR"

# Docker installed and set up as the step leaves it, with you in the docker group
docker_set_up() {
    printf '%s\n' "${DOCKER_PACKAGES[@]}" > "$SANDBOX/installed"
    mkdir -p "$(dirname "$DOCKER_DAEMON_CONFIG")" "$(dirname "$DOCKER_UNATTENDED_CONF")" "$(dirname "$DOCKER_SOURCES")"
    jq "$DOCKER_DAEMON_SETTINGS" <<< '{}' > "$DOCKER_DAEMON_CONFIG"
    mkdir -p "$(dirname "$DOCKER_SLICE")"
    cp "$DOCKER_SLICE_SRC" "$DOCKER_SLICE"
    printf '%s\n' "$DOCKER_UNATTENDED_CONTENT" > "$DOCKER_UNATTENDED_CONF"
    docker_sources > "$DOCKER_SOURCES"
    touch "$SANDBOX/in-group"
}

reset() {
    rm -rf "$SANDBOX/etc/apt" "$SANDBOX/update-fails" "$SANDBOX/install-fails" "$DOCKER_DAEMON_CONFIG"
    mkdir -p "$(dirname "$DOCKER_SOURCES")"
    stub_http_status
    : > "$SANDBOX/installed"
    touch "$SANDBOX/in-group"
    : > "$STUB_LOG"
    answer no
}

# Declined: nothing is written
reset
assert_exit 0 main
[ ! -e "$DOCKER_SOURCES" ] || fail "docker.sources was written without a yes"

# The docker group is root-equivalent, so it gets its own question
reset
rm "$SANDBOX/in-group"
answer yes
wrap_fn confirm 'if [[ "$1" == *"docker group"* ]]; then
    echo "$1 n"
    return 1
fi
real_confirm "$@"'
assert_exit 0 main
assert_file_contains "$STUB_LOG" "install -y docker-ce"
assert_file_not_contains "$STUB_LOG" "usermod"
restore_fn confirm
# Only the run that installs Docker asks
reset
docker_set_up
rm "$SANDBOX/in-group"
answer yes
assert_exit 0 main
assert_file_not_contains "$STUB_LOG" "usermod"

# --- status: read-only, and never starting a stopped daemon ---
reset
docker_set_up
docker_df() {
    printf '%b' "$1" > "$SANDBOX/docker-df"
    echo "${2:-0}" > "$SANDBOX/docker-df.status"
}
docker_df 'Images\t1\t1GB\t0B\n'
# docker.socket would start a stopped daemon
rm "$UNITS/docker.service.active"
assert_read_only 0 diag status_docker_usage
assert_file_not_contains "$STUB_LOG" "docker system"
touch "$UNITS/docker.service.active"
# Ports on every address bypass ufw; 127.0.0.1, other given addresses, and unpublished ports are fine
printf '%b\n' 'web\t0.0.0.0:8080->80/tcp, [::]:8080->80/tcp, 127.0.0.1:9000->9000/tcp' \
    'db\t5432/tcp' 'local\t127.0.0.1:3000->3000/tcp, 192.168.1.5:53->53/udp' > "$SANDBOX/docker-ps"
assert_read_only 3 diag status_docker_ports
assert_contains "$RUN_OUTPUT" "missing    Container ports published on every address, which ufw doesn't filter: web 0.0.0.0:8080->80/tcp, web [::]:8080->80/tcp;"
printf '%b\n' 'db\t5432/tcp' 'local\t127.0.0.1:3000->3000/tcp' > "$SANDBOX/docker-ps"
assert_read_only 0 diag status_docker_ports
assert_contains "$RUN_OUTPUT" "ok         No container ports published on every address"
# A failed listing isn't taken for no ports
echo 1 > "$SANDBOX/docker-ps.status"
echo 'Error response from daemon: something broke' > "$SANDBOX/docker-ps"
assert_read_only 3 diag status_docker_ports
assert_contains "$RUN_OUTPUT" "unknown    Container ports published on every address, which ufw doesn't filter: couldn't list the containers"
rm "$SANDBOX/docker-ps" "$SANDBOX/docker-ps.status"
# Daemon down: no moby shim means no containers; with one, live-restore kept them running
rm "$UNITS/docker.service.active"
stub pgrep '[ "$1" == -f ] && grep -qE -- "$2" "$SANDBOX/shims" 2> /dev/null'
# k3s's containerd shim isn't Docker's
echo "/usr/bin/containerd-shim-runc-v2 -namespace k8s.io -id abc -address /run/k3s/containerd/containerd.sock" > "$SANDBOX/shims"
assert_read_only 0 diag status_docker_ports
assert_contains "$RUN_OUTPUT" "ok         No container ports published on every address"
assert_file_not_contains "$STUB_LOG" "docker ps"
echo "/usr/bin/containerd-shim-runc-v2 -namespace moby -id 032f -address /run/containerd/containerd.sock" >> "$SANDBOX/shims"
assert_read_only 3 diag status_docker_ports
assert_contains "$RUN_OUTPUT" "unknown    Container ports published on every address, which ufw doesn't filter: containers are running while the Docker daemon is down"
assert_file_not_contains "$STUB_LOG" "docker ps"
touch "$UNITS/docker.service.active"
rm "$SANDBOX/shims"
stub pgrep 'exit 1'

# --- daemon.json: your settings kept, and the old file back when Docker rejects the new one ---
docker_set_up
stub_sudo_exec
stub systemctl
settings="$(jq -c "$DOCKER_DAEMON_SETTINGS" <<< '{}')"
sorted() {
    jq -S -c . "${1:-$DOCKER_DAEMON_CONFIG}"
}
files_beside() {
    /bin/ls -A "$(dirname "$DOCKER_DAEMON_CONFIG")"
}

# Your settings stay, in your file's mode, but not a bind address that publishes on every address
echo '{"dns": ["1.1.1.1"], "log-driver": "json-file", "ip": "0.0.0.0", "default-address-pools": [{"base":"172.17.0.0/16","size":16}]}' > "$DOCKER_DAEMON_CONFIG"
chmod 640 "$DOCKER_DAEMON_CONFIG"
assert_exit 1 daemon_configured
assert_exit 0 configure_daemon
assert_eq "$(jq -S -c '. + {"dns": ["1.1.1.1"]}' <<< "$settings")" "$(sorted)" "a merged daemon.json"
assert_eq 640 "$(file_mode "$DOCKER_DAEMON_CONFIG")" "mode of a merged daemon.json"
# Containers start in the capped slice, or they escape the cap without a sign
assert_eq docker.slice "$(jq -r '.["cgroup-parent"]' "$DOCKER_DAEMON_CONFIG")" "the slice new containers start in"

# Driver-specific log-opts don't survive the switch to local
printf '%s\n' '{"log-driver":"syslog","log-opts":{"syslog-address":"udp://127.0.0.1:514","max-size":"10m"},"dns":["1.1.1.1"]}' > "$DOCKER_DAEMON_CONFIG"
assert_exit 0 configure_daemon
assert_eq null "$(jq -r '.["log-opts"]["syslog-address"]' "$DOCKER_DAEMON_CONFIG")" "incompatible option removed"
assert_eq 10m "$(jq -r '.["log-opts"]["max-size"]' "$DOCKER_DAEMON_CONFIG")" "compatible limit kept"
assert_file_contains "$STUB_LOG" 'dockerd --validate --config-file'
assert_eq daemon.json "$(files_beside)" "files beside daemon.json after a change"

printf '{"log-driver":"json-file","unknown-option":true}\n' > "$DOCKER_DAEMON_CONFIG"
snapshot "$DOCKER_DAEMON_CONFIG"
stub dockerd 'exit 1'
assert_exit 1 configure_daemon
assert_unchanged "$DOCKER_DAEMON_CONFIG" "after a failed validation"
assert_file_not_contains "$STUB_LOG" 'try-restart'
stub dockerd

printf '{"log-driver":"json-file"}\n' > "$DOCKER_DAEMON_CONFIG"
snapshot "$DOCKER_DAEMON_CONFIG"
stub systemctl '[ "$1" != try-restart ] || exit 1'
assert_exit 1 configure_daemon
assert_unchanged "$DOCKER_DAEMON_CONFIG" "after a failed restart"
assert_eq daemon.json "$(files_beside)" "files beside daemon.json after a failed restart"
# Putting it back fails too: the old content is printed, to restore by hand
wrap_fn write_root_file 'return 1'
assert_exit 1 configure_daemon
assert_contains "$RUN_OUTPUT" "putting the previous configuration back failed too"
assert_contains "$RUN_OUTPUT" '{"log-driver":"json-file"}'
restore_fn write_root_file
stub systemctl

# A file that isn't one JSON object is left alone
echo '{"dns": [' > "$DOCKER_DAEMON_CONFIG"
assert_exit 1 configure_daemon
assert_eq '{"dns": [' "$(cat "$DOCKER_DAEMON_CONFIG")" "invalid daemon.json"
assert_file_not_contains "$STUB_LOG" "systemctl"
{ echo '{"debug": true}'; echo "$settings"; } > "$DOCKER_DAEMON_CONFIG"
snapshot "$DOCKER_DAEMON_CONFIG"
assert_exit 1 daemon_configured
assert_exit 1 configure_daemon
assert_unchanged "$DOCKER_DAEMON_CONFIG" "with two JSON values"
assert_file_not_contains "$STUB_LOG" "dockerd"
test_done
