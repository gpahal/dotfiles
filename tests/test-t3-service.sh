#!/bin/bash
# shellcheck disable=SC2329

# The t3-code step's t3code.service on Ubuntu. Another server on its data, by hand, over SSH, or
# the desktop app's, holds back the settings and the service, and so does a drop-in that can't be
# written, without which it would serve on every interface. A listener beyond loopback fails the
# step and shows in status. When it resets the start limit, restarts a launcher with no server, or
# asks to restart for new settings and drop-in, and what it does after a no or a failed stop.
# Status's crash-loop check, its reading of t3's output, and its t3 calls ending with it. Memory
# protection runs t3 service protect only after a yes, and fails the step when it doesn't take.

REAL_SLEEP="$(command -v sleep)"
# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

load_script ai_tools/t3-code/install.sh
as_os ubuntu
# Ubuntu Server, with no desktop app; the desktop cases turn GNOME on, and
# test-t3-desktop-ubuntu.sh covers the app's own setup
replace_fn has_gnome_desktop 'false'
answer no
# No docker group, so the service's groups aren't checked
stub getent 'exit 2'

MANUAL_SERVER="304|t3|t3 serve"
MANUAL_MESSAGE="PID 304, a t3 serve started by hand"

# start-limit-hit refuses a start until reset-failed; idle (no server) clears on a start. A drop-in
# that differs from the one loaded at the last daemon-reload needs a reload.
STATE="$SANDBOX/state"
SYSTEMCTL_STUB='
state="$SANDBOX/state"
drop_in="$HOME/.config/systemd/user/t3code.service.d/dotfiles.conf"
[ ! -e "$state/loaded-drop-in" ] || cmp -s "$state/loaded-drop-in" "$drop_in" || touch "$state/reload-needed"
case "$*" in
    "--user is-failed --quiet t3code.service") [ -e "$state/start-limit-hit" ]; exit ;;
    "--user reset-failed t3code.service") rm -f "$state/start-limit-hit" ;;
    "--user start t3code.service" | "--user restart t3code.service")
        [ ! -e "$state/start-limit-hit" ] || exit 1
        rm -f "$state/stale-env" "$state/idle"
        ;;
    "--user daemon-reload") cp "$drop_in" "$state/loaded-drop-in" 2> /dev/null || true ;;
    "--user show -p Environment --value t3code.service")
        sed -n "s/^Environment=//p" "$state/loaded-drop-in" 2> /dev/null | tr "\n" " "
        exit 0
        ;;
    "--user show -p MainPID --value t3code.service")
        if [ -f "$state/user-t3code.service.active" ]; then echo 4242; else echo 0; fi
        exit 0
        ;;
esac'
stub_systemctl_units "$STATE" "$SYSTEMCTL_STUB"
# Each line of $SANDBOX/procs is "<pid>|<name>|<command line>".
stub pgrep '
procs="$SANDBOX/procs"
pattern="${*: -1}" field=3 list=false found=1
for arg in "$@"; do
    case "$arg" in -x) field=2 ;; -a) list=true ;; esac
done
[ -f "$procs" ] || exit 1
while IFS="|" read -r pid name cmd; do
    if [ "$field" = 2 ]; then value="$name"; else value="$cmd"; fi
    if { [ "$field" = 2 ] && [ "$value" = "$pattern" ]; } ||
        { [ "$field" = 3 ] && printf "%s\n" "$value" | grep -qE -- "$pattern"; }; then
        if "$list"; then echo "$pid $cmd"; else echo "$pid"; fi
        found=0
    fi
done < "$procs"
exit "$found"'
stub sleep
# The service's main process has run 100 s, or 1 s with $STATE/young
stub ps 'if [ -e "$SANDBOX/state/young" ]; then echo "      1"; else echo "    100"; fi'
stub ss '
state="$SANDBOX/state"
[ ! -f "$state/user-t3code.service.active" ] || echo "LISTEN 0      511        127.0.0.1:3773      0.0.0.0:*"
[ ! -f "$state/listeners" ] || cat "$state/listeners"'
# A t3 CLI in ~/.local/bin, where the t3 installer puts it. Its service is protected unless
# $SANDBOX/unprotected exists, which service protect removes unless $SANDBOX/protect-fails exists.
stub_at "$HOME/.local/bin/t3" 'case "$*" in
    "service install")
        state="$SANDBOX/state"
        mkdir -p "$HOME/.config/systemd/user"
        touch "$HOME/.config/systemd/user/t3code.service" "$state/user-t3code.service.active" "$state/user-t3code.service.enabled"
        ;;
    "service status")
        if [ -e "$SANDBOX/unprotected" ]; then echo "  Memory protection: off, user.slice grants none. Run \`t3 service protect\`."
        else echo "  Memory protection: on (t3 service protect)"; fi
        ;;
    "service protect --yes") [ -e "$SANDBOX/protect-fails" ] || rm -f "$SANDBOX/unprotected" ;;
esac'

replace_fn t3_code_in_service_cgroup 'false'
# Linger on
LINGER_DIR="$SANDBOX/systemd-linger"
mkdir -p "$LINGER_DIR"
touch "$LINGER_DIR/$(id -un)"
replace_fn t3_code_launcher_has_server '[ ! -e "$STATE/idle" ]'
# With stale-env, the running server lacks the drop-in's environment
replace_fn t3_code_process_environ '
if [ -e "$STATE/stale-env" ]; then
    echo T3CODE_TELEMETRY_ENABLED=true
    return
fi
echo T3CODE_TELEMETRY_ENABLED=false
echo T3CODE_PORT=3773
echo T3CODE_HOST=127.0.0.1'

different_drop_in() {
    echo "# different" > "$T3_CODE_SERVICE_DROP_IN"
    cp "$T3_CODE_SERVICE_DROP_IN" "$STATE/loaded-drop-in"
}

reset() {
    rm -f "$SANDBOX/procs" "${STATE:?}"/* "$T3_CODE_SETTINGS" "$T3_CODE_SERVICE_UNIT"
    rm -rf "$T3_CODE_SERVICE_UNIT.d"
    : > "$STUB_LOG"
}

installed_unit() {
    mkdir -p "$(dirname "$T3_CODE_SERVICE_DROP_IN")"
    touch "$T3_CODE_SERVICE_UNIT"
    cp "$REPO_DIR/ai_tools/t3-code/dotfiles.conf" "$T3_CODE_SERVICE_DROP_IN"
    cp "$T3_CODE_SERVICE_DROP_IN" "$STATE/loaded-drop-in"
    json_merge "$T3_CODE_SETTINGS" "$(t3_code_server_filter)" > /dev/null
    : > "$STUB_LOG"
}

running_service() {
    touch "$STATE/user-t3code.service.active" "$STATE/user-t3code.service.enabled"
}

# systemctl's <verb> fails; `stub_systemctl_units "$STATE" "$SYSTEMCTL_STUB"` puts it back
systemctl_fails() {
    stub_systemctl_units "$STATE" "[ \"\$2\" != $1 ] || exit 1
$SYSTEMCTL_STUB"
}

# A t3 serve started by hand: nothing changes or starts, the new drop-in included
reset
installed_unit
different_drop_in
echo "$MANUAL_SERVER" > "$SANDBOX/procs"
assert_exit 0 configure_t3_code_ubuntu
assert_contains "$RUN_OUTPUT" "$MANUAL_MESSAGE"
assert_file_not_contains "$STUB_LOG" "systemctl --user start"
t3_code_drop_in_current && fail "the drop-in was written while another server ran"
assert_file_not_contains "$STUB_LOG" "systemctl --user daemon-reload"

# Which processes are other servers: over SSH, by hand, not the service's own, and not other serves
reset
printf '%s\n' "302|t3|$HOME/.t3/runtime/versions/0.0.45/t3 serve --host 127.0.0.1 --port 3774 --base-dir $HOME/.t3" \
    "304|t3|$HOME/.local/bin/t3 serve --port 3780" \
    "305|t3|$HOME/.t3/runtime/versions/0.0.45/t3 serve" \
    "306|vim|vim notes.txt" \
    "307|python3|python3 manage.py serve --port 8000" > "$SANDBOX/procs"
replace_fn t3_code_in_service_cgroup '[ "$1" == 305 ]'
assert_eq "302 ssh
304 manual" "$(t3_code_other_servers | cut -d' ' -f1-2)" "the other servers"
replace_fn t3_code_in_service_cgroup 'false'

# systemd refuses a start for 5 minutes after the start limit, so reset it first
reset
installed_unit
touch "$STATE/user-t3code.service.enabled" "$STATE/start-limit-hit"
assert_exit 0 configure_t3_code_ubuntu
assert_file_contains "$STUB_LOG" "systemctl --user reset-failed t3code.service"
[ -f "$STATE/user-t3code.service.active" ] || fail "the service wasn't started after hitting its start limit"

# A launcher that runs no server is restarted without asking
reset
installed_unit
running_service
touch "$STATE/idle"
assert_exit 0 configure_t3_code_ubuntu
assert_file_contains "$STUB_LOG" "systemctl --user restart t3code.service"
[ ! -e "$STATE/idle" ] || fail "the idle service wasn't restarted"

# A launcher briefly without a server, as during an update, isn't restarted
reset
installed_unit
running_service
# The first check finds no server, the next finds one
replace_fn t3_code_launcher_has_server '[ ! -e "$STATE/idle" ] || { rm "$STATE/idle"; return 1; }'
touch "$STATE/idle"
assert_exit 0 configure_t3_code_ubuntu
assert_file_not_contains "$STUB_LOG" "systemctl --user restart"
replace_fn t3_code_launcher_has_server '[ ! -e "$STATE/idle" ]'

# The running server writes settings.json too, so a failed stop leaves the settings unchanged
reset
installed_unit
echo '{}' > "$T3_CODE_SETTINGS"
running_service
answer yes
systemctl_fails stop
assert_exit 1 configure_t3_code_ubuntu
assert_eq '{}' "$(cat "$T3_CODE_SETTINGS")" "settings after a failed stop"
stub_systemctl_units "$STATE" "$SYSTEMCTL_STUB"
answer no

# Declined: the drop-in is still written and loaded for the next restart; settings stay, and the
# next run asks again until a yes restarts the service
reset
installed_unit
different_drop_in
echo '{}' > "$T3_CODE_SETTINGS"
touch "$STATE/stale-env"
running_service
assert_exit 0 configure_t3_code_ubuntu
t3_code_drop_in_current || fail "the drop-in wasn't written after a declined restart"
assert_eq "systemctl --user daemon-reload" "$(grep -E 'systemctl --user (stop|start|restart|daemon-reload)' "$STUB_LOG")" "systemctl after a declined restart"
assert_eq '{}' "$(cat "$T3_CODE_SETTINGS")" "settings after a declined restart"
assert_exit 0 configure_t3_code_ubuntu
assert_eq 1 "$(grep -c 'Restart the T3 Code service' <<< "$RUN_OUTPUT")" "restart questions on the next run"
assert_file_not_contains "$STUB_LOG" "systemctl --user daemon-reload"
answer yes
assert_exit 0 configure_t3_code_ubuntu
assert_eq "systemctl --user stop t3code.service
systemctl --user start t3code.service" "$(grep -E 'systemctl --user (stop|start|restart|daemon-reload)' "$STUB_LOG")" "the restart"
assert_file_contains "$T3_CODE_SETTINGS" "claude-opus-5-5"
answer no

# t3 service protect asks for sudo, so it runs only after a yes, and fails the step when
# protection doesn't take
reset
installed_unit
running_service
touch "$SANDBOX/unprotected"
assert_exit 0 configure_t3_code_ubuntu
assert_file_not_contains "$STUB_LOG" "t3 service protect"
answer yes
touch "$SANDBOX/protect-fails"
assert_exit 1 configure_t3_code_ubuntu
assert_contains "$RUN_OUTPUT" "t3 service status doesn't show memory protection on"
rm "$SANDBOX/protect-fails"
assert_exit 0 configure_t3_code_ubuntu
assert_file_contains "$STUB_LOG" "t3 service protect --yes"
answer no

# Every listener on the port must be loopback, and an ss failure fails the step
reset
installed_unit
running_service
printf '%s\n' "LISTEN 0 511 [::1]:3773 [::]:*" "LISTEN 0 511 127.0.0.1%lo:3773 0.0.0.0:*" > "$STATE/listeners"
run status
assert_contains "$RUN_OUTPUT" "ok         Port 3773 open only on loopback"
assert_exit 0 configure_t3_code_ubuntu
printf '%s\n' "LISTEN 0 511 0.0.0.0:3773 0.0.0.0:*" "LISTEN 0 511 [::]:3773 [::]:*" >> "$STATE/listeners"
run main --status
assert_eq 3 "$RUN_STATUS" "status's exit with the port open beyond loopback"
assert_contains "$RUN_OUTPUT" "missing    Port 3773 open only on loopback: also on 0.0.0.0:3773, [::]:3773, which the tailnet can reach"
assert_exit 1 configure_t3_code_ubuntu
stub ss 'exit 1'
assert_exit 1 configure_t3_code_ubuntu
rm "$STATE/listeners"
stub ss '[ ! -f "$SANDBOX/state/user-t3code.service.active" ] || echo "LISTEN 0 511 127.0.0.1:3773 0.0.0.0:*"'

# On Ubuntu Desktop, the app's own server runs its Electron binary on app.asar's server entry. While
# it may hold the data, a full apply leaves the server settings and the service pending.
desktop_app() {
    local backend="/opt/T3 Code (Beta)/t3code --require /opt/T3 Code (Beta)/resources/app.asar/apps/desktop/dist-electron/compileCache.cjs /opt/T3 Code (Beta)/resources/app.asar/apps/server/dist/bin.mjs --bootstrap-fd 3"
    replace_fn has_gnome_desktop 'true'
    replace_fn apt_installed '[ "$1" == t3code ]'
    replace_fn running_inside 'false'
    echo localEnvironmentEnabled > "$SANDBOX/t3-app.asar"
    replace_fn deb_bundle '[ "$1" == t3code ] && echo "$SANDBOX/t3-app.asar"'

    printf '%s\n' "400|t3code|/opt/T3 Code (Beta)/t3code" "401|t3code|$backend" > "$SANDBOX/procs"
    assert_eq "401 desktop" "$(t3_code_other_servers | cut -d' ' -f1-2)" "the desktop app's server"

    # Its server may not have started yet
    echo "400|t3code|/opt/T3 Code (Beta)/t3code" > "$SANDBOX/procs"
    run apply
    assert_eq 0 "$RUN_STATUS" "apply while the desktop app runs without its settings"
    [ ! -e "$T3_CODE_SETTINGS" ] || fail "server settings were written while the desktop app ran"
    assert_file_not_contains "$STUB_LOG" "t3 service install"
    assert_file_not_contains "$STUB_LOG" "systemctl --user start"
    rm -rf "$SANDBOX/procs" "$HOME/.t3/userdata" "$HOME/.config/environment.d"
}
reset
subtest desktop_app

# Without the drop-in the service would serve on every interface, so none is installed
reset
mkdir -p "$(dirname "$T3_CODE_SERVICE_UNIT")"
touch "$T3_CODE_SERVICE_UNIT.d"
assert_exit 1 configure_t3_code_ubuntu
assert_file_not_contains "$STUB_LOG" "t3 service install"

# A main process under 2 s old may be crash-looping
reset
mkdir -p "$(dirname "$T3_CODE_SERVICE_UNIT")"
touch "$T3_CODE_SERVICE_UNIT"
running_service
touch "$STATE/young"
run status
assert_contains "$RUN_OUTPUT" "missing    T3 Code service running; check ~/.t3/userdata/logs/boot-service.log"

# Status runs t3 browser setup and t3 connect status while it checks the rest, and reads them as
# it would run inline: the browser's report with its stderr, and connect's JSON without
T3_STUB="$(cat "$HOME/.local/bin/t3")"
reset
installed_unit
running_service
stub_at "$HOME/.local/bin/t3" 'case "$*" in
    "browser setup") echo "Chrome sandbox: needs root" >&2 ;;
    "connect status --json") echo "a warning" >&2; echo '\''{"linked": true, "publishAgentActivity": true}'\'' ;;
esac'
temp_before="$(ls -A "$TMPDIR")"
run status
assert_contains "$RUN_OUTPUT" "missing    T3 Code's browser can run in Chrome's sandbox: run sudo ~/.local/bin/t3 browser setup"
assert_contains "$RUN_OUTPUT" "ok         T3 Connect linked and publishing agent activity"
assert_eq "$temp_before" "$(ls -A "$TMPDIR")" "temp files left by status's t3 calls"

# Stopping status stops its t3 calls and removes their files
stub sleep "exec $(printf '%q' "$REAL_SLEEP") \"\$@\""
stub_at "$HOME/.local/bin/t3" '[ "$*" != "browser setup" ] || { echo "$$" > "$SANDBOX/t3-pid"; exec '"$(printf '%q' "$REAL_SLEEP")"' 30; }'
(status > /dev/null 2>&1) &
status_pid=$!
# ps is stubbed, but once status has gone, init reaps the call, so kill -0 stops finding it
call_gone() {
    ! kill -0 "$1" 2> /dev/null
}
if wait_for test -s "$SANDBOX/t3-pid"; then
    kill -TERM "$status_pid"
    wait "$status_pid" || true
    wait_for call_gone "$(cat "$SANDBOX/t3-pid")" || fail "t3 browser setup outlived status"
else
    fail "status didn't start t3 browser setup"
    wait "$status_pid" || true
fi
assert_eq "$temp_before" "$(ls -A "$TMPDIR")" "temp files left by an interrupted status"
kill "$(cat "$SANDBOX/t3-pid")" 2> /dev/null || true
stub sleep
printf '%s\n' "$T3_STUB" > "$HOME/.local/bin/t3"
test_done
