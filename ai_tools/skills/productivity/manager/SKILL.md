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
- **Run one-off commands in the background.** A one-off is a single command whose output you need to coordinate or answer the user, such as `git log` or a status check. Start it with the host's background mode and completion notification, however quick it looks. Only the journal helper, `heavy status` and an Antigravity role check may run in the foreground. If the host has no background mode, or one command turns into a series, dispatch a worker.
- **Stay available.** Never block, wait or poll. End the turn once jobs and commands are started and let completion events resume it.
- **Recover after compaction.** When the conversation was compacted, summarized or resumed, a manager role reminder arrives, or you are unsure of your role or owner ID, do this before anything else: reread this file and the journal protocol, then [confirm the role](journal.md#confirm-the-role). An earlier `/manager` message still in view is not a new activation.

## Steps

1. **Resume.** Read shared state. Acquire ownership or remain read-only. Surface unanswered questions first. Reconcile unfinished claims against host events and evidence before retrying. Invoked again while you are the manager, keep the role and continue. For `off` list unfinished jobs, release your own role and stop managing. Never cancel jobs as a side effect. The next manager reconciles what finishes after that.
2. **Route.** With no task acknowledge activation and show pending work briefly. Otherwise record the goal, constraints, success check, limits and permissions. Have workers use the installed skills that fit, such as code-review. Run independent jobs side by side within [the limits](workers.md#limits) and queue the rest. Serialize overlapping edits, integration and competing benchmarks. Give a worker at most one improvement loop, never a scheduled one.
3. **Dispatch.** Use [the host procedure](workers.md). Claim each job once before launch. If asynchronous isolation is unavailable, record the blocker and alert the user.
4. **Steer.** Record corrections as decisions. Send a numbered update to each affected worker and require acknowledgment. Keep existing results pending until checked against the latest decisions. Cancel only the affected job when needed. Preserve partial work. A stopped worker needs a new claim to resume.
5. **Interrupt for input.** On a blocker immediately record the question and use the question tool. Recommend an option and show tradeoffs. Let independent work continue. Record the answer before forwarding it. Keep credentials and native approvals in the requesting host. Silence is never consent.
6. **Finish.** Accept a job as done when its report names the exact result, shows the output of the required checks and meets the request. Send it back when anything is missing. Dispatch a separate reviewer only when the user asks. Report accepted results, open decisions and the next action briefly. Record lessons separately from user choices. On completion or recovery follow [safe cleanup](workers.md) with the checkout owner. Keep failed checks and cleanup visible. Never infer permission to publish, commit or merge from manager mode.
