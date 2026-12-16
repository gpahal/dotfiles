# Workers and worktrees

Use native async workers. Give each job that edits, tests or builds a new isolated worktree. Run a read-only job, such as research, in the project's checkout, where it sees uncommitted work, and tell the worker to change nothing there.

Give the worker its job ID, goal, accepted decisions and revision, allowed paths, baseline, inputs, permissions, subagent allowance, exact checks and stopping rule. Send uncommitted inputs and ignored plans explicitly after excluding secrets. Verify the actual checkout and base before edits. Require a concise completion event with the revision or answer, the output of each required check, outstanding questions and artifact locations.

- **T3 Code.** Use this whichever client runs inside T3 Code. Call `delegate_task` with `mode: "async"`, `runtimeMode: "auto"` and `isolation: "worktree"`, or `"shared"` for a read-only job. Follow its next action. Use completion events. Never poll or use a CLI fallback. Steer a running worker with `t3_thread_send` to its thread, and stop one with `task_cancel`. The parent owns PR watches. Stopping the parent may stop children too.
- **Claude Code.** Use a background Agent with completion notification, and worktree isolation unless the job is read-only. Record the hook-created checkout if exposed.
- **Codex.** Use a worktree-capable background task when available. Synchronous spawn-and-wait alone cannot keep the manager responsive.
- **Antigravity.** Use a background subagent with verified isolated checkout and event delivery. Never assume a background agent starts in another checkout.

Outside T3, if the host supports an asynchronous launcher with completion notifications, it can prepare a fresh `git wt add <unique-name> <base>` and run the authorized worker there. Reject collisions. Without a supported route report the limitation. Do not silently switch clients. On corrections steer through the recorded owner. Without steering, preserve results and redispatch only after the old worker has stopped.

Have workers raise questions immediately through the native parent channel. If they cannot, return a blocked completion with question, options and costs. Never leave a worker waiting silently. If the host cannot wake the parent, require an authorized notification route before starting unattended work. Disclose when alerts require a live session. Never configure external notifications without permission.

## Limits

These are guidelines. Exceed one when the task needs it, and tell the user why. A lower limit from the user or host always wins.

- **Jobs.** Run up to 8 at once, and up to 20 agents counting workers and the subagents granted to them. Count a grant until its worker finishes.
- **Room.** Before each job run `heavy status`. Start the job only with 1 GB of memory left for each agent it may run, both under the agent sessions' cap, when shown, and on the machine, and with disk for another checkout. Without `heavy` skip this check.
- **Queue.** Record a job that has to wait with `queue` and tell the user why. When a job finishes, start the oldest queued job that fits. With nothing running, no completion event will come, so tell the user what is short instead of waiting.
- **Failures.** When a command was killed for memory, have the worker rerun it through `heavy` with enough memory. On a usage limit, a full disk or a refused spawn, start nothing new and tell the user, with the reset time when known. Never retry a refused spawn immediately.

## Subagents of workers

Grant a worker no subagents by default. Grant up to three at once when its job splits into independent parts, or when its skill starts reviewers, as a code-review council does. State the number in its brief, and that it also bounds skills that would start more. Put these duties in the brief:

1. Don't let a subagent start its own.
2. Give every editing subagent its own isolated worktree, based on the worker's current commit, and paths that overlap no other agent's. Verify the base before it edits. Read-only subagents may share the worker's checkout. If isolation is unavailable, the worker makes the edits.
3. Report each subagent's ID, checkout and branch to the manager, when it starts if the host can message the manager during a job, else in the completion event. The manager records them on the worker's job with `note`.
4. Forward corrections and questions between the manager and affected subagents. Acknowledge a correction only after they have.
5. Integrate subagent edits one at a time into the worker's branch and rerun the job's checks. Without permission to commit, take the edits as patches.
6. Before completing, stop every subagent and follow [safe cleanup](#safe-cleanup) as owner of their checkouts, with the worker's branch as the target. Report any retained checkout and why.

## Safe cleanup

At every terminal event and on recovery, check for unfinished cleanup. The original owner controls release. In T3 the parent requests native cleanup only when the host supports it. Never send a child to remove a T3 checkout. Elsewhere run the preflight and owner action as a short background command from the controlling checkout. No recursive cleanup jobs. A job without a checkout of its own has nothing to release, so record `cleaned` once it ends.

1. Confirm the worker, its subagents and their processes have stopped. Match the host's creation record, job, repository, canonical path, branch and head. Reject unknown, shared, active or user-created checkouts. Never trust a journal entry alone.
2. Verify required artifacts outside the checkout. For a checkout without edits require the starting head. For edits verify integration of the exact result, using the recorded base, final worker head and integration commit. For a squash match the PR or local integration record to that exact head, verify the squash commit is on the target branch and compare the integrated changes against the approved result. Ancestry of the worker head alone cannot verify a squash. A clean tree or a closed PR alone proves neither. Retain uncommitted work.
3. From the controlling checkout run in the background `scripts/check-release.sh <absolute-path> <verified-head> <branch-or-dash>` from the manager skill, joined to the removal command with `&&` when removal is a command. Require success and unchanged ownership. The check passes ignored build output, caches and dependencies, which can be rebuilt, and removal deletes them. Retain on errors, other local or ignored files, changed refs or any doubt, and tell the user which files keep a checkout.
4. Use the host's supported removal action for host-owned worktrees. For launcher-owned worktrees verify `git wt path <name>` still matches and run `git wt rm <name>` without force. For an agent-created branch verify the ref still equals the approved head and is not checked out anywhere. With a verified squash receipt for that exact head, use `git branch -D -- <registered-branch>` after removal. Otherwise require a safe merged-branch deletion. Never force worktree removal or override a failure. If removal is unavailable or deferred, record retained and why. Confirm absence before reporting cleanup.
