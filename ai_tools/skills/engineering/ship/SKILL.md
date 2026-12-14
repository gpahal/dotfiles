---
name: ship
description: "Takes the current work to a PR ready for you to merge: proves it, reviews it, opens the PR, and babysits it through checks and review bots. Never merges."
disable-model-invocation: true
argument-hint: "[what to finish] [with proof] [limits]"
---

# Ship

Do what the land skill does, read from [`../land/SKILL.md`](../land/SKILL.md) (installed beside this skill), but stop with the PR ready for the user to merge. Typing `ship` is the user asking you to commit, push, and open a PR: do those without asking again. It isn't a request to merge. These changes to land take precedence:

- Before you start, turn off auto-merge on an existing PR (`gh pr merge --disable-auto`) and take it out of any merge queue.
- Never merge, enable auto-merge, add the PR to a merge queue, or push to the default branch, and never ask another agent to.
- Land's merge step becomes a handoff. Once the merge gate passes, fetch the default branch and check the live PR: open, not a draft, its head your last push, and its checks and reviews as the gate needs. Then report as land does, with one verdict in place of the merge commit:
  - **Ready to merge**: the gate passes.
  - **Waiting for approval**: only a human approval is missing.
  - **Blocked**: what stops it, what you tried, and what it needs.
  - **Merged by someone else**, if it was.
- In T3 Code, call `unwatch_pull_request` before the handoff.
- If the user pushes back on the PR later, mark it a draft while you investigate (`pull_request_update` with `ready: false` in T3 Code, otherwise `gh pr ready --undo`), and mark it ready again once the fix is pushed, so review bots rerun.
