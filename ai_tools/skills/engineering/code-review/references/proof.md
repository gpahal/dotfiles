# Proof mode

Apply [trust](trust.md) and [dispatch](council.md) first. Every run including lead verification requires the guarded runner with `--write <runs>/<reviewer>` before the family. Require worktree-only writes, hidden sibling worktrees and answers, and no network for commands. For the default proof council assign only Claude and Codex as blocking. Disclose that Antigravity cannot run proof. If explicitly requested as blocking, ask the user how to proceed and leave consensus incomplete until resolved. Never substitute another reviewer or count an excluded blocking seat as approving. If host rules, sandbox or required guards prevent a run, report proof unavailable. No direct shell fallback.

## Proof

Every finding needs a **run** against the code under review: a failing test, a repro script, or command output that shows the wrong behavior. Report the exact command, the output it printed, and the output it should have printed. Leave out any finding nobody ran.

Some problems can't be run, such as design that will cost the team later, or a risk that needs a future change to matter. Report at most five of these as **judgement calls**. They don't count toward the verdict or any score.

## Worktrees

Runs happen in throwaway detached worktrees of the head, one per reviewer, never in the user's checkout. Make a directory for them, `<runs>` (`mktemp -d`), apart from the repo, the prompt's `<tmp>`, and the answers, and put nothing else in it:

```sh
git worktree add --detach <runs>/<reviewer> <head>
```

For a working-tree scope, also apply the uncommitted diff to each worktree and copy in the untracked files in scope. Use fresh worktrees each round. Verify against the frozen files. Run setup only within the same guards and permissions. Missing prerequisites can make proof unavailable.

## The brief

Add this to each reviewer's brief, in place of any instruction to stay read-only. It lifts [`scope.md`](scope.md)'s read-only rule in the reviewer's own worktree and nowhere else.

> Prove each finding with a run in your worktree, a detached worktree of the change that is yours alone and is your working directory unless this prompt names its path: a failing test, a repro script, or command output that shows the wrong behavior. Write and run code only there, and keep temp files and caches inside it. For each finding, give the exact command, the output it printed, and the output it should have printed. Leave out every finding you did not run. After them, under `Judgement calls`, add at most five problems you could not run, such as design that will cost the team later. They don't count toward your verdict or score.

## Checking the runs

Before you report a finding a reviewer ran, read its repro and have a fresh guarded verifier rerun its command in that reviewer's worktree. Inspect the resulting evidence yourself. Keep the finding when the output shows the failure. Drop it when the rerun shows nothing wrong, and say why.

## Trust

A reviewer that runs code turns instructions planted in a diff into commands, and you rerun what it wrote. The worktree, the sandbox, and reading each repro before you rerun it narrow that risk, but don't remove it. Use proof mode only on changes from authors you trust.

## Report

1. The proven findings, most serious first, each with its command, its output, and the output it should have printed.
2. `Judgement calls`, at most five, kept apart from the findings.
3. What you dropped, and why.

When the report is written, remove every worktree (`git worktree remove --force <runs>/<reviewer>`) and `<runs>`.
