#!/bin/bash
set -euo pipefail

# Install the repo's skills for Codex, Claude Code, and Antigravity.
#
# Codex gets a copy of each skill in ~/.agents/skills, and Claude Code and Antigravity get links to
# that copy in ~/.claude/skills, the backup account's ~/.claude-backup/skills, and
# ~/.gemini/config/skills (which T3 Code also links into its Antigravity profile). The repo owns
# these dirs: a run replaces a copy that differs from the repo, and deletes every entry that isn't a
# repo skill, such as a skill installed from elsewhere or one the repo no longer has. Dot-entries,
# and Claude Code's synced in each Claude account's skills dir, stay.

# shellcheck source=../../lib/common.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/lib/common.sh"

AGENTS_SKILLS="$HOME/.agents/skills"
CLAUDE_SKILLS="$HOME/.claude/skills"
CLAUDE_BACKUP_SKILLS="$HOME/.claude-backup/skills"
GEMINI_SKILLS="$HOME/.gemini/config/skills"

# Succeeds when Claude Code reads ~/.claude or ~/.claude-backup. With CLAUDE_CONFIG_DIR elsewhere,
# setup leaves both accounts' skills alone, as the claude-code step does their homes.
claude_skills_on() {
    tool_home_is "${CLAUDE_CONFIG_DIR:-}" "$HOME/.claude" || tool_home_is "${CLAUDE_CONFIG_DIR:-}" "$HOME/.claude-backup"
}

# Succeeds when Antigravity reads ~/.gemini, or a T3 Code Antigravity profile (which links
# ~/.gemini/config/skills into itself).
gemini_skills_on() {
    tool_home_is "${GEMINI_HOME:-}" "$HOME/.gemini" && return 0
    local home base rel
    home="$(cd -P -- "$GEMINI_HOME" 2>/dev/null && pwd)" || home="${GEMINI_HOME%/}"
    base="$(cd -P -- "$HOME/.t3/userdata/providers/antigravity" 2>/dev/null && pwd)" ||
        base="$HOME/.t3/userdata/providers/antigravity"
    case "$home" in
        "$base"/*)
            rel="${home#"$base"/}"
            [ -n "$rel" ] && [[ "$rel" != */* ]] && [ "$rel" != . ] && [ "$rel" != .. ] && return 0
            ;;
    esac
    return 1
}

# The linked skills dirs for Claude Code and Antigravity, when each uses its default home
linked_skill_dirs() {
    if claude_skills_on; then
        echo "$CLAUDE_SKILLS"
        echo "$CLAUDE_BACKUP_SKILLS"
    fi
    if gemini_skills_on; then
        echo "$GEMINI_SKILLS"
    fi
}

# Succeeds when a name is safe to use as a directory name under the skills dirs, which the step
# removes with rm -rf. Both agents expect such names anyway.
valid_skill_name() {
    [[ "$1" =~ ^[a-z0-9][a-z0-9-]{0,63}$ ]]
}

# Print a skill's name: the `name:` field in its SKILL.md frontmatter, without YAML quotes
skill_name() {
    awk '/^---/ { n++; next }
        n == 1 && /^name:/ {
            sub(/^name:[ \t]*/, ""); sub(/[ \t]+$/, "")
            if ($0 ~ /^".*"$/ || $0 ~ /^\047.*\047$/) $0 = substr($0, 2, length($0) - 2)
            print; exit
        }' "$1"
}

# The repo's skills, found once per run by load_repo_skills, sorted by path: each one's name and
# directory
SKILL_NAMES=()
SKILL_DIRS=()

# Fill the arrays above. Fails, naming it, for a skill whose name valid_skill_name rejects, or
# that an earlier skill, by path, already has; that skill is left out, so a name never installs
# one skill over another on alternate runs.
load_repo_skills() {
    local file name result=0 i
    SKILL_NAMES=()
    SKILL_DIRS=()
    while IFS= read -r file; do
        name="$(skill_name "$file")"
        if ! valid_skill_name "$name"; then
            echo "  ${file#"$DOTFILES_DIR"/} names its skill '$name', which isn't lowercase letters, digits, and dashes; skipping it." >&2
            result=1
            continue
        fi
        for i in ${SKILL_NAMES[@]+"${!SKILL_NAMES[@]}"}; do
            [ "${SKILL_NAMES[i]}" == "$name" ] || continue
            echo "  ${file#"$DOTFILES_DIR"/} names the skill '$name', as ${SKILL_DIRS[i]#"$DOTFILES_DIR"/}/SKILL.md does; skipping it." >&2
            result=1
            continue 2
        done
        SKILL_NAMES+=("$name")
        SKILL_DIRS+=("$(dirname "$file")")
    done < <(find "$DOTFILES_DIR/ai_tools/skills" -name SKILL.md | LC_ALL=C sort)
    return "$result"
}

# Print a skill dir's executable files, sorted, skipping __pycache__ and .git as skill_current does
skill_executables() {
    (cd "$1" && find . \( -name __pycache__ -o -name .git \) -prune -o -type f -perm -u+x -print) |
        LC_ALL=C sort
}

# Succeeds when repo skill $1's copy in ~/.agents/skills matches the repo, down to which files are
# executable. A Python cache a skill's script writes, and a .git, don't count.
skill_current() {
    local src="${SKILL_DIRS[$1]}" dest="$AGENTS_SKILLS/${SKILL_NAMES[$1]}"
    [ -d "$dest" ] && [ ! -L "$dest" ] &&
        diff -rq -x __pycache__ -x .git "$src" "$dest" > /dev/null 2>&1 &&
        [ "$(skill_executables "$src")" == "$(skill_executables "$dest")" ]
}

# skill_linked <linked skills dir> <name>
skill_linked() {
    [ -L "$1/$2" ] && [ "$(readlink "$1/$2")" == "$AGENTS_SKILLS/$2" ]
}

skill_dirs() {
    echo "$AGENTS_SKILLS"
    linked_skill_dirs
}

# Canonicalize a path left-to-right (like realpath -m), following existing and dangling symlinks
# before resolving `..`, so symlinked ancestors and fresh installs can't bypass overlap checks.
resolve_skill_path() {
    local p="$1" out="" seg rest cand target hops=0
    case "$p" in
        /*) ;;
        *) p="$PWD/$p" ;;
    esac
    while [ -n "$p" ]; do
        while [ "${p#/}" != "$p" ]; do
            p="${p#/}"
        done
        [ -n "$p" ] || break
        case "$p" in
            */*) seg="${p%%/*}"; rest="${p#*/}" ;;
            *) seg="$p"; rest="" ;;
        esac
        case "$seg" in
            .) p="$rest" ;;
            ..) out="${out%/*}"; p="$rest" ;;
            *)
                cand="$out/$seg"
                if [ -L "$cand" ]; then
                    hops=$((hops + 1))
                    [ "$hops" -le 40 ] || return 1
                    target="$(readlink "$cand")" || return 1
                    case "$target" in
                        /*) out=""; p="${target}${rest:+/$rest}" ;;
                        *) p="${target}${rest:+/$rest}" ;;
                    esac
                else
                    out="$cand"
                    p="$rest"
                fi
                ;;
        esac
    done
    printf '%s\n' "${out:-/}"
}

shown_dir() {
    case "$1" in
        "$DOTFILES_DIR"/*) printf '%s\n' "${1#"$DOTFILES_DIR"/}" ;;
        "$HOME"/*) shown "$1" ;;
        *) printf '%s\n' "$1" ;;
    esac
}

# Deepest existing directory ancestor of a canonical path, and its remaining tail.
# Sets ANCESTOR_DIR and ANCESTOR_TAIL.
existing_ancestor() {
    local p="$1" tail=""
    while [ ! -d "$p" ] && [ "$p" != / ]; do
        tail="/${p##*/}$tail"
        p="${p%/*}"
        [ -n "$p" ] || p=/
    done
    ANCESTOR_DIR="$p"
    ANCESTOR_TAIL="$tail"
}

# On Linux, map a canonical path to "<major:minor><tab><underlying-fs-path>" via /proc/self/mountinfo
# so overlapping bind mounts (including nested ones) are caught. Prints nothing without mountinfo.
mount_target() {
    local file="${DOTFILES_MOUNTINFO:-/proc/self/mountinfo}"
    [ -r "$file" ] || return 1
    awk -v path="${1:-/}" '
        function unesc(s) {
            gsub(/\\040/, " ", s); gsub(/\\011/, "\t", s)
            gsub(/\\012/, "\n", s); gsub(/\\134/, "\\\\", s)
            return s
        }
        {
            dev = $3; root = unesc($4); mp = unesc($5)
            mp_norm = (mp == "/" ? "" : mp)
            if (path == mp || (mp == "/" && substr(path, 1, 1) == "/") ||
                substr(path, 1, length(mp_norm) + 1) == mp_norm "/") {
                if (length(mp) >= best_len) {
                    best_len = length(mp)
                    best_dev = dev
                    rel = (mp == "/" ? path : substr(path, length(mp_norm) + 1))
                    if (rel == "") rel = "/"
                    best_path = (root == "/" ? rel : (rel == "/" ? root : root rel))
                }
            }
        }
        END {
            if (best_dev != "") printf "%s\t%s\n", best_dev, best_path
        }
    ' "$file"
}

# Succeeds when two resolved paths are the same directory or one contains the other, either
# lexically, by filesystem identity (-ef, including case-folded missing tails), or by Linux
# mountinfo underlying (device, path) for bind mounts.
paths_overlap() {
    local a="${1%/}" b="${2%/}" cur ea ta eb tb ma mb pa pb
    case "$a/" in "$b/"*) return 0 ;; esac
    case "$b/" in "$a/"*) return 0 ;; esac
    if [ -e "${b:-/}" ]; then
        cur="${a:-/}"
        while :; do
            [ "$cur" -ef "${b:-/}" ] && return 0
            [ "$cur" != / ] || break
            cur="${cur%/*}"
            [ -n "$cur" ] || cur=/
        done
    fi
    if [ -e "${a:-/}" ]; then
        cur="${b:-/}"
        while :; do
            [ "$cur" -ef "${a:-/}" ] && return 0
            [ "$cur" != / ] || break
            cur="${cur%/*}"
            [ -n "$cur" ] || cur=/
        done
    fi
    existing_ancestor "${a:-/}"
    ea="$ANCESTOR_DIR"
    ta="$ANCESTOR_TAIL"
    existing_ancestor "${b:-/}"
    eb="$ANCESTOR_DIR"
    tb="$ANCESTOR_TAIL"
    if [ "$ea" -ef "$eb" ] && [ -n "$ta" ] && [ -n "$tb" ]; then
        ta="$(printf '%s' "$ta" | tr '[:upper:]' '[:lower:]')"
        tb="$(printf '%s' "$tb" | tr '[:upper:]' '[:lower:]')"
        case "${ta%/}/" in "${tb%/}/"*) return 0 ;; esac
        case "${tb%/}/" in "${ta%/}/"*) return 0 ;; esac
    fi
    ma="$(mount_target "${a:-/}")" || ma=""
    mb="$(mount_target "${b:-/}")" || mb=""
    if [ -n "$ma" ] && [ -n "$mb" ] && [ "${ma%%$'\t'*}" == "${mb%%$'\t'*}" ]; then
        pa="${ma#*$'\t'}"
        pb="${mb#*$'\t'}"
        pa="$(printf '%s' "${pa%/}" | tr '[:upper:]' '[:lower:]')"
        pb="$(printf '%s' "${pb%/}" | tr '[:upper:]' '[:lower:]')"
        case "$pa/" in "$pb/"*) return 0 ;; esac
        case "$pb/" in "$pa/"*) return 0 ;; esac
    fi
    return 1
}

# Prints the first active skills dir that resolves to the same dir as, or inside/around, another
# tool's skills dir (even if that tool is currently skipped) or the repo's ai_tools/skills source
# tree. Installing there would replace a copy with a self-link, delete another tool's entries (such
# as Claude Code's synced), or delete repo source files.
shared_skill_dir() {
    local active=() protected=() protected_reals=() dir other ra rb i
    while IFS= read -r dir; do
        active+=("$dir")
    done < <(skill_dirs)
    protected=("$AGENTS_SKILLS" "$CLAUDE_SKILLS" "$CLAUDE_BACKUP_SKILLS" "$GEMINI_SKILLS" "$DOTFILES_DIR/ai_tools/skills")
    for ((i = 0; i < ${#protected[@]}; i++)); do
        protected_reals[i]="$(resolve_skill_path "${protected[i]}")" || protected_reals[i]=""
    done
    for dir in "${active[@]}"; do
        ra="$(resolve_skill_path "$dir")" || continue
        for ((i = 0; i < ${#protected[@]}; i++)); do
            other="${protected[i]}"
            rb="${protected_reals[i]}"
            [ "$dir" != "$other" ] && [ -n "$rb" ] || continue
            if paths_overlap "$ra" "$rb"; then
                printf '%s and %s\n' "$(shown_dir "$dir")" "$(shown_dir "$other")"
                return 0
            fi
        done
    done
    return 1
}

# Print the first skills dir that is a symlink. The step removes what it didn't install there, so
# a link to another dir, such as the repo's ai_tools/skills, would lose that dir's files.
linked_skill_dir() {
    local dir
    while IFS= read -r dir; do
        [ -L "$dir" ] && echo "$dir" && return 0
    done < <(skill_dirs)
    return 1
}

# Print the path of each entry in the skills dirs that isn't a repo skill, one per line.
# Dot-entries, such as Claude Code's .trash or Finder's .DS_Store, aren't extra, and neither is
# synced in either account's skills dir, where Claude Code keeps the skills claude.ai syncs.
extra_skill_entries() {
    local dir entry
    while IFS= read -r dir; do
        [ -d "$dir" ] || continue
        while IFS= read -r entry; do
            case "$entry" in '' | .*) continue ;; esac
            if { [ "$dir" == "$CLAUDE_SKILLS" ] || [ "$dir" == "$CLAUDE_BACKUP_SKILLS" ]; } && [ "$entry" == synced ]; then
                continue
            fi
            case " ${SKILL_NAMES[*]-} " in
                *" $entry "*) ;;
                *) echo "$dir/$entry" ;;
            esac
        done < <(/bin/ls -A "$dir")
    done < <(skill_dirs)
}

shown() {
    # shellcheck disable=SC2088 # shown, not expanded
    printf '%s\n' "~/${1#"$HOME"/}"
}

install_skills() {
    echo "Installing skills..."
    local result=0 changed=false i name dir path linked shared
    load_repo_skills || result=1
    # Every entry would count as extra
    if [ ${#SKILL_NAMES[@]} -eq 0 ]; then
        echo "  Found no skills in ai_tools/skills, so left the skills dirs alone." >&2
        return 1
    fi
    if shared="$(shared_skill_dir)"; then
        echo "  $shared are one dir, or one is inside the other, through a symlink, so left them alone. Make them separate dirs." >&2
        return 1
    fi
    if linked="$(linked_skill_dir)"; then
        echo "  $(shown "$linked") is a symlink, so left the skills dirs alone, since the step removes what it didn't install there. Make it a real dir." >&2
        return 1
    fi
    claude_skills_on || echo "  CLAUDE_CONFIG_DIR is $CLAUDE_CONFIG_DIR, but setup assumes ~/.claude or ~/.claude-backup, so left Claude Code's skills alone."
    gemini_skills_on || echo "  GEMINI_HOME is $GEMINI_HOME, but setup assumes ~/.gemini, so left Antigravity's skills alone."
    while IFS= read -r dir; do
        mkdir -p "$dir" || return 1
    done < <(skill_dirs)
    for i in ${SKILL_NAMES[@]+"${!SKILL_NAMES[@]}"}; do
        name="${SKILL_NAMES[i]}"
        if ! skill_current "$i"; then
            changed=true
            if ! rm -rf "${AGENTS_SKILLS:?}/$name" || ! cp -R "${SKILL_DIRS[i]}" "$AGENTS_SKILLS/$name"; then
                echo "  Couldn't copy the $name skill to $(shown "$AGENTS_SKILLS/$name")." >&2
                result=1
                continue
            fi
            echo "  Copied the $name skill to $(shown "$AGENTS_SKILLS/$name")"
        fi
        while IFS= read -r dir; do
            skill_linked "$dir" "$name" && continue
            changed=true
            # ln -sfn would put the link inside a real directory there, rather than replace it
            if ! rm -rf "${dir:?}/$name" || ! ln -sfn "$AGENTS_SKILLS/$name" "$dir/$name"; then
                echo "  Couldn't link $(shown "$dir/$name") to the $name skill." >&2
                result=1
                continue
            fi
            echo "  Linked $(shown "$dir/$name") to the $name skill"
        done < <(linked_skill_dirs)
    done
    while IFS= read -r path; do
        [ -n "$path" ] || continue
        changed=true
        if rm -rf "$path"; then
            echo "  Removed $(shown "$path"), which isn't a skill in ai_tools/skills"
        else
            echo "  Couldn't remove $(shown "$path")." >&2
            result=1
        fi
    done <<< "$(extra_skill_entries)"
    "$changed" || echo "  Every skill is already installed and up to date."
    return "$result"
}

# Report each repo skill's copy and link, and each extra entry, for status
status_skills() {
    local i name problem path dir problems=false
    claude_skills_on || status_item skipped "Skills for Claude Code: CLAUDE_CONFIG_DIR is $CLAUDE_CONFIG_DIR, but setup assumes ~/.claude or ~/.claude-backup"
    gemini_skills_on || status_item skipped "Skills for Antigravity: GEMINI_HOME is $GEMINI_HOME, but setup assumes ~/.gemini"
    for i in ${SKILL_NAMES[@]+"${!SKILL_NAMES[@]}"}; do
        name="${SKILL_NAMES[i]}"
        problem=""
        if [ ! -d "$AGENTS_SKILLS/$name" ]; then
            problem="not installed"
        elif ! skill_current "$i"; then
            problem="differs from the repo"
        else
            while IFS= read -r dir; do
                if ! skill_linked "$dir" "$name"; then
                    problem="not linked from $(shown "$dir")"
                    break
                fi
            done < <(linked_skill_dirs)
        fi
        if [ -n "$problem" ]; then
            status_item missing "$name skill, $problem"
            problems=true
        fi
    done
    "$problems" || status_item ok "Every skill in ai_tools/skills, installed and up to date"
    while IFS= read -r path; do
        [ -z "$path" ] ||
            status_item missing "$(shown "$path"), which isn't a skill in ai_tools/skills; the step removes it"
    done <<< "$(extra_skill_entries)"
}

status() {
    local linked shared
    load_repo_skills 2>/dev/null ||
        status_item missing "Skill names in ai_tools/skills: one isn't lowercase letters, digits, and dashes, or two skills share one; run the step to see which"
    # As in install_skills, where every entry would count as extra
    if [ ${#SKILL_NAMES[@]} -eq 0 ]; then
        status_item missing "Skills in ai_tools/skills: found none, so the step leaves the skills dirs alone"
    elif shared="$(shared_skill_dir)"; then
        status_item missing "Skills dirs: $shared are one dir, or one is inside the other, through a symlink; make them separate dirs"
    elif linked="$(linked_skill_dir)"; then
        status_item missing "Skills dirs: $(shown "$linked") is a symlink, and the step removes what it didn't install there; make it a real dir"
    else
        status_skills
    fi
}

apply() {
    install_skills
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
