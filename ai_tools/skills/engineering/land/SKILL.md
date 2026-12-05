---
name: land
description: "Takes the current work to a merged PR while you're away: proves it, reviews it, opens the PR, babysits it through checks and review bots, and squash-merges it."
disable-model-invocation: true
argument-hint: "[what to finish] [with proof] [limits]"
---

# Land

Take the work in this conversation from where it is to a squash-merged PR. The user isn't watching, so nobody reads your updates until the end. Typing `land` is the user asking you to commit, push, open a PR, and merge it: do each without asking again.

Keep the run log the autopilot skill's `references/run-log.md` describes (`../autopilot/references/run-log.md`, installed beside this skill), with a row for each step below and each decision you make.

## Steps

1. **Finish the change** with the smallest diff that does what the user asked. If you're on the default branch, create a branch first. Write the PR's purpose in one line. Every later fix stays inside it.
2. **Prove it**, as _Proof_ says.
3. **Review it** with the code-review-council-loop skill, read from `../code-review-council-loop/SKILL.md`, with `--fix`. If the user's message says "with proof", add `--proof`. Commit its fixes.
4. **Open the PR** with the open-pr skill (`../open-pr/SKILL.md`), after rebasing on the latest default branch. Add one line to the body saying how you proved the change.
5. **Babysit it** with the babysit-pr skill (`../babysit-pr/SKILL.md`), under its limits. Prove each fix before you push it.
6. **Merge** when the merge gate passes, by squash, through branch protection as configured: `pull_request_merge` in T3 Code, otherwise `gh pr merge --squash`. If the repo merges through a queue or auto-merge, stay until GitHub reports the PR merged.
7. **Report** the PR link, the merge commit, the proof, the run log's path, and each decision you made for the user.

Stay in the run from step 1 to step 7. End a turn only while babysit-pr's watcher runs, because it wakes you. Without it, nobody prompts you again and the work stops.

## Proof

Proof is something you observed in this session: the failure reproduced and then passing, the repo's checks passing, or, for UI work, the change seen in the running app. Use the most direct one the change allows. It covers the final diff, so prove each later fix the same way.

Project rules about what may be run still hold. If proof needs something a project file forbids or says to ask about first, stop at ready and ask. If you can't prove the change, ask.

## Merge gate

Merge only when all of these hold on the latest commit:

- Proof covers every change in the diff.
- Required checks pass.
- Review bots have finished, and each finding is fixed or dismissed with a written reason.
- No human review requests changes.
- The branch is up to date with the default branch, and GitHub reports it mergeable.

Never bypass branch protection: no `--admin`, and no push to the default branch. You may force-push this PR's branch with `--force-with-lease`, and no other branch.

## Asking the user

A question in a plain message goes unseen. Ask through the question tool: the PR link, what blocks you, and 2 to 4 options, your recommendation first, each saying what it does and what it costs. Ask only when:

- You can't prove the change, or proof needs something a project rule forbids.
- The merge gate can't pass, and you can't fix that.
- The next step deletes data, touches production, changes anything outside the repo, closes a PR, or force-pushes another branch.
- The goal is ambiguous in a way that changes the result.

Decide everything else, and list those decisions in the report. In T3 Code, call `unwatch_pull_request` before you ask or stop short of the merge. If no answer comes, leave the PR open and unmerged, and start the final message with the question.
