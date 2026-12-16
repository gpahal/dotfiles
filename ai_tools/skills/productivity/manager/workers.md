# Workers and worktrees

Use native async workers with a new isolated worktree for each job. Give the worker its job ID, goal, accepted decisions and revision, allowed paths, baseline, inputs, permissions, subagent allowance, exact checks and stopping rule. Send uncommitted inputs and ignored plans explicitly after excluding secrets. Verify the actual checkout and base before edits. Require a concise completion event with revision, evidence, outstanding questions and artifact locations.

- **T3 Code.** Use `delegate_task` with `mode: "async"`, `runtimeMode: "auto"` and `isolation: "worktree"`. Follow its next action. Use completion events. Never poll or use a CLI fallback. The parent owns PR watches. Stopping the parent may stop children too.
- **Claude Code.** Use a background Agent with worktree isolation and completion notification. Record the hook-created checkout if exposed.
- **Codex.** Use a worktree-capable background task when available. Synchronous spawn-and-wait alone cannot keep the manager responsive.
- **Antigravity.** Use a background subagent with verified isolated checkout and event delivery. Never assume a background agent starts in another checkout.

Outside T3, if the host supports an asynchronous launcher with completion notifications, it can prepare a fresh `git wt add <unique-name> <base>` and run the authorized worker there. Reject collisions. Without a supported route report the limitation. Do not silently switch clients. On corrections steer through the recorded owner. Without steering, preserve results and redispatch only after the old worker has stopped.

Have workers raise questions immediately through the native parent channel. If they cannot, return a blocked completion with question, options and costs. Never leave a worker waiting silently. If the host cannot wake the parent, require an authorized notification route before starting unattended work. Disclose when alerts require a live session. Never configure external notifications without permission.

## Capacity

Eight is a ceiling, not a target. A lower limit from the user or host wins. Queue the remaining jobs and tell the user why.

- **Total.** Keep workers plus granted subagents at 20 or fewer. Count a grant as used until its worker finishes.
- **Ramp.** Before each job past four, check memory, disk and usage limits. Measure memory against the cap on the agents, not only the machine. On Linux with systemd use `systemctl --user show -p MemoryAvailable <agent-slice>`. Compare disk space with the size of an existing checkout. Add one job at a time, only with room for its expected peak. If a check is unavailable, stay at four unless the user accepts the risk.
- **Back off.** On a killed process, a full disk, a usage limit or a refused spawn, start nothing new until a job finishes and the check passes. Never retry a refused spawn immediately.

## Subagents of workers

Grant a worker up to two concurrent subagents when its job splits into independent parts. State the number in its brief, or state zero. Subagents cannot start their own. Put these duties in the brief:

1. Give every editing subagent its own isolated worktree and paths that overlap no other agent's. Read-only subagents may share the worker's checkout. If isolation is unavailable, the worker makes the edits.
2. Report each subagent's ID, checkout and branch to the manager when it starts. The manager records them on the worker's job with `note`.
3. Forward corrections and questions between the manager and affected subagents. Acknowledge a correction only after they have.
4. Integrate subagent edits one at a time into the worker's branch and rerun the job's checks. Without permission to commit, take the edits as patches.
5. Before completing, stop every subagent and follow [safe cleanup](#safe-cleanup) as owner of their checkouts, with the worker's branch as the target. Report any retained checkout and why.

## Safe cleanup

At every terminal event and on recovery, check for unfinished cleanup. The original owner controls release. In T3 the parent requests native cleanup only when the host supports it. Never send a child to remove a T3 checkout. Elsewhere run the preflight and owner action as a short background command from the controlling checkout. No recursive cleanup jobs.

1. Confirm the worker, its subagents and their processes have stopped. Match the host's creation record, job, repository, canonical path, branch and head. Reject unknown, shared, active or user-created checkouts. Never trust a journal entry alone.
2. Verify required artifacts outside the checkout. For read-only work require the starting head. For edits verify integration of the exact result, using the recorded base, final worker head and integration commit. For a squash match the PR or local integration record to that exact head, verify the squash commit is on the target branch and compare the integrated changes against the approved result. Ancestry of the worker head alone cannot verify a squash. A clean tree or a closed PR alone proves neither. Retain uncommitted work.
3. From the controlling checkout run in the background `scripts/check-release.sh <absolute-path> <verified-head> <branch-or-dash>` from the manager skill immediately before removal. Require success and unchanged ownership. Retain on errors, local or ignored files, changed refs or any doubt.
4. Use the host's supported removal action for host-owned worktrees. For launcher-owned worktrees verify `git wt path <name>` still matches and run `git wt rm <name>` without force. For an agent-created branch verify the ref still equals the approved head and is not checked out anywhere. With a verified squash receipt for that exact head, use `git branch -D -- <registered-branch>` after removal. Otherwise require a safe merged-branch deletion. Never force worktree removal or override a failure. If removal is unavailable or deferred, record retained and why. Confirm absence before reporting cleanup.
