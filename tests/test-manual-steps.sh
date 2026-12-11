#!/bin/bash
# The checks run through replaced functions and stubs
# shellcheck disable=SC2329

# Which manual steps count as done: lib/manual.sh's list leaves out the steps done, a step without
# a check once all under it are, and a group with none left, and renumbers the rest. Every check
# steps.sh names exists. scripts/manual-steps-doc.sh --check fails while the README differs from
# steps.sh without writing it. The checks that parse another tool's output or files tell done from
# not done from can't tell, and the TCC query quotes its arguments.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

load_script manual-steps/install.sh

# expect <status> <check...>: runs the check in this shell, unlike assert_exit, so the test can read
# the MANUAL_DETAIL and state it sets
expect() {
    local want="$1" got=0
    shift
    MANUAL_DETAIL=""
    "$@" > "$SANDBOX/check-output" 2>&1 || got=$?
    assert_eq "$want" "$got" "'$*' exit status"
}

# check_of <id>: the result in $SANDBOX/state/<id>, a 0, 1, or 2 and then a detail
mkdir -p "$SANDBOX/state"
check_of() {
    local result detail=""
    read -r result detail < "$SANDBOX/state/$1" || return 2
    MANUAL_DETAIL="$detail"
    return "$result"
}
set_state() {
    echo "$2" > "$SANDBOX/state/$1"
}

fixture_steps() {
    manual_reset
    manual_group macos "**One**"
    manual_step macos a --check "check_of a" "Step A" <<< "A, first."
    manual_step macos b <<'MD'
B, with more:
1. inner one
2. inner two

After the list.
MD
    manual_group macos "**Two**"
    manual_step macos c --check "check_of c" "Step C" <<< "C."
    manual_step macos d <<< "**D.**"
    manual_step macos d1 --parent d --bullet --check "check_of d1" "Step D1" <<< "D1."
    manual_step macos d2 --parent d --bullet --optional --check "check_of d2" "Step D2" <<< "D2."
    manual_group macos "When:"
    manual_step macos e --bullet --elsewhere --check "check_of e" "Step E" <<< "E."
}

# A step done goes, the rest renumber, a step without a check goes once all under it have, and so
# does a group with no step left
fixture_steps
set_state a 0
set_state c 1
set_state d1 0
set_state d2 0
set_state e 2
manual_evaluate macos
assert_eq "**One**

1. B, with more:
   1. inner one
   2. inner two

   After the list.

**Two**

2. C.

When:

- E." "$(manual_markdown macos)" "the list with A and D done"
set_state c 0
manual_evaluate macos
assert_eq "**One**

1. B, with more:
   1. inner one
   2. inner two

   After the list.

When:

- E." "$(manual_markdown macos)" "the list with group Two done"
manual_result macos c || fail "manual_result for a step done"
assert_exit 2 manual_result macos b

# Each check the steps name is a function the step defines, in the one list and the AI tools' own
each_check_defined() {
    local i fn
    load_script manual-steps/install.sh
    manual_reset
    "$@"
    for ((i = 0; i < ${#MS_ID[@]}; i++)); do
        [ -n "${MS_CHECK[i]}" ] || continue
        fn="${MS_CHECK[i]%% *}"
        declare -F "$fn" > /dev/null || fail "$* names check $fn for ${MS_OS[i]} ${MS_ID[i]}, which isn't a function"
    done
}
each_check_defined manual_steps
each_check_defined ai_manual_steps

# manual-steps-doc writes the README's list from steps.sh, and --check fails while they differ
# without writing it
doc_sync() {
    local copy="$SANDBOX/repo"
    mkdir -p "$copy/manual-steps" "$copy/ai_tools/manual-steps"
    cp -R "$REPO_DIR/lib" "$REPO_DIR/scripts" "$REPO_DIR/README.md" "$copy/"
    cp "$REPO_DIR/manual-steps/steps.sh" "$copy/manual-steps/"
    cp "$REPO_DIR/ai_tools/manual-steps/steps.sh" "$REPO_DIR/ai_tools/README.md" "$copy/ai_tools/"
    mv "$copy/ai_tools/steps.sh" "$copy/ai_tools/manual-steps/"
    assert_exit 0 bash "$copy/scripts/manual-steps-doc.sh" --check
    sed 's/^Turn on FileVault\.$/Turn on FileVault now./' "$copy/manual-steps/steps.sh" > "$SANDBOX/steps.sh"
    mv "$SANDBOX/steps.sh" "$copy/manual-steps/steps.sh"
    snapshot "$copy/README.md"
    assert_exit 1 bash "$copy/scripts/manual-steps-doc.sh" --check
    assert_unchanged "$copy/README.md" "after --check"
    assert_exit 0 bash "$copy/scripts/manual-steps-doc.sh"
    assert_file_contains "$copy/README.md" "26. Turn on FileVault now."
    assert_exit 0 bash "$copy/scripts/manual-steps-doc.sh" --check
}
subtest doc_sync

# macOS's default browser: the http handler at an entry's own level, not in its nested dict
default_browser() {
    as_os macos
    mkdir -p "$(dirname "$LAUNCH_SERVICES_PREFS")"
    touch "$LAUNCH_SERVICES_PREFS"
    handlers() {
        printf '<array>\n\t<dict>\n\t\t<key>LSHandlerPreferredVersions</key>\n\t\t<dict>\n'
        printf '\t\t\t<key>LSHandlerRoleAll</key>\n\t\t\t<string>com.google.chrome</string>\n\t\t</dict>\n'
        printf '\t\t<key>LSHandlerRoleAll</key>\n\t\t<string>%s</string>\n' "$1"
        printf '\t\t<key>LSHandlerURLScheme</key>\n\t\t<string>http</string>\n\t</dict>\n</array>\n'
    }
    handlers com.apple.Safari > "$SANDBOX/handlers"
    stub plutil 'cat "$SANDBOX/handlers"'
    expect 1 chrome_default_browser
    handlers com.google.Chrome > "$SANDBOX/handlers"
    expect 0 chrome_default_browser
    stub plutil 'exit 1'
    expect 2 chrome_default_browser
}
subtest default_browser

# Login items: only your records count, and a helper counts for its app
login_items() {
    local uid
    uid="$(id -u)"
    as_os macos
    stub_sudo_cacheable
    cat > "$SANDBOX/btm" <<BTM
========================
 Records for UID -2 : FFFF
========================
 #1:
                 Name: Rectangle
          Disposition: [enabled, allowed, visible, notified] (0xb)
           Identifier: 2.com.knollsoft.Rectangle
========================
 Records for UID $uid : 1234
========================
 #1:
                 Name: Rectangle
          Disposition: [disabled, allowed, visible, notified] (0xa)
           Identifier: 2.com.knollsoft.Rectangle
                  URL: file:///Applications/Rectangle.app/
 #2:
                 Name: Amphetamine Launcher
          Disposition: [enabled, allowed, visible, notified] (0xb)
           Identifier: 4.com.if.Amphetamine-Launcher
    Parent Identifier: 2.com.if.Amphetamine
BTM
    stub sfltool '[ "$*" == dumpbtm ] && cat "$SANDBOX/btm"'
    cache_sudo no
    expect 2 login_item_state com.knollsoft.Rectangle /Applications/Rectangle.app
    cache_sudo yes
    login_item_state com.knollsoft.Rectangle /Applications/Rectangle.app
    assert_eq disabled "$LOGIN_ITEM_STATE" "Rectangle's login item"
    login_item_state com.if.Amphetamine /Applications/Amphetamine.app
    assert_eq enabled "$LOGIN_ITEM_STATE" "Amphetamine's login item, by its helper"
    login_item_state com.sindresorhus.Dato /Applications/Dato.app
    assert_eq none "$LOGIN_ITEM_STATE" "Dato's login item"
    echo "nothing" > "$SANDBOX/btm"
    expect 2 login_item_state com.if.Amphetamine /Applications/Amphetamine.app
}
subtest login_items

# Privacy settings: system-wide ones need root, and an unreadable database can't tell
privacy() {
    as_os macos
    stub_sudo_cacheable
    cache_sudo no
    # shellcheck disable=SC2034 # tcc_query reads it
    TCC_SYSTEM_DB="$SANDBOX/TCC.db"
    stub sqlite3 'case "$*" in
    *kTCCServiceAccessibility*org.hammerspoon.Hammerspoon*) echo 2 ;;
    *kTCCServiceAccessibility*) echo 0 ;;
    *kTCCServiceMicrophone*com.electron.wispr-flow*) [ -e "$SANDBOX/tcc-unreadable" ] && exit 1; echo 2 ;;
    *kTCCServiceMicrophone*) echo 0 ;;
    *kTCCServiceAppleEvents*) [ -e "$SANDBOX/tcc-unreadable" ] && exit 1; printf "%s\n" "com.mitchellh.ghostty|2" "com.apple.finder|0" ;;
esac'
    # Full Disk Access is whether the system database opens, since macOS 27 has no per-user one
    expect 1 terminal_has_full_disk_access
    echo x > "$TCC_SYSTEM_DB"
    expect 0 terminal_has_full_disk_access
    expect 2 tcc_allowed kTCCServiceAccessibility org.hammerspoon.Hammerspoon
    cache_sudo yes
    expect 0 tcc_allowed kTCCServiceAccessibility org.hammerspoon.Hammerspoon
    expect 1 tcc_allowed kTCCServiceAccessibility com.knollsoft.Rectangle
    expect 1 tcc_allowed kTCCServiceAccessibility "x'; DROP TABLE access; --"
    expect 1 tcc_automation_allowed org.hammerspoon.Hammerspoon "${OPEN_IN_TARGETS[@]}"
    assert_eq "com.apple.finder, com.apple.systemevents, com.google.Chrome" "$MANUAL_DETAIL" "the targets not allowed"
    expect 0 tcc_automation_allowed org.hammerspoon.Hammerspoon com.mitchellh.ghostty
    expect 0 tcc_user_allowed kTCCServiceMicrophone com.electron.wispr-flow
    expect 1 tcc_user_allowed kTCCServiceMicrophone com.knollsoft.Rectangle
    touch "$SANDBOX/tcc-unreadable"
    expect 2 tcc_user_allowed kTCCServiceMicrophone com.electron.wispr-flow
    expect 2 tcc_automation_allowed org.hammerspoon.Hammerspoon com.mitchellh.ghostty
}
subtest privacy

# Spotlight's privacy list holds each folder that exists, with or without the data volume's prefix
spotlight() {
    as_os macos
    stub_sudo_cacheable
    # shellcheck disable=SC2034 # spotlight_excluded reads it
    SPOTLIGHT_CONFIG="$SANDBOX/VolumeConfiguration.plist"
    cache_sudo yes
    mkdir -p "$HOME/Dev" "$HOME/go"
    echo "<array><string>/System/Volumes/Data$HOME/Dev</string></array>" > "$SANDBOX/exclusions"
    stub plutil 'cat "$SANDBOX/exclusions"'
    expect 1 spotlight_excluded
    echo "<array><string>/System/Volumes/Data$HOME/Dev</string><string>$HOME/go/</string></array>" > "$SANDBOX/exclusions"
    expect 0 spotlight_excluded
    cache_sudo no
    expect 2 spotlight_excluded
}
subtest spotlight

# Tailscale: key expiry shows in Self.KeyExpiry; the funnel attribute and HTTPS certificates show in
# Self.CapMap, and HTTPS needs MagicDNS's name
tailscale_checks() {
    as_os ubuntu
    stub tailscale 'case "$*" in
    "status --json") cat "$SANDBOX/ts.json" ;;
    "funnel status --json") cat "$SANDBOX/funnel.json" ;;
    *) exit 1 ;;
esac'
    echo '{"BackendState":"Running","Self":{"KeyExpiry":"2027-01-01T00:00:00Z","CapMap":{"funnel":null}}}' > "$SANDBOX/ts.json"
    echo '{}' > "$SANDBOX/funnel.json"
    expect 1 tailscale_key_never_expires
    expect 0 tailscale_funnel_attr_granted
    expect 1 magicdns_https_on
    echo '{"BackendState":"Running","Self":{"DNSName":"m.ts.net.","KeyExpiry":null,"CapMap":{"https":null}}}' > "$SANDBOX/ts.json"
    expect 0 tailscale_key_never_expires
    expect 1 tailscale_funnel_attr_granted
    expect 0 magicdns_https_on
    echo '{"BackendState":"NeedsLogin"}' > "$SANDBOX/ts.json"
    expect 2 tailscale_key_never_expires
    expect 2 tailscale_funnel_attr_granted
    expect 2 magicdns_https_on
    expect 1 tailscale_connected
}
subtest tailscale_checks

# SSH into the Mac: a public key in authorized_keys, not a comment or a private key
ssh_key_check() {
    local keys="$HOME/.ssh/authorized_keys" dir
    as_os macos
    expect 1 mac_ssh_key_authorized
    mkdir -p "$HOME/.ssh"
    dir="$(mktemp -d)"
    ssh-keygen -q -t ed25519 -N '' -f "$dir/key" < /dev/null
    printf '%s\n' "# the desktop" "" > "$keys"
    cat "$dir/key" >> "$keys"
    expect 1 mac_ssh_key_authorized
    cat "$dir/key.pub" >> "$keys"
    expect 0 mac_ssh_key_authorized
}
subtest ssh_key_check

# ntfy: a client config holding a token counts only at mode 600, and alerts only once they go to
# this machine's server rather than a public topic
ntfy_checks() {
    local client="$HOME/.config/ntfy/client.yml"
    # uname too, since the client checks load lib/common.sh again
    stub_uname Linux
    as_os ubuntu
    NTFY_URL_FILE="$SANDBOX/ntfy-url" NTFY_TOKEN_FILE="$SANDBOX/ntfy-token"
    expect 1 ntfy_user_done
    mkdir -p "$(dirname "$client")"
    printf '%s\n' "default-host: http://127.0.0.1:2586" "default-token: tk_0123456789abcdefghijklmnopqrs" > "$client"
    chmod 644 "$client"
    expect 1 ntfy_user_done
    chmod 600 "$client"
    expect 0 ntfy_user_done
    expect 1 phone_alerts_set
    echo "https://ntfy.sh/old-topic-0123456789" > "$NTFY_URL_FILE"
    echo tk_0123456789abcdefghijklmnopqrs > "$NTFY_TOKEN_FILE"
    expect 1 phone_alerts_set
    echo "http://127.0.0.1:2586/alerts" > "$NTFY_URL_FILE"
    expect 0 phone_alerts_set
    rm -f "$STUB_DIR/uname"
}
subtest ntfy_checks

# The display scale comes from Mutter's logical monitors
display_scale() {
    as_os ubuntu
    gdbus_state() {
        printf "(uint32 1, [(('DP-1', 'DEL', 'U2723QE', 'x'), [('3840x2160@60.000', 3840, 2160, 60.0, 2.0, [1.0, 2.0], {})], {})], "
        printf "[(0, 0, %s, uint32 0, true, [('DP-1', 'DEL', 'U2723QE', 'x')], @a{sv} {})], {})\n" "$1"
    }
    gdbus_state 1.5 > "$SANDBOX/gdbus"
    stub gdbus 'cat "$SANDBOX/gdbus"'
    expect 1 display_scale_167
    gdbus_state 1.6666666269302368 > "$SANDBOX/gdbus"
    expect 0 display_scale_167
    stub gdbus 'exit 1'
    expect 2 display_scale_167
}
subtest display_scale

# A desktop session after a reboot: GDM's automatic login in its daemon section, or Remote Login
desktop_session() {
    as_os ubuntu
    GDM_CONF="$SANDBOX/custom.conf"
    printf '%s\n' "[daemon]" "# AutomaticLoginEnable = true" "[security]" "AutomaticLoginEnable = true" > "$GDM_CONF"
    stub systemctl 'echo disabled'
    stub ss
    expect 1 desktop_session_after_reboot
    printf '%s\n' "[daemon]" "AutomaticLoginEnable = True" > "$GDM_CONF"
    expect 0 desktop_session_after_reboot
    rm "$GDM_CONF"
    stub systemctl '[ "$*" == "is-enabled gnome-remote-desktop.service" ] && echo enabled'
    expect 1 desktop_session_after_reboot
    stub ss 'echo "LISTEN 0 10 *:3389 *:*"'
    expect 0 desktop_session_after_reboot
}
subtest desktop_session

# The recovery key matters only on an encrypted disk
recovery_key() {
    stub lsblk 'printf "%s\n" disk part'
    expect 0 disk_recovery_key_kept
    stub lsblk 'printf "%s\n" disk part crypt'
    expect 2 disk_recovery_key_kept
    stub lsblk 'exit 1'
    expect 2 disk_recovery_key_kept
}
subtest recovery_key

# Signing: git signs with an SSH key, and GitHub lists it as a signing key
signing() {
    local key="$HOME/.ssh/id_ed25519_signing.pub"
    stub gh 'exit 1'
    expect 1 git_signing_done
    mkdir -p "$HOME/.ssh"
    echo "ssh-ed25519 AAAAmine me@example.com" > "$key"
    git config --file "$HOME/.gitconfig" gpg.format ssh
    git config --file "$HOME/.gitconfig" commit.gpgsign true
    # shellcheck disable=SC2088 # git's config holds the literal ~/
    git config --file "$HOME/.gitconfig" user.signingkey "~/.ssh/id_ed25519_signing.pub"
    expect 2 git_signing_done
    stub gh '[ "$*" == "api user/ssh_signing_keys --jq .[].key" ] && echo "ssh-ed25519 AAAAother"'
    expect 1 git_signing_done
    stub gh 'printf "%s\n" "ssh-ed25519 AAAAother" "ssh-ed25519 AAAAmine"'
    expect 0 git_signing_done
}
subtest signing

test_done
