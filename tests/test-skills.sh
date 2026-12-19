#!/bin/bash

# The skills step: it copies the repo's skills to ~/.agents/skills, links them from
# ~/.claude/skills, ~/.claude-backup/skills, and ~/.gemini/config/skills, and removes what it didn't
# install, but never through shared or linked dirs.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

AGENTS_DIR="$HOME/.agents/skills"
CLAUDE_DIR="$HOME/.claude/skills"
BACKUP_DIR="$HOME/.claude-backup/skills"
GEMINI_DIR="$HOME/.gemini/config/skills"
# A copy of the repo with made-up skills, so renaming a real one changes nothing here. The space in
# "dot files" catches unquoted paths.
FIXTURE="$SANDBOX/dot files"
mkdir -p "$FIXTURE/ai_tools/skills"
cp -R "$REPO_DIR/lib" "$FIXTURE/lib"
cp "$REPO_DIR/ai_tools/skills/install.sh" "$FIXTURE/ai_tools/skills/"
for skill in tools/alpha tools/beta notes/gamma; do
    mkdir -p "$FIXTURE/ai_tools/skills/$skill"
    printf -- '---\nname: %s\ndescription: A test skill.\n---\n' "${skill#*/}" > "$FIXTURE/ai_tools/skills/$skill/SKILL.md"
done
mkdir "$FIXTURE/ai_tools/skills/tools/beta/scripts"
printf '%s\n' '#!/bin/bash' 'echo run' > "$FIXTURE/ai_tools/skills/tools/beta/scripts/run.sh"
chmod +x "$FIXTURE/ai_tools/skills/tools/beta/scripts/run.sh"
STEP="$FIXTURE/ai_tools/skills/install.sh"
SRC="$FIXTURE/ai_tools/skills"

step() {
    run "$BASH" "$STEP"
}

step_status() {
    run "$BASH" "$STEP" --status
}

step
assert_eq 0 "$RUN_STATUS" "first run's status"
for name in alpha beta gamma; do
    [ -f "$AGENTS_DIR/$name/SKILL.md" ] || fail "the first run didn't copy $name"
    assert_eq "$AGENTS_DIR/$name" "$(readlink "$CLAUDE_DIR/$name")" "the link to $name"
    assert_eq "$AGENTS_DIR/$name" "$(readlink "$BACKUP_DIR/$name")" "the backup account's link to $name"
    assert_eq "$AGENTS_DIR/$name" "$(readlink "$GEMINI_DIR/$name")" "Antigravity's link to $name"
done
assert_contains "$RUN_OUTPUT" "Copied the alpha skill to ~/.agents/skills/alpha"
assert_contains "$RUN_OUTPUT" "Linked ~/.claude/skills/alpha to the alpha skill"
assert_contains "$RUN_OUTPUT" "Linked ~/.gemini/config/skills/alpha to the alpha skill"
[ -x "$AGENTS_DIR/beta/scripts/run.sh" ] || fail "run.sh isn't executable"
step_status
assert_eq 0 "$RUN_STATUS" "status after the first run"
assert_contains "$RUN_OUTPUT" "ok         Every skill in ai_tools/skills, installed and up to date"

before="$(/bin/ls -i "$AGENTS_DIR/alpha/SKILL.md")"
step
assert_eq 0 "$RUN_STATUS" "re-run's status"
assert_contains "$RUN_OUTPUT" "Every skill is already installed and up to date."
assert_eq "$before" "$(/bin/ls -i "$AGENTS_DIR/alpha/SKILL.md")" "alpha's copy after a re-run"

echo "drift" >> "$AGENTS_DIR/alpha/SKILL.md"
touch "$AGENTS_DIR/gamma/notes.md"
chmod -x "$AGENTS_DIR/beta/scripts/run.sh"
step_status
assert_eq 3 "$RUN_STATUS" "status with edited copies"
for name in alpha gamma beta; do
    assert_contains "$RUN_OUTPUT" "missing    $name skill, differs from the repo"
done
step
assert_eq 0 "$RUN_STATUS" "status after replacing edited copies"
assert_file_not_contains "$AGENTS_DIR/alpha/SKILL.md" "drift"
[ ! -e "$AGENTS_DIR/gamma/notes.md" ] || fail "the extra file in gamma's copy is still there"
[ -x "$AGENTS_DIR/beta/scripts/run.sh" ] || fail "the exec bit wasn't restored"
assert_not_contains "$RUN_OUTPUT" "Linked"

# A Python cache or .git isn't a difference, in the copy or the repo
mkdir -p "$AGENTS_DIR/beta/scripts/__pycache__" "$SRC/tools/beta/.git" "$AGENTS_DIR/alpha/.git"
touch "$AGENTS_DIR/beta/scripts/__pycache__/x.pyc" "$SRC/tools/beta/.git/HEAD"
touch "$AGENTS_DIR/alpha/.git/HEAD"
step_status
assert_eq 0 "$RUN_STATUS" "status with caches"
step
assert_contains "$RUN_OUTPUT" "already installed and up to date"
rm -rf "$SRC/tools/beta/.git"

# A missing link, a link elsewhere, or a real dir in its place is replaced by the link
rm -rf "$AGENTS_DIR/gamma"
rm "$CLAUDE_DIR/alpha"
ln -sfn "$SANDBOX" "$CLAUDE_DIR/beta"
step_status
assert_contains "$RUN_OUTPUT" "missing    gamma skill, not installed"
assert_contains "$RUN_OUTPUT" "missing    alpha skill, not linked from ~/.claude/skills"
assert_contains "$RUN_OUTPUT" "missing    beta skill, not linked from ~/.claude/skills"
step
rm "$CLAUDE_DIR/alpha"
mkdir "$CLAUDE_DIR/alpha"
touch "$CLAUDE_DIR/alpha/SKILL.md"
step
assert_eq 0 "$RUN_STATUS" "status after fixing the links"
for name in alpha beta gamma; do
    assert_eq "$AGENTS_DIR/$name" "$(readlink "$CLAUDE_DIR/$name")" "the link to $name after a fix"
done
[ ! -e "$AGENTS_DIR/alpha/alpha" ] || fail "the link went inside a directory"

# Entries that aren't repo skills: elsewhere, removed from the repo, dangling, stray
mkdir -p "$AGENTS_DIR/old-skill"
printf -- '---\nname: old-skill\n---\n' > "$AGENTS_DIR/old-skill/SKILL.md"
ln -s "$AGENTS_DIR/old-skill" "$CLAUDE_DIR/old-skill"
ln -s "$AGENTS_DIR/gone" "$CLAUDE_DIR/gone"
step_status
assert_eq 3 "$RUN_STATUS" "status with extra entries"
assert_contains "$RUN_OUTPUT" "missing    ~/.agents/skills/old-skill, which isn't a skill in ai_tools/skills; the step removes it"
assert_contains "$RUN_OUTPUT" "missing    ~/.claude/skills/gone, which isn't a skill in ai_tools/skills"
step
assert_eq 0 "$RUN_STATUS" "status after removing extra entries"
assert_contains "$RUN_OUTPUT" "Removed ~/.agents/skills/old-skill, which isn't a skill in ai_tools/skills"
for path in "$AGENTS_DIR/old-skill" "$CLAUDE_DIR/old-skill" "$CLAUDE_DIR/gone"; do
    [ ! -e "$path" ] && [ ! -L "$path" ] || fail "$path is still there"
done
[ -f "$AGENTS_DIR/alpha/SKILL.md" ] || fail "a repo skill was removed with the extra entries"
step_status
assert_eq 0 "$RUN_STATUS" "status after removing extra entries"

# Claude Code's own synced, and dot-entries in either dir, aren't extra
mkdir -p "$CLAUDE_DIR/synced/x" "$CLAUDE_DIR/.trash/y"
touch "$AGENTS_DIR/.DS_Store"
step_status
assert_eq 0 "$RUN_STATUS" "status with Claude Code's own entries and dot-entries"
assert_not_contains "$RUN_OUTPUT" "synced"
assert_not_contains "$RUN_OUTPUT" ".trash"
assert_not_contains "$RUN_OUTPUT" ".DS_Store"
step
assert_eq 0 "$RUN_STATUS" "a run with Claude Code's own entries and dot-entries"
[ -d "$CLAUDE_DIR/synced/x" ] && [ -d "$CLAUDE_DIR/.trash/y" ] || fail "the step removed Claude Code's own entries"
[ -e "$AGENTS_DIR/.DS_Store" ] || fail "the step removed a dot-entry from ~/.agents/skills"
rm -rf "$CLAUDE_DIR/synced" "$CLAUDE_DIR/.trash" "$AGENTS_DIR/.DS_Store"

# Dirs that are one, through a symlink either way or nesting, fail before any change
mv "$CLAUDE_DIR" "$SANDBOX/claude-skills"
for target in "$AGENTS_DIR" "$AGENTS_DIR/alpha"; do
    ln -s "$target" "$CLAUDE_DIR"
    before="$(cd "$AGENTS_DIR" && /bin/ls -lAR)"
    step
    assert_eq 1 "$RUN_STATUS" "a run with ~/.claude/skills linked to $target"
    assert_contains "$RUN_OUTPUT" "are one dir, or one is inside the other"
    assert_eq "$before" "$(cd "$AGENTS_DIR" && /bin/ls -lAR)" "the Codex skills dir after a run with shared dirs"
    step_status
    assert_eq 3 "$RUN_STATUS" "status with ~/.claude/skills linked to $target"
    assert_contains "$RUN_OUTPUT" "missing    Skills dirs: ~/.agents/skills and ~/.claude/skills are one dir"
    assert_not_contains "$RUN_OUTPUT" "ok "
    rm "$CLAUDE_DIR"
done
mv "$AGENTS_DIR" "$SANDBOX/agents-skills"
mv "$SANDBOX/claude-skills" "$CLAUDE_DIR"
ln -s "$CLAUDE_DIR" "$AGENTS_DIR"
step
assert_eq 1 "$RUN_STATUS" "a run with ~/.agents/skills linked to ~/.claude/skills"
assert_contains "$RUN_OUTPUT" "are one dir, or one is inside the other"
rm "$AGENTS_DIR"
mv "$SANDBOX/agents-skills" "$AGENTS_DIR"
step_status
assert_eq 0 "$RUN_STATUS" "status with separate dirs again"

# A skills dir linked elsewhere, such as the repo's skills, keeps that dir's files
mv "$CLAUDE_DIR" "$SANDBOX/claude-skills"
mkdir -p "$SANDBOX/elsewhere"
touch "$SANDBOX/elsewhere/keep"
ln -s "$SANDBOX/elsewhere" "$CLAUDE_DIR"
step
assert_eq 1 "$RUN_STATUS" "a run with ~/.claude/skills linked elsewhere"
assert_contains "$RUN_OUTPUT" "skills is a symlink, so left the skills dirs alone"
[ "$(/bin/ls -A "$SANDBOX/elsewhere")" == keep ] || fail "the step changed the linked dir: $(/bin/ls -A "$SANDBOX/elsewhere")"
step_status
assert_eq 3 "$RUN_STATUS" "status with ~/.claude/skills linked elsewhere"
assert_contains "$RUN_OUTPUT" "skills is a symlink, and the step removes what it didn't install there"
rm "$CLAUDE_DIR"
mv "$SANDBOX/claude-skills" "$CLAUDE_DIR"

# The backup account's dir gets its links back and loses its extra entries, but keeps its synced,
# also from a session on the backup account
mkdir -p "$BACKUP_DIR/synced/x"
ln -s "$AGENTS_DIR/gone" "$BACKUP_DIR/gone"
rm "$BACKUP_DIR/alpha"
step_status
assert_eq 3 "$RUN_STATUS" "status with the backup account's dir out of date"
assert_contains "$RUN_OUTPUT" "missing    alpha skill, not linked from ~/.claude-backup/skills"
assert_contains "$RUN_OUTPUT" "missing    ~/.claude-backup/skills/gone, which isn't a skill in ai_tools/skills"
assert_not_contains "$RUN_OUTPUT" "synced"
export CLAUDE_CONFIG_DIR="$HOME/.claude-backup"
step
unset CLAUDE_CONFIG_DIR
assert_eq 0 "$RUN_STATUS" "a run from a session on the backup account"
assert_contains "$RUN_OUTPUT" "Linked ~/.claude-backup/skills/alpha to the alpha skill"
assert_eq "$AGENTS_DIR/alpha" "$(readlink "$BACKUP_DIR/alpha")" "the backup account's link to alpha after a fix"
[ ! -L "$BACKUP_DIR/gone" ] || fail "the backup account's extra entry is still there"
[ -d "$BACKUP_DIR/synced/x" ] || fail "the step removed the backup account's synced"
rm -rf "$BACKUP_DIR/synced"

# The backup account's dir, linked to the Codex one, fails before any change too
mv "$BACKUP_DIR" "$SANDBOX/backup-skills"
ln -s "$AGENTS_DIR" "$BACKUP_DIR"
step
assert_eq 1 "$RUN_STATUS" "a run with ~/.claude-backup/skills linked to ~/.agents/skills"
assert_contains "$RUN_OUTPUT" "agents/skills and ~/.claude-backup/skills are one dir"
rm "$BACKUP_DIR"
mv "$SANDBOX/backup-skills" "$BACKUP_DIR"

# Antigravity's dir gets its links back, loses extra entries (including a stray synced),
# refuses symlinks to ~/.agents/skills, works from a T3 Code Antigravity session, and stays
# untouched when GEMINI_HOME is elsewhere
mkdir -p "$GEMINI_DIR/synced" "$HOME/.t3/userdata/providers/antigravity/profile"
rm "$GEMINI_DIR/alpha"
export GEMINI_HOME="$HOME/.t3/userdata/providers/antigravity/profile"
step_status
assert_eq 3 "$RUN_STATUS" "status with Antigravity's dir out of date"
assert_contains "$RUN_OUTPUT" "missing    alpha skill, not linked from ~/.gemini/config/skills"
assert_contains "$RUN_OUTPUT" "missing    ~/.gemini/config/skills/synced, which isn't a skill in ai_tools/skills"
step
unset GEMINI_HOME
assert_eq 0 "$RUN_STATUS" "status after fixing Antigravity's dir from a T3 Antigravity session"
assert_eq "$AGENTS_DIR/alpha" "$(readlink "$GEMINI_DIR/alpha")" "Antigravity's link to alpha after a fix"
[ ! -e "$GEMINI_DIR/synced" ] || fail "a stray synced in ~/.gemini/config/skills wasn't removed"
mv "$GEMINI_DIR" "$SANDBOX/gemini-skills"
ln -s "$AGENTS_DIR" "$GEMINI_DIR"
step
assert_eq 1 "$RUN_STATUS" "a run with ~/.gemini/config/skills linked to ~/.agents/skills"
assert_contains "$RUN_OUTPUT" "agents/skills and ~/.gemini/config/skills are one dir"
rm "$GEMINI_DIR"
mv "$SANDBOX/gemini-skills" "$GEMINI_DIR"
# Parent-dir alias (~/.gemini/config -> ~/.claude) must not let Gemini cleanup delete Claude's
# synced, even when CLAUDE_CONFIG_DIR disables Claude installation
mkdir -p "$CLAUDE_DIR/synced/keep"
mv "$HOME/.gemini/config" "$SANDBOX/gemini-config"
ln -s "$HOME/.claude" "$HOME/.gemini/config"
step
assert_eq 1 "$RUN_STATUS" "a run with ~/.gemini/config linked to ~/.claude"
assert_contains "$RUN_OUTPUT" "claude/skills and ~/.gemini/config/skills are one dir"
[ -d "$CLAUDE_DIR/synced/keep" ] || fail "parent-dir alias deleted Claude's synced dir"
step_status
assert_eq 3 "$RUN_STATUS" "status with ~/.gemini/config linked to ~/.claude"
assert_contains "$RUN_OUTPUT" "missing    Skills dirs: ~/.claude/skills and ~/.gemini/config/skills are one dir"
export CLAUDE_CONFIG_DIR="$SANDBOX/claude-config"
step
assert_eq 1 "$RUN_STATUS" "a run with ~/.gemini/config -> ~/.claude and CLAUDE_CONFIG_DIR elsewhere"
assert_contains "$RUN_OUTPUT" "gemini/config/skills and ~/.claude/skills are one dir"
[ -d "$CLAUDE_DIR/synced/keep" ] || fail "parent-dir alias deleted Claude's synced dir when Claude was skipped"
unset CLAUDE_CONFIG_DIR
rm "$HOME/.gemini/config"
# Parent-dir alias pointing at the repo's ai_tools must not delete repo source entries
ln -s "$FIXTURE/ai_tools" "$HOME/.gemini/config"
step
assert_eq 1 "$RUN_STATUS" "a run with ~/.gemini/config linked to repo ai_tools"
assert_contains "$RUN_OUTPUT" "gemini/config/skills and ai_tools/skills are one dir"
[ -f "$SRC/tools/alpha/SKILL.md" ] || fail "parent-dir alias deleted repo source skills"
rm "$HOME/.gemini/config"
# On case-insensitive volumes (such as macOS APFS), a differently cased repo alias must also fail;
# verify -ef overlap matching directly on every OS (exact, ancestor, and missing-tail cases)
if [ "$FIXTURE/AI_TOOLS" -ef "$FIXTURE/ai_tools" ]; then
    ln -s "$FIXTURE/AI_TOOLS" "$HOME/.gemini/config"
    step
    assert_eq 1 "$RUN_STATUS" "a run with ~/.gemini/config linked to repo AI_TOOLS (case alias)"
    assert_contains "$RUN_OUTPUT" "gemini/config/skills and ai_tools/skills are one dir"
    [ -f "$SRC/tools/alpha/SKILL.md" ] || fail "case-alias parent link deleted repo source skills"
    rm "$HOME/.gemini/config"
fi
ln -s "$FIXTURE/ai_tools" "$SANDBOX/alias-tools"
(
    load_script ai_tools/skills/install.sh
    paths_overlap "$SANDBOX/alias-tools/skills" "$FIXTURE/ai_tools/skills" || exit 1
    paths_overlap "$SANDBOX/alias-tools/skills/nested" "$FIXTURE/ai_tools/skills" || exit 1
    paths_overlap "$FIXTURE/ai_tools/skills" "$SANDBOX/alias-tools/skills/nested" || exit 1
    paths_overlap "$SANDBOX/alias-tools/missing/skills" "$FIXTURE/ai_tools/missing/skills" || exit 1
    paths_overlap "$SANDBOX/alias-tools/MISSING/skills" "$FIXTURE/ai_tools/missing/skills" || exit 1
    ! paths_overlap "$SANDBOX/alias-tools/other" "$FIXTURE/ai_tools/skills" || exit 1
) || fail "paths_overlap -ef and case-folded tail checks failed"
rm "$SANDBOX/alias-tools"
# Fresh-install parent-dir alias (~/.gemini/config -> ~/.agents) before ~/.agents itself exists
mv "$HOME/.agents" "$SANDBOX/agents-saved"
for target in "$HOME/.agents" ../.agents; do
    ln -s "$target" "$HOME/.gemini/config"
    step
    assert_eq 1 "$RUN_STATUS" "a fresh run with ~/.gemini/config -> $target before ~/.agents exists"
    assert_contains "$RUN_OUTPUT" "agents/skills and ~/.gemini/config/skills are one dir"
    [ ! -e "$HOME/.agents" ] || fail "fresh-install alias ($target) created ~/.agents before failing"
    step_status
    assert_eq 3 "$RUN_STATUS" "status with dangling ~/.gemini/config -> $target"
    assert_contains "$RUN_OUTPUT" "missing    Skills dirs: ~/.agents/skills and ~/.gemini/config/skills are one dir"
    rm "$HOME/.gemini/config"
done
# Dangling relative symlink under a symlinked ancestor (~/.gemini -> ~/cfg/gemini, config -> ../../.agents)
mv "$HOME/.gemini" "$SANDBOX/gemini-dir-saved"
mkdir -p "$HOME/cfg/gemini"
ln -s "$HOME/cfg/gemini" "$HOME/.gemini"
ln -s ../../.agents "$HOME/cfg/gemini/config"
step
assert_eq 1 "$RUN_STATUS" "a fresh run with symlinked ~/.gemini and dangling config -> ../../.agents"
assert_contains "$RUN_OUTPUT" "agents/skills and ~/.gemini/config/skills are one dir"
[ ! -e "$HOME/.agents" ] || fail "symlinked-ancestor alias created ~/.agents before failing"
step_status
assert_eq 3 "$RUN_STATUS" "status with symlinked ~/.gemini and dangling config -> ../../.agents"
assert_contains "$RUN_OUTPUT" "missing    Skills dirs: ~/.agents/skills and ~/.gemini/config/skills are one dir"
rm -rf "$HOME/.gemini" "$HOME/cfg"
mv "$SANDBOX/gemini-dir-saved" "$HOME/.gemini"
mv "$SANDBOX/agents-saved" "$HOME/.agents"
mv "$SANDBOX/gemini-config" "$HOME/.gemini/config"
rm -rf "$CLAUDE_DIR/synced"
# Linux mountinfo bind-mount overlap (nested repo dir mounted onto ~/.gemini/config/skills)
real_gemini="$(cd -P "$GEMINI_DIR" && pwd -P)"
real_src="$(cd -P "$SRC" && pwd -P)"
esc_gemini="${real_gemini// /\\040}"
esc_src="${real_src// /\\040}"
printf '%s\n' \
    "1 0 8:1 / / rw - ext4 /dev/sda1 rw" \
    "2 1 8:1 $esc_src/tools $esc_gemini rw - ext4 /dev/sda1 rw" > "$SANDBOX/mountinfo"
export DOTFILES_MOUNTINFO="$SANDBOX/mountinfo"
step
assert_eq 1 "$RUN_STATUS" "a run with a nested repo dir bind-mounted onto ~/.gemini/config/skills"
assert_contains "$RUN_OUTPUT" "gemini/config/skills and ai_tools/skills are one dir"
[ -f "$SRC/tools/alpha/SKILL.md" ] || fail "nested bind mount deleted repo source skills"
printf '%s\n' \
    "1 0 8:1 / / rw - ext4 /dev/sda1 rw" \
    "2 1 8:2 /isolated $esc_gemini rw - ext4 /dev/sda2 rw" > "$SANDBOX/mountinfo"
step_status
assert_eq 0 "$RUN_STATUS" "status with an unrelated mount on a different device"
unset DOTFILES_MOUNTINFO
rm -f "$SANDBOX/mountinfo"

# With CLAUDE_CONFIG_DIR or GEMINI_HOME elsewhere, only that tool's skills dir is left alone
rm -rf "$AGENTS_DIR" "$CLAUDE_DIR" "$GEMINI_DIR"
mkdir -p "$CLAUDE_DIR/mine" "$GEMINI_DIR/mine"
export CLAUDE_CONFIG_DIR="$SANDBOX/claude-config"
export GEMINI_HOME="$SANDBOX/gemini-home"
step
assert_eq 0 "$RUN_STATUS" "status with CLAUDE_CONFIG_DIR and GEMINI_HOME set"
assert_contains "$RUN_OUTPUT" "so left Claude Code's skills alone"
assert_contains "$RUN_OUTPUT" "so left Antigravity's skills alone"
[ -f "$AGENTS_DIR/alpha/SKILL.md" ] || fail "alpha wasn't installed for Codex"
assert_eq "mine" "$(/bin/ls -A "$CLAUDE_DIR")" "Claude Code's skills dir with CLAUDE_CONFIG_DIR set"
assert_eq "mine" "$(/bin/ls -A "$GEMINI_DIR")" "Antigravity's skills dir with GEMINI_HOME set"
step_status
assert_eq 0 "$RUN_STATUS" "status with CLAUDE_CONFIG_DIR and GEMINI_HOME set"
assert_contains "$RUN_OUTPUT" "skipped    Skills for Claude Code: CLAUDE_CONFIG_DIR is $CLAUDE_CONFIG_DIR"
assert_contains "$RUN_OUTPUT" "skipped    Skills for Antigravity: GEMINI_HOME is $GEMINI_HOME"
unset CLAUDE_CONFIG_DIR GEMINI_HOME
rm -rf "$CLAUDE_DIR/mine" "$GEMINI_DIR/mine"
step

mkdir -p "$SRC/notes/bad"
printf -- '---\nname: ../bad\n---\n' > "$SRC/notes/bad/SKILL.md"
echo "drift" >> "$AGENTS_DIR/gamma/SKILL.md"
step
assert_eq 1 "$RUN_STATUS" "status with a bad skill name"
assert_contains "$RUN_OUTPUT" "names its skill '../bad'"
assert_file_not_contains "$AGENTS_DIR/gamma/SKILL.md" "drift"
[ ! -e "$HOME/.agents/bad" ] || fail "a bad skill name escaped the skills dir"
step_status
assert_eq 3 "$RUN_STATUS" "status with a bad skill name"
assert_contains "$RUN_OUTPUT" "one isn't lowercase letters, digits, and dashes"
rm -rf "$SRC/notes/bad"

# Otherwise each run would install one over the other
mkdir -p "$SRC/notes/zz-gamma"
printf -- '---\nname: gamma\n---\ncopy\n' > "$SRC/notes/zz-gamma/SKILL.md"
step
assert_eq 1 "$RUN_STATUS" "status with two skills named gamma"
assert_contains "$RUN_OUTPUT" "ai_tools/skills/notes/zz-gamma/SKILL.md names the skill 'gamma', as ai_tools/skills/notes/gamma/SKILL.md does; skipping it."
assert_file_not_contains "$AGENTS_DIR/gamma/SKILL.md" "copy"
step_status
assert_contains "$RUN_OUTPUT" "Skill names in ai_tools/skills"
rm -rf "$SRC/notes/zz-gamma"

# Without any repo skill every entry would count as extra
mv "$SRC" "$SANDBOX/skills"
mkdir -p "$SRC"
cp "$SANDBOX/skills/install.sh" "$SRC/"
step
assert_eq 1 "$RUN_STATUS" "status without repo skills"
assert_contains "$RUN_OUTPUT" "Found no skills in ai_tools/skills"
[ -f "$AGENTS_DIR/alpha/SKILL.md" ] || fail "the step removed skills when the repo had none"
step_status
assert_eq 3 "$RUN_STATUS" "status without repo skills"
assert_contains "$RUN_OUTPUT" "missing    Skills in ai_tools/skills: found none"
assert_not_contains "$RUN_OUTPUT" "ok "
assert_not_contains "$RUN_OUTPUT" "which isn't a skill"
test_done
