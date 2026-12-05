---
name: ship
description: "Takes the current work to a PR ready for you to merge: proves it, reviews it, opens the PR, and babysits it through checks and review bots. Never merges."
disable-model-invocation: true
argument-hint: "[what to finish] [with proof] [limits]"
---

# Ship

Do what the land skill does, read from [`../land/SKILL.md`](../land/SKILL.md) (installed beside this skill), but stop with the PR ready for the user to merge. Typing `ship` is the user asking you to commit, push, and open a PR: do those without asking again. It isn't a request to merge. These changes to land take precedence:

- Before you start, turn off auto-merge on an existing PR (`gh pr merge --disable-auto`) and take it out of any merge queue. Check again before each push, and report what you turned off.
- Never merge, enable auto-merge, add the PR to a merge queue, or push to the default branch, and never ask another agent to.
- Land's merge and report steps become a handoff. Once the merge gate passes, fetch the default branch and check the live PR: open, not a draft, its head your last push, and its checks and reviews as the gate needs. Then report one verdict:
  - **Ready to merge**: the gate passes.
  - **Waiting for approval**: only a human approval is missing.
  - **Blocked**: what stops it, what you tried, and what it needs.
  - **Merged by someone else**, if it was.
- In T3 Code, call `unwatch_pull_request` before the handoff.
- Report the PR link, its head SHA, the verdict, the proof, the review's outcome, the run log's path, the risks left, and that the PR is still open and unmerged.
