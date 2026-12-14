---
name: autopilot
description: "Drives a task to a checkable done condition while you're away, one small verified change at a time, on its own branch and worktree, and keeps a run log to audit."
disable-model-invocation: true
argument-hint: "<task and done condition> [target number] [limits] [then ship|then land]"
---

# Autopilot

Work the user's task until its done condition holds. The user isn't watching, so the run log is how they audit the run afterwards.

## Before the first step

1. **State the done condition** as something checkable: a command that passes, a number that reaches a target, a reproduction that stops failing. Take it from the user's message. If it has none, derive one and log it as an assumption. Never relax the condition to declare success.
2. **Make the branch.** Pick a short task slug, and create branch `autopilot/<task-slug>` from the current branch in its own worktree: `git wt add autopilot/<task-slug> <base>`, which prints the worktree's path. If `git wt` isn't installed, run `git worktree add -b autopilot/<task-slug> <path> <base>`, with the path the build skill (`../build/SKILL.md`) gives. Run every command and make every commit in that worktree.
3. **Open the run log** that [`references/run-log.md`](references/run-log.md) describes, and log the done condition, the base, and the limits.
4. **If the condition is a number to improve**, build the measurement as one repeatable command, and show that it tells a good case from a bad one. Make it print a count of the work it did, so a change that skips work can't pass as an improvement. Then freeze it: no later step changes it. Record the baseline as the median of 3 runs, and a green run of the **regression gate**, the tests that must keep passing. The run ends only once the number reaches the target and at least 10 attempts are done, or the user's minimum.

## Each step

Make the smallest change the evidence supports, and check it against the done condition. If the check moved toward done, commit the change and log it `kept`. A number moves only when it beats the baseline's run-to-run spread, with the work count unchanged and the regression gate green. If not, revert it in full and log it `reverted`, even when it might help later.

After several steps in a row that don't move the check, change approach instead of stopping: try a different mechanism, read the code again, or combine near misses. Stop only at a real dead end, and log why it is one.

Fix what blocks the condition, such as a flaky check or broken tooling, as its own step. Log anything else you find as a follow-up.

## Limits

Stop at 50 steps or 12 hours, whichever comes first. A number in the user's message overrides either. A step is one change checked against the condition, kept or reverted.

## Git and questions

Commit each kept step on the autopilot branch. Never push or open a PR. If the user's message ends with "then ship" or "then land", and the done condition holds, hand the branch to that skill, read from [`../ship/SKILL.md`](../ship/SKILL.md) or [`../land/SKILL.md`](../land/SKILL.md), which push it and open the PR.

Ask the user only before an irreversible action, or for a true preference call that no experiment can settle. Ask through the question tool, with 2 to 4 options, your recommendation first, each saying what it does and what it costs. Decide everything else, and log it.

## Report

Report the done condition and whether it holds, the steps run (kept and reverted), the baseline and final number if there is one, the branch and worktree path, the run log's path, the dead ends, and the follow-ups. Suggest the decisions skill to audit the run.
