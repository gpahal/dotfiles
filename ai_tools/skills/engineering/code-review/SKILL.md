---
name: code-review
description: Reviews a diff, PR, commit, or set of files for bugs, checks each finding, and reports them ranked. Use when the user asks to review code, a branch, a PR, or uncommitted work, or to find bugs before merging.
argument-hint: "[deep] [scope] [--proof] [--fix] [--comment]"
---

# Code review

Find the defects a careful maintainer would fix in this change, and report the ones you can show.

## What to review

Work out the scope with [`references/scope.md`](references/scope.md). Work out what the change is for from the PR, the commit messages, a spec or tickets under `.scratch/`, and the conversation.

## How to review

By default, do this yourself in one careful pass. Go **deep** when the user says `deep`, or when the change is large or touches code where a bug is costly or silent: concurrency, auth, persistence and migrations, money, public APIs. Going deep means splitting the hunt across parallel read-only sub-agents in whatever way suits the change, then giving the findings to a fresh sub-agent that tries to disprove each one.

Hold the change to its rule files (`references/scope.md` _Rule files_), and cite the rule's `file:line` in any finding that rests on one. Done when you have read every hunk with the code it calls and is called by, and listed every finding the author would fix, not only the first.

## Report

Start with the scope line. List the findings you can reproduce first, then the rest, each group most serious first. For each one give the `file:line`, how it happens, what goes wrong, for a bug the command or test that would show it, and a fix when you have one. Say which findings should block the merge. If there are none, write `No findings.`

End with a verdict: is the change safe to merge, and why. Add what you couldn't check.

If your tools include a findings-report tool, such as Claude Code's `ReportFindings`, report the findings through one call to it instead of printing them.

## Proof mode

With `--proof`, follow [`references/proof.md`](references/proof.md) and report in its shape. You are the reviewer: run your repros in a worktree of your own, never in the user's checkout. Going deep, give each sub-agent its own worktree and the proof brief.

## Fix and comment

With `--fix`, after the report, fix each finding you stand behind with the smallest change that removes it. Run the tests that cover what you changed, report what you fixed and what you left, and leave the changes uncommitted. A PR that isn't checked out can't be fixed in place: say so.

With `--comment` on a PR, post one review with every finding as an inline comment on the PR head: `pull_request_review` with `verdict: "comment"` in T3 Code, otherwise `gh api repos/{owner}/{repo}/pulls/<n>/reviews --method POST --input <file>`. GitHub rejects the whole review if one comment's line is outside the hunks of `gh pr diff <n>`, so check each line against that diff and put any finding that doesn't fit into the review body.
