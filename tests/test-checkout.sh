#!/bin/bash
# shellcheck disable=SC2034 # lib/checkout.sh reads DOTFILES_DIR

# Which checkout gets picked. lib/checkout.sh records the main worktree of a clone or worktree, and
# the dir itself for a bare repo's worktree, a plain dir, or a main worktree without setup.sh.
# upgrade and dotfiles in zsh/aliases.zsh use the checkout you're in, else the recorded one, never
# another repo, and fail when neither exists.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

load_script zsh/install.sh

# fake_checkout <dir>: a git repo with the files the lookups test for. Its upgrade.sh prints where
# it ran from and its arguments.
fake_checkout() {
    mkdir -p "$1/scripts" "$1/lib"
    touch "$1/setup.sh" "$1/lib/checkout.sh"
    # shellcheck disable=SC2016 # expanded when it runs
    printf '%s\n' 'echo "upgrade.sh in ${BASH_SOURCE[0]%/scripts/*}: $*"' > "$1/scripts/upgrade.sh"
    git init -q "$1"
    git -C "$1" add -A
    git_commit "$1" -m init
}

CLONE="$SANDBOX/clone"
WORKTREE="$SANDBOX/worktree"
fake_checkout "$CLONE"
git -C "$CLONE" worktree add -q -b wt "$WORKTREE"

DOTFILES_DIR="$CLONE"
assert_eq "$CLONE" "$(main_checkout)" "a clone's main checkout"
DOTFILES_DIR="$WORKTREE"
assert_eq "$CLONE" "$(main_checkout)" "a worktree's main checkout"
# A main checkout without setup.sh, as on another branch, isn't one to record
mv "$CLONE/setup.sh" "$SANDBOX/setup.sh.away"
assert_eq "$WORKTREE" "$(main_checkout)" "the main checkout of a worktree whose main checkout has no setup.sh"
mv "$SANDBOX/setup.sh.away" "$CLONE/setup.sh"
# A plain dir inside some other repo is its own checkout
mkdir -p "$CLONE/nested/plain"
DOTFILES_DIR="$CLONE/nested/plain"
assert_eq "$CLONE/nested/plain" "$(main_checkout)" "a plain dir's checkout"
# A bare repo's worktree, as there's no main checkout to run
git clone -q --bare "$CLONE" "$SANDBOX/bare.git"
git -C "$SANDBOX/bare.git" worktree add -q --detach "$SANDBOX/bare-wt"
DOTFILES_DIR="$SANDBOX/bare-wt"
assert_eq "$SANDBOX/bare-wt" "$(main_checkout)" "a bare repo's worktree's checkout"

FILE="$HOME/.local/state/dotfiles/checkout"

# upgrade, as zsh/aliases.zsh defines it
command -v zsh &> /dev/null || skip_rest "zsh isn't installed"
# upgrade_in <dir> [arg...]: runs upgrade from <dir>, with stderr in the output
upgrade_in() {
    local dir="$1"
    shift
    (cd "$dir" && zsh -fc 'source "$1"; shift; upgrade "$@"' zsh "$REPO_DIR/zsh/aliases.zsh" "$@" 2>&1)
}
FOREIGN="$SANDBOX/foreign"
mkdir -p "$FOREIGN/src" "$SANDBOX/elsewhere"
git init -q "$FOREIGN"
DOTFILES_DIR="$CLONE"
assert_exit 0 apply_checkout upgrade

# The checkout or worktree you're in, from any of its dirs
mkdir -p "$WORKTREE/zsh"
assert_eq "upgrade.sh in $WORKTREE: " "$(upgrade_in "$WORKTREE/zsh")" "upgrade in a worktree"
# Else the recorded one
echo "$WORKTREE" > "$FILE"
assert_eq "upgrade.sh in $WORKTREE: " "$(upgrade_in "$SANDBOX/elsewhere")" "upgrade outside a repo"
assert_eq "upgrade.sh in $WORKTREE: " "$(upgrade_in "$FOREIGN/src")" "upgrade in another repo"

# dotfiles, as zsh/aliases.zsh defines it: cds to the main checkout of the one upgrade would run
# dotfiles_in <dir>: prints where dotfiles left the shell, with stderr in the output
dotfiles_in() {
    (cd "$1" && zsh -fc 'source "$1"; dotfiles && pwd' zsh "$REPO_DIR/zsh/aliases.zsh" 2>&1)
}
assert_eq "$CLONE" "$(dotfiles_in "$WORKTREE/zsh")" "dotfiles in a worktree"
assert_eq "$CLONE" "$(dotfiles_in "$SANDBOX/elsewhere")" "dotfiles outside a repo, with a worktree recorded"
assert_eq "$CLONE" "$(dotfiles_in "$FOREIGN/src")" "dotfiles in another repo"
assert_eq "$SANDBOX/bare-wt" "$(dotfiles_in "$SANDBOX/bare-wt")" "dotfiles in a bare repo's worktree"
# Neither
rm -rf "$WORKTREE"
upgrade_in "$SANDBOX/elsewhere" > /dev/null && fail "upgrade succeeded with the recorded checkout gone"
rm "$FILE"
upgrade_in "$SANDBOX/elsewhere" > /dev/null && fail "upgrade succeeded with nothing recorded"
dotfiles_in "$SANDBOX/elsewhere" > /dev/null && fail "dotfiles succeeded with nothing recorded"

test_done
