# Workers and worktrees

Use native async workers. Give each job that edits, tests or builds a new isolated worktree. Run a read-only job, such as research, in the project's checkout, where it sees uncommitted work, and tell the worker to change nothing there.

Give the worker its job ID, goal, accepted decisions and revision, allowed paths, baseline, inputs, permissions, subagent allowance, exact checks and stopping rule. Send uncommitted inputs and ignored plans explicitly after excluding secrets. Verify the actual checkout and base before edits. Require a concise completion event with the revision or answer, the output of each required check, outstanding questions and artifact locations.

- **T3 Code.** Use this whichever client runs inside T3 Code. Call `delegate_task` with `mode: "async"`, `runtimeMode: "auto"` and `isolation: "worktree"`, or `"shared"` for a read-only job. Follow its next action. Use completion events. Never poll or use a CLI fallback. Steer a running worker with `t3_thread_send` to its thread, and stop one with `task_cancel`. The parent owns PR watches. Stopping the parent may stop children too.
- **Claude Code.** Use a background Agent with completion notification, and worktree isolation unless the job is read-only. Record the hook-created checkout if exposed.
- **Codex.** Use a worktree-capable background task when available. Synchronous spawn-and-wait alone cannot keep the manager responsive.
- **Antigravity.** Use a background subagent with verified isolated checkout and event delivery. Never assume a background agent starts in another checkout.

Outside T3, if the host supports an asynchronous launcher with completion notifications, it can prepare a fresh `git wt add <unique-name> <base>` and run the authorized worker there. Reject collisions. Without a supported route report the limitation. Do not silently switch clients. On corrections steer through the recorded owner. Without steering, preserve results and redispatch only after the old worker has stopped.

Have workers raise questions immediately through the native parent channel. If they cannot, return a blocked completion with question, options and costs. Never leave a worker waiting silently. If the host cannot wake the parent, require an authorized notification route before starting unattended work. Disclose when alerts require a live session. Never configure external notifications without permission.

## Related features

1. Group new features with work already targeting the same branch and checks. Queue one implementation job per task and one `batch` job linked to all of them. Record the common base, dependencies, integration order and shared checks. Give shared interfaces or conflicting edits one owner. Agree on the interface first and serialize only the dependent edits.
2. Start independent workers together from that base in separate worktrees, even within one subsystem. Each implements its change, runs targeted checks in its own tree and returns the exact revision or patch and results. Assign shared tests, builds and any required full suite only to the batch worker.
3. When all inputs pass, give one integration worker the accepted revisions or patches. Verify the target still matches the base. Combine changes in dependency order in one isolated checkout. Squash-merge each branch only with permission to merge and commit. Otherwise apply patches locally for verification and keep the changes uncommitted. Never update the user's target without permission.
4. Rerun affected tests after conflicts or fixes. Run shared checks once on the combined tree. Record the inputs, final revision or patch digest, commands and results in the batch report. Reuse results only for unchanged inputs. On failure keep tasks open, isolate the failure and retry affected work. Recheck the combined result before closing any member.

To change membership before launch, stop just the queued batch and queue its replacement. If a member stalls, split ready and deferred tasks into separate batches. Once claimed, keep the batch fixed and put new features in the next one. Serialize integrations into the same target and recheck the base and inputs after each batch.

## Limits

These are guidelines. Exceed one when the task needs it, and tell the user why. A lower limit from the user or host always wins.

- **Jobs.** Run up to 8 at once, and up to 20 agents counting workers and the subagents granted to them. Count a grant until its worker finishes.
- **Room.** Before each job run `heavy status`. Start the job only with 1 GB of memory left for each agent it may run, both under the agent sessions' cap, when shown, and on the machine, and with disk for another checkout. Without `heavy` skip this check.
- **Queue.** Tell the user why a job has to wait. When a job finishes, start the oldest ready job that fits. With nothing running, no completion event will come, so tell the user what is short instead of waiting.
- **Failures.** When a command was killed for memory, have the worker rerun it through `heavy` with enough memory. On a usage limit, a full disk or a refused spawn, start nothing new and tell the user, with the reset time when known. Never retry a refused spawn immediately.

## Subagents of workers

Grant a worker no subagents by default. Grant up to three at once when its job splits into independent parts, or when its skill starts reviewers, as a code-review council does. State the number in its brief, and that it also bounds skills that would start more. Put these duties in the brief:

1. Don't let a subagent start its own.
2. Give every editing subagent its own isolated worktree, based on the worker's current commit, and paths that overlap no other agent's. Verify the base before it edits. Read-only subagents may share the worker's checkout. If isolation is unavailable, the worker makes the edits.
3. Report each subagent's ID, checkout and branch to the manager, when it starts if the host can message the manager during a job, else in the completion event. The manager records them on the worker's job with `note`.
4. Forward corrections and questions between the manager and affected subagents. Acknowledge a correction only after they have.
5. Integrate subagent edits one at a time into the worker's branch and run the job's targeted checks on the combined changes. Without permission to commit, take the edits as patches.
6. Before completing, stop every subagent and follow [safe cleanup](#safe-cleanup) as owner of their checkouts, with the worker's branch as the target. Report any retained checkout and why.

## Safe cleanup

At every terminal event and on recovery, check for unfinished cleanup. The original owner controls release. In T3 the parent requests native cleanup only when the host supports it. Never send a child to remove a T3 checkout. Elsewhere run the preflight and owner action as a short background command from the controlling checkout. No recursive cleanup jobs. A job without a checkout of its own has nothing to release, so record `cleaned` once it ends.

1. Confirm the worker, its subagents and their processes have stopped. Match the host's creation record, job, repository, canonical path, branch and head. Reject unknown, shared, active or user-created checkouts. Never trust a journal entry alone.
2. Verify required artifacts outside the checkout. For a checkout without edits require the starting head. For edits verify integration of the exact result, using the recorded base, final worker head and integration commit. For a squash match the PR or local integration record to that exact head, verify the squash commit is on the target branch and compare the integrated changes against the approved result. Ancestry of the worker head alone cannot verify a squash. A clean tree or a closed PR alone proves neither. Retain uncommitted work.
3. From the controlling checkout run in the background `scripts/check-release.sh <absolute-path> <verified-head> <branch-or-dash>` from the manager skill, joined to the removal command with `&&` when removal is a command. Require success and unchanged ownership. The check passes ignored build output, caches and dependencies, which can be rebuilt, and removal deletes them. Retain on errors, other local or ignored files, changed refs or any doubt, and tell the user which files keep a checkout.
4. Use the host's supported removal action for host-owned worktrees. For launcher-owned worktrees verify `git wt path <name>` still matches and run `git wt rm <name>` without force. For an agent-created branch verify the ref still equals the approved head and is not checked out anywhere. With a verified squash receipt for that exact head, use `git branch -D -- <registered-branch>` after removal. Otherwise require a safe merged-branch deletion. Never force worktree removal or override a failure. If removal is unavailable or deferred, record retained and why. Confirm absence before reporting cleanup.
