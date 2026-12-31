---
name: deliver
description: Gets a finished change checked, reviewed and onto the repo's development branch, by direct merge or pull request as its AGENTS.md says. Also opens, watches or merges a pull request.
argument-hint: "[what to deliver and how far, in your own words]"
---

# Deliver

The request's own words decide how far to go. "Keep it local", "just open the PR" and "only watch it" stop there. "Also merge" goes on. "Is this ready?" gets an answer and changes nothing.

## How the repo takes changes

The root `AGENTS.md` records it:

```md
## Delivery

- Development branch: `main`.
- Changes reach it by a squash merge into local `main`, then a push. (Or: by pull request, squash-merged.)
- Merging deploys: no.
```

If any of it is missing or unclear, work it out from the branches, recent merges, branch protection and deploy workflows. Confirm it with the owner through the question tool, and add it to `AGENTS.md` with this change. Never publish on a guess.

A request to build, fix or deliver allows this much:

- **Direct merge:** commit, squash-merge into the development branch and push it.
- **Pull request:** commit, push the topic branch, open the pull request and get it ready. Merge it only if the request says so.
- **Never without a yes for this change:** a merge that deploys, anything else that touches production, deleting data, or overwriting someone else's commits.

Pass the same limit to every agent you hand work to. If you can't ask, stop before the step that needs a yes and hand back the decision with your recommendation.

## Steps

1. **Separate the change.** Commit only what belongs to it, on a topic branch from the newest development branch. For a branch or pull request that already exists, note its head commit, and turn off auto-merge or take it out of the merge queue so it can't land halfway. If others wrote any of it, apply [trust](../code-review/references/council.md#trust) before you run it.
2. **Show that it works.** Run the checks it affects and use the changed behavior as its user would. Only what you saw pass on this version counts.
3. **Get it reviewed** with the [code-review](../code-review/SKILL.md) skill: one reviewer from another company. Use two, from two other companies, when the change is critical or big. Critical means sign-in, permissions, secrets, money, deleting or migrating data, concurrency, a public interface or deployment. Big means over about 500 changed lines or several parts of the system. Fix the real bugs, then have the same reviewers check the fixes, for at most three rounds.
4. **Catch up.** If the development branch moved, rebase and rerun the affected checks. Review again only what you changed to solve conflicts, or what the new code affects. If merging deploys, run all the tests now, and then ask.
5. **Land it.**
   - **Direct merge:** Squash-merge in the checkout that has the development branch, and push. Leave the owner's uncommitted work there alone, and stop if it overlaps. If the branch has commits that were never pushed, they would go out with yours, so ask first. If the push is refused because the branch moved, go back to step 4. Never force it.
   - **Pull request:** Lead the title with the benefit. Give the problem, the fix and how it was checked, with no secrets or private details. Then watch it: `watch_pull_request` in T3 Code, elsewhere [`scripts/pr-wait.sh`](scripts/pr-wait.sh). Fix checks this change broke, rerun one that failed for an outside reason once, and answer each review comment with a fix or a reason. It is ready when it is up to date, its checks pass, every comment is answered and nobody asks for changes. If you may merge it, squash exactly the version you checked, within the branch's protection.
6. **Report** where it landed with a link, how it was checked, before and after pictures of anything that can be seen, what the reviewers found and what is unverified. After a merge, remove the topic branch and worktree you made.

Stop and ask when serious bugs remain after three rounds, reviewers disagree on something that matters, the fixes grow well past the request, someone else pushed to the branch, or its protection blocks you. Leave auto-merge off when you stop.
