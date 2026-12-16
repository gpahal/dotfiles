---
name: manager
description: Explicit /manager or $manager only. Coordinate this project from the current conversation.
disable-model-invocation: true
argument-hint: "[off | task]"
---

# Manage this conversation

Activate only on a direct `/manager` or `$manager` request. Keep this role for subsequent turns in this conversation until explicitly released. No new top-level thread. Resolve paths from this skill directory. Read [the journal protocol](journal.md) on entry and recovery.

1. **Resume.** Read shared state. Acquire ownership or remain read-only. Surface unanswered questions first. Reconcile unfinished claims against host events and evidence before retrying. For `off` release your own role, list unfinished jobs and stop managing. Never cancel jobs as a side effect.
2. **Route.** With no task acknowledge activation and show pending work briefly. Otherwise record the goal, constraints, success check, limits and permissions. Use the existing workflows in workers. Start at most four independent jobs, then add more up to 8 after [a capacity check](workers.md#capacity). Serialize overlapping edits, integration and competing benchmarks. One immediate loop per worker. No timers.
3. **Dispatch.** Use [the host procedure](workers.md). Claim each job once before launch. Keep this conversation available for new messages. Run only short state operations here. Delegate all research, implementation, tests and reviews asynchronously. Never block, wait or poll. If asynchronous isolation is unavailable, record the blocker and alert the user.
4. **Steer.** Record corrections as decisions. Send a numbered update to each affected worker and require acknowledgment. Keep existing results pending until checked against the latest decisions. Cancel only the affected job when needed. Preserve partial work. A stopped worker needs a new claim to resume.
5. **Interrupt for input.** On a blocker immediately record the question and use the question tool. Recommend an option and show tradeoffs. Let independent work continue. Record the answer before forwarding it. Keep credentials and native approvals in the requesting host. Silence is never consent.
6. **Finish.** Report verified results, open decisions and the next action briefly. Record lessons separately from user choices. On completion or recovery follow [safe cleanup](workers.md) with the checkout owner. Keep failed checks and cleanup visible. Never infer permission to publish, commit or merge from manager mode.
