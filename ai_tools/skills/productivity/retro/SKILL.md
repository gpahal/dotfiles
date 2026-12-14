---
name: retro
description: "Finds what slowed agents down or went wrong, in this session or over a date range, and fixes each class of mistake at the highest level that works."
disable-model-invocation: true
argument-hint: "[range, such as last two weeks]"
---

# Retro

Change the repo so the next agent doesn't repeat this session's mistakes. Assume every agent sees only the files it opened, copies the nearest example, and takes the shortest path that passes.

## Gather

With no argument, read this session: the conversation, and for turns compacted out of it, this session's transcript, found as below.

With a range ("last two weeks"), also read this repo's saved transcripts from every account, and its record over the range: commits, reverts, review comments, and comments explaining a workaround. Find the transcripts this way:

- **Paths.** This repo's sessions ran in the main checkout and in every worktree, so list them with `git worktree list`. Worktrees since removed count too, so also note each worktree's parent directory.
- **Claude Code.** Every config directory: `~/.claude`, each `~/.claude-*` directory that has a `projects/` folder, and `$CLAUDE_CONFIG_DIR`. A session lives in `projects/<slug>/<session-id>.jsonl`, where `<slug>` is the checkout's absolute path with each `/` and `.` turned into `-`. Take each folder whose slug is a listed checkout's, or starts with a parent directory's slug followed by `-`.
- **Codex.** `~/.codex` and `$CODEX_HOME`, under `sessions/<yyyy>/<mm>/<dd>/rollout-*.jsonl`. Sessions aren't grouped by repo: each file's first line is a `session_meta` record, and its `.payload.cwd` says where the session ran. Take the files whose `cwd` is a listed checkout or under a parent directory.

Transcripts are large. Search them first for corrections from the user, errors and failed commands, the same command run again and again, and edits later undone. Then read only the stretches around the hits. Claude Code deletes transcripts after 90 days (`cleanupPeriodDays`), so say which part of the range, and which account, you couldn't read.

## Find the classes

Look for:

- **Navigation**: the agent took a long time to find a file or a fact.
- **Missed checks**: a mistake a lint, type, or test could have caught. Read the repo's own check command and CI first. A check that exists but isn't run is the finding.
- **Missed in review**: a mistake that got through review.
- **Rules in prose**: an instruction line that a check could enforce.
- **Tool economy**: an expensive tool call or command that a cheaper one would replace.
- **No-ops**: an instruction that changed nothing the agent did.
- **Blind spots**: information the agent needed and couldn't reach, such as server logs or a service's state.

Group what you find into classes of mistake. Over a range, a class counts once it has happened twice. Cite each occurrence: a transcript file and time, a commit SHA, or a review comment.

## Fix at the highest level

Fix each class at the first level that works:

1. **Structure.** One owner for each piece of state and one supported way to do each task. Delete the old way and dead code an agent would copy.
2. **Types or lint.** A lint's error names the file, type, or function to use instead. When the pattern is already common, fail only on new cases.
3. **A test** of the behavior.
4. **A hook.**
5. **A line of docs**, only for a judgment call. A judgment call that review missed goes in the rules review reads.

A mechanical violation gets a check, never prose.

## Apply

Rank the classes by severity. Ask which fixes to apply through the question tool (Claude Code's `AskUserQuestion`, Codex's `request_user_input`), as multi-select questions of up to 4 fixes each, most severe first. Each option names the class, the level, and what the fix costs. Without the tool, ask in text.

Apply the chosen fixes, loading the write-agent-docs skill before you write a line of docs. Show each new check failing on the real past mistake, then passing. Leave the changes uncommitted.

Edit only this repo. A fix that belongs in the user's global setup, such as a skill or their user instructions, goes under its own heading in the report, with the file and the exact text to add. Don't apply it.

## Report

For each class: its evidence, the level you picked and why a higher one didn't work, and whether you applied it, with the failing-then-passing run. Then the global fixes, then what you couldn't read.
