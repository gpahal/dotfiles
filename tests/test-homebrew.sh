#!/bin/bash

# The homebrew step's decisions: when an App Store install falls back to mas get, which exit codes
# stop the step and which let the rest install, which casks count as installed (an app installed
# outside Homebrew, an installer cask's app, an app renamed by itself or by the cask) or as gone,
# and which commands count as missing on Ubuntu.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

# cask_state reads brew's JSON with jq
command -v jq &> /dev/null || skip "jq isn't installed"

load_script homebrew/install.sh
# No app path for an unlisted cask, so nothing reads the real Mac's apps
# shellcheck disable=SC2034 # cask_state reads it
CASK_PKG_APPS=()
replace_fn cask_app_path
FONTS="$HOME/.local/share/fonts"

stub brew 'S="$SANDBOX"
app_json() { printf "{\"token\": \"%s\", \"artifacts\": [{\"app\": [\"x.app\"], \"target\": \"%s\"}]}" "$1" "$S/apps/$1.app"; }
case "$1 $2" in
    "bundle check")
        [ -e "$S/bundle-ok" ] ;;
    "bundle install")
        st="$(cat "$S/bundle-status" 2>/dev/null || echo 0)"
        [ "$st" -ne 0 ] || touch "$S/bundle-ok"
        exit "$st"
        ;;
    "list --cask") if [ "$3" == -1 ]; then cat "$S/casks"; else grep -qxF "$3" "$S/casks"; fi ;;
    "info --json=v2")
        if [ "$3" == --installed ]; then
            sep=""; printf "{\"casks\": ["
            while read -r c; do printf "%s" "$sep"; app_json "$c"; sep=,; done < "$S/casks"
            echo "]}"
        else
            printf "{\"casks\": ["; app_json "$4"; echo "]}"
        fi
        ;;
    "install --cask" | "reinstall --cask")
        st="$(grep "^$3=" "$S/cask-status" | cut -d= -f2)"
        [ -z "$st" ] || exit "$st"
        [ "$1" == reinstall ] || echo "$3" >> "$S/casks"
        mkdir -p "$S/apps/$3.app"
        fonts="${XDG_DATA_HOME:-$HOME/.local/share}/fonts"
        [ "$3" != font-monaspace ] || { mkdir -p "$fonts"; touch "$fonts/Monaspace.otf"; }
        ;;
esac'
stub mas 'S="$SANDBOX"
case "$1" in
    list) while read -r id; do printf " %s  App  (1.0)\n" "$id"; done < "$S/mas-installed" ;;
    install | get)
        [ ! -f "$S/mas-status" ] || exit "$(cat "$S/mas-status")"
        list="$S/mas-owned"
        [ "$1" == install ] || list="$S/mas-free"
        grep -qxF "$2" "$list" || exit 1
        echo "$2" >> "$S/mas-installed"
        ;;
esac'
AMPHETAMINE=937984704 DATO=1470584107 WINDOWS_APP=1295203466
stub xcode-select
stub fc-cache
stub sudo 'exit 0'
reset() {
    rm -rf "$SANDBOX/bundle-ok" "$SANDBOX/bundle-status" "$SANDBOX/apps" "$FONTS" "$SANDBOX/mas-status"
    : > "$SANDBOX/casks"
    : > "$SANDBOX/cask-status"
    printf '%s\n' "$AMPHETAMINE" "$DATO" "$WINDOWS_APP" > "$SANDBOX/mas-installed"
    : > "$SANDBOX/mas-owned"
    : > "$SANDBOX/mas-free"
    : > "$STUB_LOG"
}
installs() {
    grep -E '^(brew (bundle install|install|reinstall)|mas (install|get))' "$STUB_LOG" | sed 's/ --file=[^ ]*//' || true
}

as_os macos
# Setup refuses Intel, so fake arm64 even on an x86_64 runner
stub_uname Darwin

# Not signed in to the App Store: a required app falls back to mas get, an optional one doesn't
reset
touch "$SANDBOX/bundle-ok"
: > "$SANDBOX/mas-installed"
assert_exit 0 main
assert_eq "mas install $AMPHETAMINE
mas get $AMPHETAMINE
mas install $DATO
mas install $WINDOWS_APP
mas get $WINDOWS_APP
$(printf 'brew install --cask %s\n' "${CASKS[@]}")" "$(installs)" "installs on a new Mac"

# Ctrl-C in mas stops the step
reset
touch "$SANDBOX/bundle-ok"
: > "$SANDBOX/mas-installed"
echo 130 > "$SANDBOX/mas-status"
assert_exit 130 main
assert_eq "mas install $AMPHETAMINE" "$(installs)" "installs before Ctrl-C in mas"

# Installer casks have no app artifact, so CASK_PKG_APPS names their apps, and one brew lists
# whose app is gone is reinstalled
CASKS=(tailscale-app logi-options+)
# shellcheck disable=SC2034 # cask_state reads it
CASK_PKG_APPS=("tailscale-app=$SANDBOX/apps/tailscale-app.app" "logi-options+=$SANDBOX/apps/logi-options+.app")
stub brew 'S="$SANDBOX"
case "$1 $2" in
    "list --cask") exit 0 ;;
    "info --json=v2") echo '\''{"casks":[{"token":"tailscale-app","artifacts":[{"pkg":["t.pkg"]}]},{"token":"logi-options+","artifacts":[{"pkg":["l.pkg"]}]}]}'\'' ;;
    "reinstall --cask") mkdir -p "$S/apps/$3.app" ;;
esac'
rm -rf "$SANDBOX/apps"
assert_exit 0 install_casks
assert_file_contains "$STUB_LOG" 'brew reinstall --cask tailscale-app'
assert_file_contains "$STUB_LOG" 'brew reinstall --cask logi-options+'
assert_exit 0 install_casks
assert_file_not_contains "$STUB_LOG" 'reinstall'

# An app installed outside Homebrew counts as installed
CASKS=(outside)
# shellcheck disable=SC2034 # cask_state reads it
CASK_PKG_APPS=("outside=$SANDBOX/apps/outside.app")
mkdir -p "$SANDBOX/apps/outside.app"
stub brew '[ "$1 $2" != "info --json=v2" ] || echo '\''{"casks": []}'\''; [ "$1 $2" != "list --cask" ]'
assert_exit 0 install_casks
assert_file_not_contains "$STUB_LOG" "outside"

# --- cask failures and missing_ubuntu_commands ---

# brew exits 130 on Ctrl-C, and 129 or 143 on another signal, so install_cask exits rather than
# return a failure `|| failed+=(...)` hides.
# Other codes, 137, 141, and 255 included, return so the rest still install.
load_script homebrew/install.sh
as_os ubuntu
replace_fn cask_state "printf 'missing\t\n'"
# shellcheck disable=SC2034 # os_casks reads it
UBUNTU_CASKS=(foo bar)
direct() {
    install_cask foo "" || echo "returned $?"
}
for code in 130 143 129 1 137 141 255; do
    stub brew "exit $code"
    : > "$STUB_LOG"
    if ! interrupted_status "$code"; then
        assert_exit 1 install_casks
        assert_contains "$RUN_OUTPUT" "failed to install: foo bar."
    else
        assert_exit "$code" install_casks
        assert_not_contains "$RUN_OUTPUT" "failed to install"
        assert_file_not_contains "$STUB_LOG" "install --cask bar"
        assert_exit "$code" direct
        assert_not_contains "$RUN_OUTPUT" "returned"
    fi
done

# Only system dirs count, so the apt packages are installed even when Homebrew has the commands
mkdir -p "$SANDBOX/homebrew/bin"
printf '#!/bin/sh\n' > "$SANDBOX/homebrew/bin/dotfiles-test-cmd"
chmod +x "$SANDBOX/homebrew/bin/dotfiles-test-cmd"
# shellcheck disable=SC2034 # missing_ubuntu_commands reads it
UBUNTU_COMMANDS=(sh dotfiles-test-cmd)
missing="$(PATH="$SANDBOX/homebrew/bin:$PATH" missing_ubuntu_commands)"
assert_contains "$missing " " dotfiles-test-cmd " "missing commands with one only in Homebrew's dir"
assert_not_contains "$missing " " sh " "missing commands with one only in Homebrew's dir"

# --- status ---

load_script homebrew/install.sh
export DOTFILES_STATUS_FOR_ALERTS=1
replace_fn command_line_tools_installed 'return 0'
# zed is installed outside Homebrew; vicinae's app was deleted
mkdir -p "$SANDBOX/Zed.app" "$SANDBOX/Ghostty.app"
# shellcheck disable=SC2034 # cask_state reads it
CASK_PKG_APPS=()
replace_fn cask_app_path '[ "$1" != zed ] || echo "$SANDBOX/Zed.app"'
stub brew 'S="$SANDBOX"
[ "$*" != "list --cask -1" ] || { printf "ghostty\nfont-monaspace\nvicinae\n"; exit; }
[ "$*" != --caskroom ] || { echo "$S/caskroom"; exit; }
[ "$*" == "info --json=v2 --installed --cask" ] || exit 1
cat << JSON
{"casks": [
    {"token": "ghostty", "artifacts": [{"uninstall": []}, {"app": ["Ghostty.app"], "target": "$S/Ghostty.app"}]},
    {"token": "font-monaspace", "artifacts": [{"font": ["a.otf"], "target": "$S/a.otf"}]},
    {"token": "vicinae", "artifacts": [{"app": ["Vicinae.app"], "target": "$S/Vicinae.app"}, ["x"]]}
]}
JSON'

as_os macos
stub mas '[ "$1" != list ] || printf " 937984704  Amphetamine  (5.3.2)\n"'
run status
assert_contains "$RUN_OUTPUT" "ok         ghostty (cask)"
assert_not_contains "$RUN_OUTPUT" "ghostty (cask), installed outside Homebrew"
assert_contains "$RUN_OUTPUT" "ok         font-monaspace (cask)"
assert_contains "$RUN_OUTPUT" "ok         zed (cask), installed outside Homebrew"
assert_contains "$RUN_OUTPUT" "missing    vicinae (cask): brew lists it, but its app is gone"

# A renamed app isn't gone while the app brew's install receipt recorded is there
mkdir -p "$SANDBOX/caskroom/t3-code/.metadata" "$SANDBOX/T3 Code (Alpha).app"
echo '{"uninstall_artifacts": [{"app": ["T3 Code (Alpha).app"]}]}' > "$SANDBOX/caskroom/t3-code/.metadata/INSTALL_RECEIPT.json"
listing="t3-code	$SANDBOX/T3 Code (Beta).app"
assert_eq "brew	$SANDBOX/T3 Code (Alpha).app" "$(cask_state t3-code "" "$listing")" "a cask whose app was renamed"
echo '{"uninstall_artifacts": [{"app": ["T3 Code (Alpha).app"]}, {"binary": ["t3"]}, {"uninstall": [{"quit": "com.t3"}]}]}' > "$SANDBOX/caskroom/t3-code/.metadata/INSTALL_RECEIPT.json"
assert_eq "brew	$SANDBOX/T3 Code (Alpha).app" "$(cask_state t3-code "" "$listing")" "a renamed cask whose uninstall does more"
rm -r "$SANDBOX/T3 Code (Alpha).app"
assert_eq "gone	$SANDBOX/T3 Code (Beta).app" "$(cask_state t3-code "" "$listing")" "a renamed cask whose app is gone"
# --renamed: an app that renamed itself before the cask caught up, beside where brew put it, but not
# one --except matches
mkdir -p "$SANDBOX/T3 Code (Nightly).app" "$SANDBOX/T3 Code.app"
renamed=(--renamed "T3 Code*.app" --except "*(Nightly).app")
assert_eq "renamed	$SANDBOX/T3 Code.app" "$(cask_state "${renamed[@]}" t3-code "" "$listing")" "a cask whose app renamed itself"
run install_cask t3-code "$SANDBOX/T3 Code.app" renamed
assert_eq "  t3-code already installed, as T3 Code.app." "$RUN_OUTPUT" "installing a cask whose app renamed itself"
assert_eq "other	$SANDBOX/T3 Code.app" "$(cask_state "${renamed[@]}" t3-code "$SANDBOX/T3 Code (Beta).app" "")" \
    "a renamed app brew doesn't list"
rm -r "$SANDBOX/T3 Code.app"
assert_eq "gone	$SANDBOX/T3 Code (Beta).app" "$(cask_state "${renamed[@]}" t3-code "" "$listing")" "a cask with only the excepted app"
test_done
