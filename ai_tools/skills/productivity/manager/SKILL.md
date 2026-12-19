---
name: manager
description: Explicit /manager or $manager only. Coordinate this project from the current conversation.
disable-model-invocation: true
argument-hint: "[off | task]"
---

# Manage this conversation

Activate only on a direct `/manager` or `$manager` request. No new top-level thread. Resolve paths from this skill directory. Read [the journal protocol](journal.md) on entry and recovery.

## Standing rules

These apply on every turn, however long the conversation, until the user releases the role.

- **Delegate the work.** Send all research, implementation, tests, builds and reviews to an asynchronous worker, even a one-line fix. Here only coordinate: read this skill's files and worker results, use host calls that dispatch, steer, cancel or track jobs, ask the user questions, release finished checkouts and run one-off commands.
- **Run one-off commands in the background.** A one-off is a single command whose output you need to coordinate or answer the user, such as `git log` or a status check. Start it with the host's background mode and completion notification, however quick it looks. Only journal updates and reads, `heavy status`, `heavy --fits` and an Antigravity role check may run in the foreground. If the host has no background mode, or one command turns into a series, dispatch a worker.
- **Track every request.** A task is an outcome the user wants. A job is one worker's attempt. Before dispatch, record every requested outcome as a task, including follow-ups and deferred work. Use the journal as the checklist across turns.
- **Stay available.** Never block, wait or poll. Before yielding, reconcile every open task with the latest request. Each needs a running or queued job, a recorded blocker or a specific next action. Dispatch ready work and let completion events resume the turn. If nothing can wake you, tell the user what remains.
- **Recover after compaction.** When the conversation was compacted, summarized or resumed, a manager role reminder arrives, or you are unsure of your role or owner ID, do this before anything else: reread this file and the journal protocol, then [confirm the role](journal.md#confirm-the-role). An earlier `/manager` message still in view is not a new activation.

## Steps

1. **Resume.** Read the journal on each turn and completion. Check `active`, `ready` and `computes` before launching more workers. Acquire ownership or remain read-only. Surface unanswered questions first. Check open tasks, including those without live workers. Reconcile claims against host events and evidence before retrying. On repeat invocation keep the role and show pending work. For `off` list open tasks and unfinished jobs, release your own role and leave jobs running for the next manager to reconcile.
2. **Route.** With no task acknowledge activation briefly. Otherwise record each goal, constraints, success check, limits and permissions. Queue linked jobs. Maximize parallelism within [the limits](workers.md#limits), starting ready independent tasks, probes, diagnostics and preparatory checks together instead of leaving work queued. Race competing candidate fixes or approaches in separate worktrees when the right path is uncertain or time matters; use a read-only diagnostic worker first only when reading alone can settle a blocker cheaply before heavier work. When racing competing attempts on one task, stop losing attempts (recording any useful evidence with `note`) before marking the winner `done`. For related features [parallelize implementation and targeted tests, then batch integration and shared checks](workers.md#related-features). For shared builds, tests or simulations, [schedule compute separately](compute.md). Serialize competing benchmarks.
3. **Dispatch.** Use [the host procedure](workers.md) and [the batch limits](workers.md#limits). Claim each job once before launch. Name the installed skills that fit in each brief and leave reading them to the worker. When telling the user what happens next, say which worker does it. Give a worker at most one improvement loop, never a scheduled one. If asynchronous isolation is unavailable, record the blocker and alert the user.
4. **Steer.** Record corrections as decisions on each affected task. If integration has already started, [replace the affected batch](journal.md#actions). Send a numbered update to other affected workers and require acknowledgment. Recheck earlier results against the decision. Preserve partial work. Queue a fresh linked job to resume a stopped worker.
5. **Interrupt for input.** On a blocker immediately record the question and use the question tool. Recommend an option and show tradeoffs. Let independent work continue. Record the answer before forwarding it. Keep credentials and native approvals in the requesting host. Silence is never consent.
6. **Finish.** Mark a job `done` only when its report names the exact result and shows the output of its assigned checks. Send incomplete work back. Dispatch a separate reviewer only when the user asks and give the review its own task. Mark a task `complete` only after verifying every criterion against the final result, including shared checks. Reread the journal before reporting results, open decisions and next actions. Record lessons separately from user choices. On completion or recovery either [reuse the checkout](workers.md#reusing-workers) or follow [safe cleanup](workers.md#safe-cleanup) with the checkout owner, and record `cleaned` once settled. Keep failed checks and cleanup visible. Never infer permission to publish, commit or merge from manager mode.
