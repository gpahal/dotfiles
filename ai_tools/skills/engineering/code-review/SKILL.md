---
name: code-review
description: Finds and ranks bugs in code, a diff, a pull request or a plan, alone or with independent reviewers from other companies. Fixes or posts them on request.
argument-hint: "[what to review, by whom, and whether to fix or comment]"
---

# Code review

Report only, unless asked to fix or to post. Review by yourself, unless the request or the calling skill wants an independent reviewer, a council, a second opinion or a named model: then follow [independent reviewers](references/council.md).

**What to review.** What the user names: a pull request, commit, range, files, `staged` or the whole repo. By default, everything since the branch left the development branch, with uncommitted and new files. On the development branch itself, uncommitted work and unpushed commits. Skip generated and vendored files. Say in one line what you review, against which base. Leave the user's checkout as it is: to read a version that isn't checked out, fetch it and use `git show` and `git grep` on the commit. To get its files, run this skill's [materialize-head.sh](scripts/materialize-head.sh) with a temporary folder and the commit. Never make a worktree or clone for a review.

**Whose work it is.** If anyone but the owner or their agents wrote part of it, follow [trust](references/council.md#trust) before you run any of it.

**How to review.**

1. Learn what the change is for, from the request, the plan, the pull request or the commits, and which rule files apply.
2. Read each change with its callers and tests. Spend the most time where a mistake costs the most.
3. Look for bugs, for missing or extra behavior compared with the plan, and for broken rules. Use the change in at least one realistic way its tests don't cover.
4. Judge the tests: a likely mistake that no test would catch, and a new test that checks nothing the others don't.
5. Try to disprove each finding before you report it. Drop taste, and whatever was wrong before the change.

**What to report.** Findings, most serious first. For each: the place, what triggers it, what goes wrong, how you showed it and the smallest fix. Mark those that must be fixed before merging. Say so if there are none. End with what you didn't check.

**To fix,** make the smallest fix for each finding you confirmed, and rerun the affected checks. **To comment,** post one review on the pull request, after checking that its head is still the commit you reviewed.
