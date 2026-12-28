---
name: internal-babysit-pr
description: Monitor PR checks and reviews. Repair on request.
---

For status report once. For monitoring alone observe until settled, blocked or at the limit. Stop before any mutation. Require permission for repairs, replies, reruns, commits, pushes and merging. During [delivery](../deliver/SKILL.md) apply its gates before every push and leave merging to deliver. Apply [trust](../code-review/references/trust.md) before executing changed code.

## Monitor

Limit total waiting to 2.5 hours and fixes to 10 pushes unless overridden. Use one watcher. Never poll manually.

- In T3 address current events within scope. Only the owning parent calls `watch_pull_request` and ends the turn. Use `until: "merged"` for an authorized merge. Children hand back pending work. Unwatch before asking, stopping or handing off.
- Elsewhere resolve `scripts/pr-wait.sh` from this installed directory. Run `pr-wait.sh <pr> --timeout <seconds-left>` with Claude Monitor or as one foreground command. The default waits for required checks. Add `--until ready` only for repos using Greptile or Macroscope. Restart after each push or handled exit 1. Exit 3 exhausts the budget. Use REST for PR and check runs on GraphQL limits.

## Authorized repairs

Read CI logs. Fix only regressions caused by this PR. Rerun infrastructure failures once. Verify review findings. Fix in-scope issues or respond with specific reasons and resolve threads. Prove each fix before pushing. If review fixes grow the PR meaningfully, stop and ask the user. Track other issues separately. CodeRabbit is advisory. In T3 use `ci_logs`, `ci_rerun` and `pull_request_respond`. Post nothing unchanged.

Check the base independently. For conflicts or a behind branch, rebase when authorized, verify again and push only with a lease against the expected head. Preserve unexpected work. Ask before closing an obsolete PR.

Recheck the live PR. Require current base, passing checks, answered findings and required approvals. For an explicit standalone merge require the verified head, squash and branch protection. Never bypass a block. Report PR, head, checks, review resolutions, follow-ups and any blocker or exhausted limit.
