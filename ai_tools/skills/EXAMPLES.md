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

### Manage the project from here

Type the first line in the current conversation. Use `$manager` in Codex. Send each subsequent line as a separate message while work continues.

```text
/manager
Plan an inbox filter for reviews I owe. Show the empty state.
Meanwhile, try to get the tests under 30 seconds. Runner only, five attempts.
Exclude drafts from the filter.
```

The manager routes the correction to the inbox worker. It brings decisions back to you as they arise. It runs up to 10 independent jobs at once while memory and disk allow, queues the rest, and tells you when it hits a usage limit. Each worker can run up to three subagents of its own, with up to 25 agents in total. Memory, disk and host limits can lower both counts. Set your own limit in any message. Where user and host isolation rules allow, read-only jobs (such as chat-only research, inspections and read-only reviews) run in your checkout, where they see uncommitted work, while jobs that edit, build or test get their own worktree. Finished workers and clean checkouts can be reused when user rules and the host allow it. You can switch clients by releasing the role here, then invoking the skill there. The log follows linked worktrees. Worker sessions and permission prompts stay with their original host.

```text
/manager off
```

Until then the manager keeps its role through long threads, and a hook reminds it after context compaction. If it starts doing the work itself, invoke the skill again. Switching off releases the role and leaves jobs running. The next `/manager` picks up their results. You need a host that supports background workers, worktree isolation and completion alerts. Closed clients may miss alerts.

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
