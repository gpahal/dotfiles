---
name: improve
description: Runs a bounded improvement loop for a measurable target, recurring mistakes or shorter agent instructions. Keeps verified gains and reports evidence.
argument-hint: "[goal] [scope, target and limits]"
---

Use the original request even without skill arguments. Resolve paths from this SKILL.md. With no task, including modifiers alone, first ask "What do you want to improve?" through the question tool. Offer a measurable result or a recurring problem, accept free text and wait. Retain any interview opt-out.

## Agree on one outcome

Inspect the repo safely. Apply the feature skill's [question rules](../feature/internal/questions.md) to the goal, allowed edits, protected behavior, measurement conditions, target, budget and stop rules. Ask only about consequential gaps. Apply the defaults below without reconfirming them. An attempt cap alone leaves the two-miss rule in place. A request for analysis or a plan ends with advice, without edits or a run. A bug report alone grants no edit permission. For a clear one-off fix follow feature without an interview. Stop here after that fix.

Resolve permissions before measuring, reading history or delegating. Even with no grilling require a checkable goal, bounded scope and safe verification. Load the method that fits.

- [Metric](internal/metric.md) for a numeric target.
- [Recurring mistakes](internal/patterns.md) for a retrospective or replay.
- [Agent instructions](internal/trim.md) for blind comparisons.
- For a simple pass condition, reproduce the failure and freeze the command, expected outcome and regression checks.

## Run now

1. Establish the baseline. Record the terms, assumptions and baseline once in the [run log](internal/run-log.md). Freeze the goal, evaluator, conditions, permitted files and protected checks. A change of target or evaluator requires fresh agreement and a new baseline. Never modify the active loop or scoring rules.
2. Stop on verified success, a blocker, two consecutive misses or five attempts, whichever comes first. Honor explicit limits in place of the corresponding defaults. Check remaining budget before each attempt. No minimum, scheduling or automatic restart.
3. Save a private copy of each affected path before the attempt, including modes, links and absent files. Preserve the index and user work. For overlap work in an isolated copy with the correct starting state. Stop on concurrent changes without overwriting them.
4. Try one change in the current repo. Rerun the evaluator and protected checks. Keep only verified gains over the last kept state. Reset misses on a gain. On a miss restore only this attempt's files, removing only its own additions. Verify the restoration. If a kept result fails final verification, withdraw the claim and restore its before-image when safe. Preserve evidence of interruptions and check it before resuming. Mark incomplete evaluations inconclusive, undo their changes if safe and stop. Log each attempt with evidence and repeat from step 2.

Recheck the final state. Leave gains local and uncommitted. For isolated work report its path and how to recover it without disturbing the original. Report the goal, baseline, final result, kept and rejected changes, stop reason and log path. Mark the outcome pass, fail or unverified. No implicit delivery.
