# Skill examples

Use plain language or type `/name` in Claude Code and `$name` in Codex. Send each message separately.

## Feature

Start empty or include the idea in the first message.

```text
/feature
```

The agent asks what you want to build. Describe the outcome.

```text
Plan a Needs me filter in the PR inbox. I want to see reviews I owe.
```

If asked about drafts, answer once. Check the sketch, including what happens when the queue is empty.

```text
Exclude drafts and completed reviews.
Build it.
```

Expect a local change and evidence for each goal. These are separate shortcuts for planning, resuming a saved plan and fixing a clear bug.

```text
/feature Plan a filter for outstanding reviews, no grilling
/feature build pr-inbox
/feature Fix the filter showing drafts. Only non-draft PRs awaiting my review should appear.
```

## Improve

Start with one goal. The agent checks what it can measure and asks only about missing limits that matter.

```text
/improve Speed up the tests.
```

Give the target and what must stay the same.

```text
Get the median under 30 seconds on this machine. Keep every check. Only edit the runner. Five attempts max.
```

The run starts now. You get the baseline, final measurement, kept changes, stop reason and log path. Nothing runs later. You can also ask for a retrospective or a shorter instruction file.

```text
/improve Find repeated failures in this week's repo sessions. Report only.
/improve Shorten AGENTS.md with blind comparisons. Ask before using another provider.
```

## Code review

Start with one read-only pass. You'll get the scope, findings, evidence and gaps.

```text
/code-review uncommitted
```

For a consequential change, ask independent reviewers to verify each fix. This sends trusted inputs to two reviewers from companies other than your agent's and leaves fixes local.

```text
/code-review --council --loop --fix since main
```

Use `--loop` alone for one other model family. Add `--proof` to require guarded reproductions. To post findings on a PR, ask explicitly.

```text
/code-review deep #482 --comment
```

## Deliver

Start with a read-only question if you just want an assessment.

```text
Is this ready to ship?
```

When you're ready to publish, the next message authorizes commits, review with fixes, push, opening the PR and monitoring it. Expect a link, check results and any remaining blocker.

```text
/deliver
```

To authorize a squash merge once the gates pass, use this instead.

```text
/deliver --merge
```

## Utilities

### A manager for one area

In a T3 Code thread on the desktop, type the first line. Use `$manager` in Codex. Send the others whenever you like, while work goes on.

```text
/manager camera
Fix the flicker at start, and find out if we can read two cameras at once.
From now on, never touch the old camera.
Do the two cameras first.
What's running, and when is it done?
```

It writes down each request, asks its questions in the chat, and starts agents. A panel beside the chat shows what each one does and how long it still takes. You get one message for each finished request, with what changed and how it was checked. `/catch-up` tells you what you missed.

```text
/manager off
```

If work is open, it asks whether to finish or cancel it. `/manager camera` in any thread brings the manager back with its rules and notes. [hq](../README.md#hq) has the details.

### Individual tools

Use each independently. Opening a PR stops after publication. Watching a PR alone never starts full delivery.

```text
/research does Postgres 17 logical replication copy sequences?
/grill my plan to move sessions from cookies to tokens
/internal-compare-solutions 3 design the cache key format
/internal-tdd add retry with backoff to the upload client
/internal-spec-check .scratch/rate-limiter/SPEC.md
/internal-open-pr
/internal-babysit-pr #482
/diagnose checkout sometimes returns a 500 after the deploy
/why does the upload client retry 7 times?
/internal-fix-docs since main
/internal-walkthrough set up Stripe keys and the CI secrets for this repo
/internal-write-docs write the README section for the new export command
/internal-unslop the PR description
/internal-write-agent-docs tighten AGENTS.md
/catch-up
/internal-simplify-explanation
/internal-audit-decisions since the last commit
/handoff the migration is half done, next session finishes the backfill
```
