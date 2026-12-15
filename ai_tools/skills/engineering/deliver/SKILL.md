---
name: deliver
description: Take a change through review, PR creation and monitoring until ready. Merge only on explicit request.
argument-hint: "[scope] [--proof] [--merge] [limits]"
---

# Deliver

Use the original request. A direct `/deliver`, `$deliver` or clear full delivery request authorizes scoped fixes, council review, commit, push, opening or updating the PR and monitoring it through ready. Only `--merge` or explicit merge instructions authorize a squash merge. Never invoke the host's bundled ship command.

Honor narrower requests even with an explicit skill name. Assess readiness read-only. Draft text without publishing. For open-only or watch-only requests use just [internal-open-pr](../internal-open-pr/SKILL.md) or [internal-babysit-pr](../internal-babysit-pr/SKILL.md) within the stated permissions. Stop there. Only full delivery uses the gates below. They override all helpers.

## Full delivery

1. Identify the goal, base, branch and existing PR. Preserve unrelated work. If already merged, report it and stop. For an existing PR, before changing the PR or branch, disable existing auto-merge and remove it from the merge queue, then verify both. If that fails, stop and alert the user. Without merge permission never enable either, merge or ask another agent to. On the default branch create a topic branch. On detached HEAD establish the intended topic branch first. Keep a [delivery log](../improve/internal/run-log.md) for each step and decision.
2. Apply [trust](../code-review/references/trust.md) before executing code or dispatching reviewers. Finish only the requested change. Rebase on the current base and commit scoped work. Freeze again and recheck trust. Prove every change on the final diff with passing relevant checks observed this run, the original failure now passing or a verified UI flow. Missing, failed or unrelated checks cannot establish proof. Follow project permissions. Run [code-review](../code-review/SKILL.md) with `--council --loop --fix`. Add guarded `--proof` only on request. Commit accepted fixes.
3. **Before every push, publication, ready handoff or merge**, check the live base, head and reviewed inputs. Any change, including commits, rebases or CI fixes, invalidates prior approval. Freeze again, recheck trust before tests, repeat proof and obtain unanimous blocking approval on the final revision. Stop on missing evidence, unavailable required reviewers or exhausted budgets. Never overwrite unexpected remote work.
4. Use [internal-open-pr](../internal-open-pr/SKILL.md) to publish. Only update this PR branch, with an explicit expected lease for rewritten history. Never push to the default branch or bypass protection. For user pushback on an existing PR, mark it draft while investigating and restore ready status after the verified fix is pushed. Link the PR as the host requires.
5. Use [internal-babysit-pr](../internal-babysit-pr/SKILL.md) for checks, bot reviews, scoped repairs and its limits. Apply step 3 to **every** helper push. Reserve merge for the next step. In T3 only the parent watches. A child returns the PR and pending work to its parent. When waiting, register the watch and end the turn. Outside T3 use the helper’s watcher resolved from its own installed directory. On wake revalidate the live state. Unwatch before handoff, asking or stopping.
6. Fetch the latest base. Require the PR open, non-draft, at the approved head, current with base and mergeable. Required checks must pass, required reviews and blocking bots must finish, findings need fixes or written dispositions and no human may request changes. With no merge request verify queue and auto-merge are off and hand back the ready PR. With merge permission use `pull_request_merge` in T3 or `gh pr merge --squash --match-head-commit <sha>` elsewhere. Require squash and the verified head even through a required queue. Use a queue or auto-merge only if protection enforces the gates including invalidation on revision changes. Otherwise stop before enqueueing. Monitor through confirmed merge. Report external merges separately.

## Full delivery interruptions and handoff

If any gate fails after enqueueing or enabling auto-merge, immediately disable auto-merge and dequeue the PR. Do this before asking, stopping or handing back any unresolved PR. Verify both are off. If unable, alert the user immediately about the remaining merge risk. In T3 unwatch before asking or handing back.

Ask through the question tool for unresolved conflicts, consequential ambiguity, a blocked gate or actions beyond authority such as production changes, data deletion or closing a PR. Include the PR if available and options with tradeoffs. Leave unresolved PRs unmerged. Report ready to merge, awaiting human approval, blocked, handed off, merged or merged elsewhere. Include PR link, head, proof, reviews, decisions, log path, merge commit if applicable and next action.
