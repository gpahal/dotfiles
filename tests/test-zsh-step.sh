#!/bin/bash

# The zsh step adds its source lines to the startup files after the lines already there, keeping
# them. It changes the login shell only once you confirm, with sudo -n only when sudo is cached,
# and --status reports a login shell outside /bin, which a Homebrew change could remove. It imports
# shell history into atuin once, before atuin has a database.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

stub_login_shell_zsh
load_script zsh/install.sh
replace_fn current_login_shell 'echo /bin/zsh'
replace_fn login_zsh_path 'echo /bin/zsh'

# Each startup file gets one line, after other installers' lines
as_os ubuntu
stock='if [ -d "$HOME/.local/bin" ] ; then
    PATH="$HOME/.local/bin:$PATH"
fi
PATH="$HOME/.local/bin:$PATH"'
printf '%s\n' "# mine" > "$HOME/.zshrc"
printf '%s\n' "# mine" > "$HOME/.zprofile"
printf '%s\n' "$stock" > "$HOME/.profile"
startup_files() {
    local file
    for file in .zshrc .zprofile .zshenv .profile; do
        printf '== %s\n' "$file"
        cat "$HOME/$file"
    done
}
assert_exit 0 apply
# On Ubuntu, ~/.zshenv sources path.zsh; ~/.zprofile is macOS only.
expected="$(printf '%s\n' "== .zshrc" "# mine" "$ZSHRC_LINE" "== .zprofile" "# mine" \
    "== .zshenv" "$PATH_ZSH_LINE" "== .profile" "$stock" "$PROFILE_LINE")"
assert_eq "$expected" "$(startup_files)" "the startup files"

# A declined login shell change runs no chsh
stub_sudo_cacheable
stub chsh
replace_fn current_login_shell 'echo /bin/bash'
replace_fn login_zsh_path 'echo "$SANDBOX/bin/zsh"'
assert_exit 0 main
assert_file_not_contains "$STUB_LOG" "chsh"

: > "$STUB_LOG"
answer yes
assert_exit 0 main
assert_file_contains "$STUB_LOG" "chsh -s $SANDBOX/bin/zsh"
assert_file_not_contains "$STUB_LOG" "sudo -n chsh"

# Root's chsh, with sudo cached, doesn't ask for a password
: > "$STUB_LOG"
cache_sudo yes
assert_exit 0 main
assert_file_contains "$STUB_LOG" "sudo -n chsh -s $SANDBOX/bin/zsh $(id -un)"
cache_sudo no

replace_fn login_zsh_path 'echo /bin/zsh'
replace_fn current_login_shell 'echo /opt/homebrew/bin/zsh'
assert_exit 3 main --status
assert_contains "$RUN_OUTPUT" "missing    /bin/zsh as the login shell: it's /opt/homebrew/bin/zsh"

# Shell history goes into atuin once, before atuin has a database; with no history there's
# nothing to import
atuin_import() {
    local db="$HOME/.atuin/data/history.db"
    replace_fn current_login_shell 'echo /bin/zsh'
    stub atuin '[ "$*" == "import zsh" ] && [ "$HISTFILE" == "$HOME/.zsh_history" ] || exit 1
mkdir -p "$HOME/.atuin/data" && touch "$HOME/.atuin/data/history.db"'
    rm -f "$HOME/.zsh_history"
    assert_exit 0 main
    assert_file_not_contains "$STUB_LOG" atuin
    echo ": 1700000000:0;ls" > "$HOME/.zsh_history"
    assert_exit 0 main
    [ -e "$db" ] || fail "the import made no atuin database"
    assert_exit 0 main
    assert_file_not_contains "$STUB_LOG" atuin
}
subtest atuin_import

test_done
