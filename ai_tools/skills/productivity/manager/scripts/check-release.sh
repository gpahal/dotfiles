#!/bin/bash
# Read-only preflight from the controlling checkout. Only its owner may remove the worktree.
set -euo pipefail

keep() {
    echo "Keep worktree: $*" >&2
    exit 1
}

[ "$#" = 3 ] || keep "expected absolute path, verified head and branch (or - for detached)"
path="$1"
head="$2"
branch="$3"
[[ "$path" = /* && -d "$path" && ! -L "$path" ]] || keep "invalid path"
[ "$(cd -P "$path" && pwd)" = "$path" ] || keep "noncanonical path"
[ "$(git -C "$path" rev-parse --show-toplevel)" = "$path" ] || keep "not a checkout root"
controller="$(git rev-parse --show-toplevel)"
controller="$(cd -P "$controller" && pwd)" || keep "unresolved controller"
[ -n "$controller" ] && [ "$controller" != "$path" ] || keep "controller checkout"
common="$(git rev-parse --path-format=absolute --git-common-dir)"
[ "$(git -C "$path" rev-parse --path-format=absolute --git-common-dir)" = "$common" ] || keep "foreign repo"
admin="$(git -C "$path" rev-parse --absolute-git-dir)"
[ "$(dirname "$admin")" = "$common/worktrees" ] || keep "primary or unknown checkout"
[ ! -e "$admin/locked" ] || keep "locked"
for marker in MERGE_HEAD REVERT_HEAD CHERRY_PICK_HEAD BISECT_START rebase-apply rebase-merge sequencer; do
    [ ! -e "$admin/$marker" ] || keep "unfinished operation"
done
flags="$(git -C "$path" ls-files -v)"
if LC_ALL=C grep -q '^[a-zS] ' <<< "$flags"; then
    keep "hidden index flags"
fi
changes="$(git -C "$path" status --porcelain --untracked-files=all --ignored --ignore-submodules=none)"
[ -z "$changes" ] || keep "local files"
actual="$(git -C "$path" branch --show-current)"
[ "${actual:--}" = "$branch" ] || keep "branch changed"
[ "$(git -C "$path" rev-parse --verify HEAD)" = "$head" ] || keep "head changed"
echo "Clean at the expected revision. Verify ownership and integration separately."
