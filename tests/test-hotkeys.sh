#!/bin/bash
# shellcheck disable=SC2329

# The hotkeys step keeps your own GNOME custom shortcuts, in the list and on keys it wants, and its
# command splits as a shell would. lib/gnome.sh's list writes write nothing after a failed read,
# rather than a list that drops your items.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

stub_gsettings
stub gnome-shell 'echo "GNOME Shell 50.1"'
load_script hotkeys/install.sh
as_os ubuntu
MEDIA=org.gnome.settings-daemon.plugins.media-keys
DIR=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings
user_shortcut

open_in="$HOME/.local/share/dotfiles/stream-deck/bin/open-in"
mkdir -p "$(dirname "$open_in")"
printf '#!/bin/bash\necho "$OPEN_IN_CALLER|$OPEN_IN_LOG|$*"\n' > "$open_in"
chmod +x "$open_in"
assert_exit 0 main
assert_eq "['$DIR/custom0/', '$DIR/dotfiles-claude/', '$DIR/dotfiles-chrome/', '$DIR/dotfiles-t3-code/', '$DIR/dotfiles-terminal/', '$DIR/dotfiles-editor/', '$DIR/dotfiles-chrome-tab/', '$DIR/dotfiles-agenda/', '$DIR/dotfiles-gmail/']" \
    "$(gsettings get "$MEDIA" custom-keybindings)" "the shortcut list, with yours kept"

# The command splits as a shell would, and runs open-in with its target
stub systemd-cat 'shift 2; exec "$@"'
cmd="$(gsettings get "$MEDIA.custom-keybinding:$DIR/dotfiles-claude/" command)"
cmd="${cmd#\"}"
assert_eq "Hotkeys|journalctl --user -t dotfiles-hotkeys|claude" "$(eval "${cmd%\"}")" "running Claude's shortcut"

# Your own shortcut on the same keys keeps them, and the step fails
gsettings set "$MEDIA.custom-keybinding:$DIR/dotfiles-editor/" binding "'<Control><Alt><Super>x'"
gsettings set "$MEDIA.custom-keybinding:$DIR/custom0/" binding "'<Control><Alt><Super>e'"
assert_exit 1 main
assert_eq "'<Control><Alt><Super>e'" "$(gsettings get "$MEDIA.custom-keybinding:$DIR/custom0/" binding)" "your shortcut"

# A failed read writes nothing, rather than a list holding only the new item
paths="$(gsettings get "$MEDIA" custom-keybindings)"
stub gsettings '[ "$1" != get ] || exit 1'
run gnome_set_keybinding "$DIR/dotfiles-new/" New new "<Super>n"
assert_eq 1 "$RUN_STATUS" "gnome_set_keybinding's status when gsettings can't read"
cp "$STUB_LOG" "$SANDBOX/both.log"
run gnome_enable_extension new@example.com
cat "$STUB_LOG" >> "$SANDBOX/both.log"
assert_eq 1 "$RUN_STATUS" "gnome_enable_extension's status when gsettings can't read"
assert_file_not_contains "$SANDBOX/both.log" "gsettings set"
stub_gsettings
assert_eq "$paths" "$(gsettings get "$MEDIA" custom-keybindings)" "the shortcut list after failed reads"
test_done
