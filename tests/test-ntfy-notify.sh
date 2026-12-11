#!/bin/bash
# shellcheck disable=SC2329 # the script calls the functions this test replaces

# The ntfy notifier. notify.sh shows each message once, whatever a reconnect replays, keeping the
# newest message time and at most 1000 IDs. It never runs a message's text, makes a sequence ID safe
# as a file name, offers only web links and the actions ntfy/actions.sh lists, and drops a replaced
# message's click. clicks.sh does only what notify.sh saved for a click, and run-action.sh runs an
# action only after Enter. subscribe.sh waits for its config and resumes from the newest time. just
# ntfy-device (ntfy/setup-device.sh) saves the Mac's token at mode 600 only once the server accepts
# it, never as an argument, and asks which server when two share a name.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

command -v jq &>/dev/null || skip "jq isn't installed"

# Copied with open-in beside it, as the ntfy step installs them
NOTIFIER="$SANDBOX/notifier"
mkdir -p "$NOTIFIER"
cp "$REPO_DIR/ntfy/notify.sh" "$REPO_DIR/ntfy/actions.sh" "$REPO_DIR/ntfy/run-action.sh" "$NOTIFIER/"
stub_at "$NOTIFIER/open-in"
NOTIFY="$NOTIFIER/notify.sh"
RUN_ACTION="$NOTIFIER/run-action.sh"
SUBSCRIBE="$REPO_DIR/ntfy/subscribe.sh"
STATE="$HOME/.local/state/dotfiles/ntfy"

# TOPIC, TAGS, and RAW, the message's JSON, default to an alert without links or actions
TOPIC=alerts
TAGS=""
RAW=""
notify() {
    assert_exit "$1" env NTFY_ID="$2" NTFY_TIME="${3:-100}" NTFY_TOPIC="$TOPIC" NTFY_TITLE="${4-Disk}" \
        NTFY_MESSAGE="${5-sda is failing}" NTFY_PRIORITY="${6:-3}" NTFY_TAGS="$TAGS" NTFY_RAW="$RAW" \
        "$BASH" "$NOTIFY"
}

opened() {
    grep -qxF "xdg-open $1" "$STUB_LOG"
}

# The tab open-in opens runs run-action.sh with the action's name, and nothing from the message
ran_action() {
    grep -qxF "open-in run /bin/bash '$NOTIFIER/run-action.sh' $1" "$STUB_LOG"
}

# --- notify.sh on Linux: GNOME's org.gtk.Notifications through busctl ---
stub_uname Linux
stub busctl '[ ! -e "$SANDBOX/busctl-fails" ] || exit 1'
stub notify-send '[ ! -e "$SANDBOX/notify-fails" ] || exit 1'
ADD="busctl --user call org.gtk.Notifications /org/gtk/Notifications org.gtk.Notifications AddNotification ssa{sv} dotfiles.ntfy"
notify 0 id1 100
assert_file_contains "$STUB_LOG" "$ADD alerts-id1 4 title s Disk body s sda is failing priority s normal default-action s default"
# A reconnect replays the cache; a message already shown isn't shown again
notify 0 id1 100
assert_file_not_contains "$STUB_LOG" "busctl"
notify 0 id2 200
notify 0 id3 150
assert_eq 200 "$(cat "$STATE/last-time")" "the newest message time, after an older message"
# What a message holds is shown, never run
notify 0 id4 300 '$(touch "$SANDBOX/ran-title")' '`touch "$SANDBOX/ran-message"`'
[ ! -e "$SANDBOX/ran-title" ] && [ ! -e "$SANDBOX/ran-message" ] || fail "a message's text was run"
assert_file_contains "$STUB_LOG" 'title s $(touch "$SANDBOX/ran-title") body s `touch "$SANDBOX/ran-message"`'
# A failed notification still counts as seen, so a replay doesn't retry it forever
touch "$SANDBOX/busctl-fails" "$SANDBOX/notify-fails"
notify 1 id7 402
notify 0 id7 402
assert_file_not_contains "$STUB_LOG" "notify-send"
rm "$SANDBOX/notify-fails" "$SANDBOX/busctl-fails"
# At most 1000 IDs, the newest last
seq 1 1005 | sed 's/^/old/' > "$STATE/seen"
notify 0 id8 500
assert_eq 1000 "$(wc -l < "$STATE/seen" | tr -d ' ')" "the seen list's length"
assert_eq id8 "$(tail -n 1 "$STATE/seen")" "the newest seen ID"

# A message with a sequence ID replaces the notification of the last one with it, in its topic. One
# with characters a file name or notification ID can't hold is made safe.
RAW='{"sequence_id":"ups-power"}'
notify 0 seq1 510
assert_file_contains "$STUB_LOG" "$ADD alerts-ups-power 4 "
RAW='{"sequence_id":"../a b"}'
notify 0 seq2 511
assert_file_contains "$STUB_LOG" "$ADD alerts-___a_b 4 "
RAW='{"sequence_id":""}'
notify 0 seq3 512
assert_file_contains "$STUB_LOG" "$ADD alerts-seq3 4 "
RAW=""

# A click opens the Click link. View actions with web URLs become buttons, numbered for clicks.sh;
# http actions, which only the Android app runs, and other schemes don't. What a click does goes
# in a file for clicks.sh.
TOPIC=agenda
RAW='{"click":"https://garvitpahal.com/x/agenda/standup","actions":[
    {"action":"view","label":"Notes","url":"https://notes.example.com/1"},
    {"action":"http","label":"Done","url":"https://garvitpahal.com/x/agenda/done"},
    {"action":"view","label":"Passwords","url":"file:///etc/passwd"},
    {"action":"view","label":"Call","url":"https://meet.example.com/2"}]}'
notify 0 link1 700 Standup "In 10 minutes"
assert_file_contains "$STUB_LOG" "$ADD agenda-link1 5 title s Standup body s In 10 minutes priority s normal default-action s default buttons aa{sv} 2 2 label s Notes action s view0 2 label s Call action s view1"
assert_eq "link https://garvitpahal.com/x/agenda/standup
view https://notes.example.com/1
view https://meet.example.com/2" "$(cat "$STATE/clicks/agenda-link1")" "what a click does"
# A Click link that isn't on the web is ignored, so an agenda message opens the agenda
RAW='{"click":"file:///etc/passwd"}'
notify 0 link3 702
assert_eq "link https://garvitpahal.com/x/agenda" "$(cat "$STATE/clicks/agenda-link3")" "what a click on an agenda message does"
# An alert without a web link or action has nothing to click, and replacing one that had clears it
TOPIC=alerts
RAW='{"click":"https://example.com/disk","sequence_id":"disk"}'
notify 0 link4 703
[ -f "$STATE/clicks/alerts-disk" ] || fail "no click file for a message with a link"
RAW='{"sequence_id":"disk"}'
notify 0 link5 704
[ ! -e "$STATE/clicks/alerts-disk" ] || fail "a replacing message without links left the old one's click"
RAW=""

# An action tag gets a button with the action's label, and a click without a link runs it
TAGS="warning,action:linux-disk"
notify 0 act1 800
assert_file_contains "$STUB_LOG" "$ADD alerts-act1 5 title s Disk body s sda is failing priority s normal default-action s default buttons aa{sv} 1 2 label s Show disk health action s action"
assert_eq "action linux-disk" "$(cat "$STATE/clicks/alerts-act1")" "what a click on an alert does"
# Names the list doesn't have, or that aren't only letters, digits, and dashes, aren't offered
for tag in 'action:mac-status' 'action:linux-rm' 'action:linux-disk;touch x' 'action:linux--disk' 'action:-x' 'action:'; do
    TAGS="warning,$tag"
    notify 0 "bad-${#tag}" 805
    assert_file_contains "$STUB_LOG" "$ADD alerts-bad-${#tag} 4 "
    [ ! -e "$STATE/clicks/alerts-bad-${#tag}" ] || fail "$tag was offered"
done
TAGS=""

# --- clicks.sh: acts on GNOME's ActionInvoked for notify.sh's notifications ---
cp "$REPO_DIR/ntfy/clicks.sh" "$NOTIFIER/"
CLICKS="$NOTIFIER/clicks.sh"
stub gdbus 'cat "$SANDBOX/signals"'
stub xdg-open
signal() {
    printf "/org/gtk/Notifications: org.gtk.Notifications.ActionInvoked ('%s', '%s', '%s', @av [], {'activation-token': <'x'>})\n" \
        "${3:-dotfiles.ntfy}" "$1" "$2" > "$SANDBOX/signals"
    # It exits when gdbus monitor does, for the unit to restart it
    assert_exit 1 "$BASH" "$CLICKS"
}
# A button opens its view action's URL, and a click without a link runs the action
signal agenda-link1 view1
wait_for opened https://meet.example.com/2 || fail "a button didn't open its view action's URL"
signal alerts-act1 default
wait_for ran_action linux-disk || fail "a click didn't run the action"
# Nothing else runs: another app's notification, an ID that isn't one notify.sh makes, a button past
# the last, an action the list doesn't have, or a notification without a file
echo "action linux-rm" > "$STATE/clicks/alerts-bad"
for click in "alerts-act1 default org.example.Other" "../alerts-act1 default" "agenda-link1 view5" \
    "alerts-bad action" "alerts-none default"; do
    # shellcheck disable=SC2086 # the ID, the choice, and the app
    signal $click
    sleep 0.3
    if grep -qE '^(xdg-open|open-in)' "$STUB_LOG"; then
        fail "a click on $click opened something"
    fi
done

# --- run-action.sh: shows the command, and runs it only after Enter ---
stub fakesh
export SHELL="$STUB_DIR/fakesh"
assert_exit 1 "$BASH" "$RUN_ACTION" linux-disk < /dev/null
assert_file_not_contains "$STUB_LOG" "fakesh"
assert_exit 0 "$BASH" "$RUN_ACTION" linux-disk <<< ""
assert_file_contains "$STUB_LOG" "fakesh -c journalctl -t smartd -n 30 --no-pager;"
for action in mac-status 'linux-disk; touch x' nope ''; do
    assert_exit 1 "$BASH" "$RUN_ACTION" "$action" <<< ""
    assert_file_not_contains "$STUB_LOG" "fakesh"
done
unset SHELL

# --- subscribe.sh ---
stub ntfy
rm -f "$STATE/last-time"
CONFIG="$HOME/.config/ntfy/client.yml"
# It waits for just ntfy-user's config rather than exit, which the unit would restart in a loop
stub sleep "mkdir -p '$(dirname "$CONFIG")' && touch '$CONFIG'"
assert_exit 0 "$BASH" "$SUBSCRIBE"
assert_file_contains "$STUB_LOG" "sleep 60"
assert_file_contains "$STUB_LOG" "ntfy subscribe --config $CONFIG --from-config --since 10m"
echo 1000 > "$STATE/last-time"
assert_exit 0 "$BASH" "$SUBSCRIBE"
assert_file_contains "$STUB_LOG" "ntfy subscribe --config $CONFIG --from-config --since 999"

# --- setup-device.sh ---
load_script ntfy/setup-device.sh
as_os macos
TOKEN=tk_0123456789abcdefghijklmnopqrs
CLIENT="$HOME/Library/Application Support/ntfy/client.yml"
echo '{"Peer": {"a": {"HostName": "desktop", "DNSName": "desktop.example.ts.net."}, "b": {"HostName": "laptop", "DNSName": "laptop.example.ts.net."}}}' \
    > "$SANDBOX/ts.json"
stub tailscale '[ "$*" != "status --json" ] || cat "$SANDBOX/ts.json"'
echo 401 > "$SANDBOX/http-status"
stub curl 'sed "s/^/curl config: /" >> "$STUB_LOG"; cat "$SANDBOX/http-status"'
stub launchctl

assert_exit 1 main <<< "$TOKEN"
assert_contains "$RUN_OUTPUT" "answered 401"
[ ! -e "$CLIENT" ] || fail "a token the server rejects was saved"
echo 200 > "$SANDBOX/http-status"
assert_exit 0 main <<< "  $TOKEN "
assert_file_contains "$STUB_LOG" 'curl config: url = "https://desktop.example.ts.net:8443/v1/account"'
assert_eq 600 "$(file_mode "$CLIENT")" "the client config's mode"
assert_file_contains "$CLIENT" "default-host: https://desktop.example.ts.net:8443"
assert_file_contains "$CLIENT" "default-token: $TOKEN"
if grep -q "$TOKEN" < <(grep -v '^curl config: ' "$STUB_LOG"); then
    fail "the token was an argument"
fi
# Two machines named desktop: it asks for the full name rather than send the token to either
echo '{"Peer": {"a": {"HostName": "desktop", "DNSName": "desktop.one.ts.net."}, "b": {"HostName": "Desktop", "DNSName": "desktop.two.ts.net."}}}' \
    > "$SANDBOX/ts.json"
assert_exit 1 main <<< "$TOKEN"
assert_contains "$RUN_OUTPUT" "just ntfy-device desktop.<tailnet>.ts.net"
assert_file_not_contains "$STUB_LOG" "curl"
assert_exit 0 main desktop.two.ts.net <<< "$TOKEN"
assert_file_contains "$CLIENT" "default-host: https://desktop.two.ts.net:8443"

test_done
