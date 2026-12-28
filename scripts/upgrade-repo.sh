#!/bin/bash
# shellcheck disable=SC2016 # $ in awk programs
set -euo pipefail

# Move the repo's pins to their latest versions: the vim and tmux plugins, vim-plug, vim-go's Go
# tools, the Ubuntu Stream Deck's packages, and CI's tools. The skills are modified copies, so for
# them it only lists newer upstream commits. $HOME is untouched. --check does all this in a
# temporary copy, so it reports what would move and changes nothing.

# shellcheck source=../lib/common.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"

# Every file this script reads or writes, for --check to copy
PIN_FILES=(vim/vimrc vim/plug.vim vim/plug.vim.version vim/vim-go-tools tmux/plugins.lock
    stream-deck/linux/package.json stream-deck/linux/pnpm-lock.yaml stream-deck/linux/pnpm-workspace.yaml
    .github/workflows/check.yml ai_tools/skills/upstream.lock)

# set_root <dir>: the repo, or --check's copy of its pin files
set_root() {
    VIMRC="$1/vim/vimrc"
    PLUGINS_LOCK="$1/tmux/plugins.lock"
    PLUG_VIM="$1/vim/plug.vim"
    PLUG_VIM_VERSION="$1/vim/plug.vim.version"
    VIM_GO_TOOLS="$1/vim/vim-go-tools"
    STREAM_DECK_DIR="$1/stream-deck/linux"
    CHECK_YML="$1/.github/workflows/check.yml"
    SKILLS_LOCK="$1/ai_tools/skills/upstream.lock"
}

PLUG_REPO=junegunn/vim-plug
VIM_GO_REPO=fatih/vim-go
GITHUB_API=https://api.github.com/repos
# As .github/dependabot.yml's cooldown: a compromised release is usually pulled within a week
COOLDOWN_DAYS=7

usage() {
    echo "Usage: upgrade-repo.sh [--check]"
    echo "Move the versions this repo pins to their latest, and list upstream skill commits to port."
    echo "--check only lists what's behind."
}

head_sha() {
    local sha
    sha="$(GIT_TERMINAL_PROMPT=0 git ls-remote "https://github.com/$1" HEAD | awk 'NR == 1 { print $1 }')" || return 1
    [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || return 1
    echo "$sha"
}

# Replace a file with a command's output from it; a failed command leaves it as it was.
rewrite() {
    local file="$1" tmp
    shift
    tmp="$(mktemp)" || return 1
    if "$@" "$file" > "$tmp"; then
        write_back "$tmp" "$file"
        return
    fi
    rm -f "$tmp"
    return 1
}

# Report on stderr; print the new sha on stdout only when it moved.
check_pin() {
    local repo="$1" old="$2" new
    if ! new="$(head_sha "$repo")"; then
        echo "  Couldn't read $repo's HEAD, so its pin stays at ${old:0:7}." >&2
        return 1
    fi
    if [ "$new" == "$old" ]; then
        echo "  $repo: unchanged" >&2
    else
        echo "  $repo: ${old:0:7} -> ${new:0:7}, https://github.com/$repo/compare/$old...$new" >&2
        echo "$new"
    fi
}

vim_pins() {
    sed -n "s/^ *Plug '\([^']*\)'.*'commit': '\([0-9a-f]\{40\}\)'.*/\1 \2/p" "$VIMRC"
}

bump_vim_plugins() {
    local repo old new status=0
    echo "vim plugins (vim/vimrc):"
    while read -r repo old; do
        new="$(check_pin "$repo" "$old")" || { status=1; continue; }
        [ -n "$new" ] || continue
        # The sha is hex, so it's safe as a regex
        rewrite "$VIMRC" awk -v plug="Plug '$repo'" -v old="$old" -v new="$new" \
            'index($0, plug) { sub(old, new) } { print }' || status=1
    done < <(vim_pins)
    return "$status"
}

bump_tmux_plugins() {
    local repo old new status=0
    echo "tmux plugins (tmux/plugins.lock):"
    while read -r repo old; do
        new="$(check_pin "$repo" "$old")" || { status=1; continue; }
        [ -n "$new" ] || continue
        rewrite "$PLUGINS_LOCK" awk -v repo="$repo" -v new="$new" \
            '!/^#/ && $1 == repo { $2 = new } { print }' || status=1
    done < <(awk '!/^#/ && NF' "$PLUGINS_LOCK")
    return "$status"
}

# vim_go_tools_at <sha>: the file's header, then "<tool> <package>" for each tool in vim-go's
# s:packages at that commit
vim_go_tools_at() {
    local dir status=0
    dir="$(mktemp -d)" || return 1
    {
        echo "# The Go tools :GoInstallBinaries installs at vim-go's pin in vimrc, as \"<tool> <package>\"."
        echo "# just upgrade-repo rewrites it; the vim step installs them."
        git init -q "$dir" &&
            GIT_TERMINAL_PROMPT=0 git -C "$dir" fetch -q --depth 1 "https://github.com/$VIM_GO_REPO" "$1" &&
            git -C "$dir" show FETCH_HEAD:plugin/go.vim |
            awk -F "'" '/^let s:packages = \{/ { on = 1; next } on && /^\\ *\}/ { exit }
                on && NF >= 4 { print $2, $4; found = 1 } END { exit !found }'
    } || status=1
    rm -rf "$dir"
    return "$status"
}

bump_vim_go_tools() {
    local sha tmp
    echo "vim-go's Go tools (vim/vim-go-tools):"
    sha="$(vim_pins | awk -v repo="$VIM_GO_REPO" '$1 == repo { print $2 }')"
    tmp="$(mktemp)" || return 1
    if [ -z "$sha" ] || ! vim_go_tools_at "$sha" > "$tmp"; then
        rm -f "$tmp"
        echo "  Couldn't read the tools at vim-go's pin, so the list stays as it was." >&2
        return 1
    fi
    if cmp -s "$tmp" "$VIM_GO_TOOLS"; then
        rm -f "$tmp"
        echo "  unchanged"
        return 0
    fi
    diff "$VIM_GO_TOOLS" "$tmp" | sed -n 's/^\([<>]\) \([^#]\)/  \1 \2/p' | sed -e 's/^  </  removed:/' -e 's/^  >/  added:/' || true
    write_back "$tmp" "$VIM_GO_TOOLS"
}

# Portable across BSD and GNU sort
highest_version() {
    sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1
}

latest_plug_tag() {
    GIT_TERMINAL_PROMPT=0 git ls-remote --tags --refs "https://github.com/$PLUG_REPO" | sed -n 's|.*refs/tags/||p' |
        grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | highest_version
}

bump_plug_vim() {
    local old new tmp
    echo "vim-plug (vim/plug.vim):"
    old="$(cat "$PLUG_VIM_VERSION")"
    if ! new="$(latest_plug_tag)" || [ -z "$new" ]; then
        echo "  Couldn't read vim-plug's release tags, so it stays at $old." >&2
        return 1
    fi
    # Never downgrade
    if [ "$new" == "$old" ] ||
        [ "$(printf '%s\n' "$old" "$new" | highest_version)" == "$old" ]; then
        echo "  vim-plug: unchanged"
        return 0
    fi
    tmp="$(mktemp)" || return 1
    # Reject an error page
    if ! fetch "https://raw.githubusercontent.com/$PLUG_REPO/$new/plug.vim" "$tmp" "vim-plug $new" ||
        [ "$(head -n 1 "$tmp")" != '" vim-plug: Vim plugin manager' ] ||
        ! write_back "$tmp" "$PLUG_VIM"; then
        rm -f "$tmp"
        echo "  vim-plug stays at $old." >&2
        return 1
    fi
    echo "$new" > "$PLUG_VIM_VERSION"
    echo "  vim-plug: $old -> $new, https://github.com/$PLUG_REPO/compare/$old...$new"
}

upgrade_stream_deck_packages() {
    local before
    echo "Stream Deck packages (stream-deck/linux):"
    if ! command -v pnpm &> /dev/null; then
        echo "  pnpm isn't installed, so they stay as they are." >&2
        return 1
    fi
    before="$(cksum < "$STREAM_DECK_DIR/pnpm-lock.yaml")"
    # Within package.json's ranges, so a major version, which can break the daemon, is a choice
    if ! (cd "$STREAM_DECK_DIR" && pnpm update --lockfile-only \
        --config.minimumReleaseAge=$((COOLDOWN_DAYS * 24 * 60))) &> /dev/null; then
        echo "  pnpm update failed. Run it in stream-deck/linux to see why." >&2
        return 1
    fi
    if [ "$(cksum < "$STREAM_DECK_DIR/pnpm-lock.yaml")" == "$before" ]; then
        echo "  unchanged"
    else
        echo "  pnpm-lock.yaml -> newer versions"
    fi
}

# The newest release past the cooldown, if it's newer than $old, then each asset's "<var> <sha256>".
# "-" stands in for a digest GitHub doesn't list.
# shellcheck disable=SC2016 # jq's variables
RELEASE_JQ='def version: ltrimstr("v") | split(".") | map(tonumber);
    [.[] | select((.draft or .prerelease) | not) | select(.tag_name | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))
        | select((.published_at | fromdateiso8601) < now - $days * 86400)]
    | max_by(.tag_name | version) // empty
    | select((.tag_name | version) > ($old | version))
    | .tag_name as $tag | .assets as $assets | $tag,
        ($ARGS.positional[] | split("=") | .[0] as $var | (.[1] | gsub("@"; $tag)) as $name
        | "\($var) \([$assets[] | select(.name == $name) | .digest // "-" | ltrimstr("sha256:")][0] // "-")")'

# upgrade_ci_tool <repo> <version variable> <sha256 variable>=<asset, with @ for the tag>...
upgrade_ci_tool() {
    local repo="$1" var="$2" old new releases lines name sha edits=()
    shift 2
    old="$(sed -n "s/^ *$var: //p" "$CHECK_YML")"
    releases="$(mktemp)" || return 1
    if ! fetch "$GITHUB_API/$repo/releases?per_page=50" "$releases" "$repo's releases" ||
        ! lines="$(jq -r --arg old "$old" --argjson days "$COOLDOWN_DAYS" "$RELEASE_JQ" "$releases" --args "$@")"; then
        rm -f "$releases"
        echo "  Couldn't read $repo's releases, so it stays at $old." >&2
        return 1
    fi
    rm -f "$releases"
    if [ -z "$lines" ]; then
        echo "  $repo: unchanged"
        return 0
    fi
    { read -r new; while read -r name sha; do
        if ! [[ "$sha" =~ ^[0-9a-f]{64}$ ]]; then
            echo "  GitHub lists no digest for $repo $new's $name, so it stays at $old." >&2
            return 1
        fi
        edits+=(-e "s/^\( *$name: \).*/\1$sha/")
    done; } <<< "$lines"
    rewrite "$CHECK_YML" sed -e "s/^\( *$var: \).*/\1$new/" "${edits[@]}" || return 1
    echo "  $repo: $old -> $new, https://github.com/$repo/releases"
}

# Dependabot moves the pinned actions; these are downloads it doesn't know
upgrade_ci_tools() {
    local status=0
    echo "CI's tools (.github/workflows/check.yml), once released $COOLDOWN_DAYS days ago:"
    # shellcheck disable=SC2043 # one call per tool
    upgrade_ci_tool koalaman/shellcheck SHELLCHECK_VERSION \
        SHELLCHECK_SHA256_LINUX_X86_64=shellcheck-@.linux.x86_64.tar.xz || status=1
    upgrade_ci_tool mikefarah/yq YQ_VERSION \
        YQ_SHA256_DARWIN_ARM64=yq_darwin_arm64 YQ_SHA256_LINUX_AMD64=yq_linux_amd64 || status=1
    upgrade_ci_tool jdx/mise MISE_VERSION MISE_SHA256_LINUX_X64=mise-@-linux-x64 || status=1
    return "$status"
}

list_skill_changes() {
    local repo path old new commits status=0
    echo "Upstream skills (ai_tools/skills/upstream.lock), to port by hand:"
    commits="$(mktemp)" || return 1
    while read -r repo path old; do
        if ! fetch "$GITHUB_API/$repo/commits?path=$path&per_page=1" "$commits" "$repo's commits" ||
            ! new="$(jq -er '.[0].sha' "$commits")"; then
            echo "  Couldn't read $repo's commits." >&2
            status=1
        elif [ "$new" == "$old" ]; then
            echo "  $repo: unchanged"
        else
            # The path's history, since a comparison of a big repo buries its few changes
            echo "  $repo $path: ${old:0:7} -> ${new:0:7}, https://github.com/$repo/commits/$new/$path"
        fi
    done < <(awk '!/^#/ && NF' "$SKILLS_LOCK")
    rm -f "$commits"
    return "$status"
}

upgrade_all() {
    local status=0
    # check_pin reports on stderr, since its stdout is the new sha
    bump_vim_plugins 2>&1 || status=1
    bump_tmux_plugins 2>&1 || status=1
    bump_plug_vim 2>&1 || status=1
    bump_vim_go_tools 2>&1 || status=1
    upgrade_stream_deck_packages 2>&1 || status=1
    upgrade_ci_tools 2>&1 || status=1
    list_skill_changes 2>&1 || status=1
    return "$status"
}

# Prints a line for each thing behind, and each failed lookup
check() {
    local copy file output status=0
    copy="$(mktemp -d)" || return 1
    for file in "${PIN_FILES[@]}"; do
        mkdir -p "$copy/${file%/*}"
        cp "$DOTFILES_DIR/$file" "$copy/$file" || { rm -rf "$copy"; return 1; }
    done
    set_root "$copy"
    output="$(upgrade_all)" || status=1
    rm -rf "$copy"
    # Section headings aren't indented
    if output="$(grep '^  ' <<< "$output" | grep -v 'unchanged$')"; then
        echo "The dotfiles repo has newer versions to pin, or couldn't check some:"
        printf '%s\n' "$output"
        echo "Run upgrade-repo in a branch of the repo to update the pins, then review and commit them."
    else
        echo "Every version the dotfiles repo pins is the latest."
    fi
    return "$status"
}

main() {
    local status=0
    case "$#:${1:-}" in
        0: | 1:--check) ;;
        1:-h | 1:--help)
            usage
            return 0
            ;;
        *)
            usage >&2
            return 2
            ;;
    esac
    require_cmd git || return 1
    require_cmd jq || return 1
    if [ "${1:-}" == --check ]; then
        check
        return
    fi
    set_root "$DOTFILES_DIR"
    echo "Updating the pins in $DOTFILES_DIR"
    upgrade_all || status=1
    echo
    echo "Review the diffs (git diff, and the links above), run just check and the affected tests, and commit."
    echo "Then on each machine, re-run bash setup.sh vim tmux stream-deck skills, which installs what's pinned."
    [ "$status" -eq 0 ] || echo "Some versions couldn't be checked; see above. Re-run upgrade-repo to retry them." >&2
    return "$status"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
