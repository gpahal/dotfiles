---
name: babysit-pr
description: "Babysits a pull request until its checks pass and every review finding is answered, fixing what fails. Use when the user asks to babysit, watch, or monitor a PR."
---

# Babysit PR

Take an open PR to green checks with every review finding fixed or answered. Merge it only if the user asked for a merge.

## Limits

Stop at 10 fix-and-push rounds on the PR, or 2.5 hours in all spent waiting for checks or bots. A number in the user's message overrides either. At a limit, report what is still open: failing checks, unanswered findings, and the merge state.

Fixes stay inside the PR's stated purpose, its title and the problem its body opens with. A real finding outside that purpose is a follow-up you list in the report, however cheap the fix. Review loops grow a PR one small fix at a time, so decline unneeded tests, guards for cases that don't happen, extra compatibility, and small performance costs, each with a written reason. Prefer the fix that deletes or narrows code.

## Waiting

Use one watcher per PR. Never write a polling or `sleep` loop.

- **In T3 Code**, handle the current checks and comments, then call `watch_pull_request` and end your turn. T3 Code wakes you when a check fails, the required checks pass, someone comments or reviews, or the branch conflicts. A wake reports an event, so check the PR yourself before acting on it. Only the thread that owns the PR watches it: a delegated child never does. Call `unwatch_pull_request` before you stop, hand off, or ask the user anything.
- **Elsewhere**, run this skill's `scripts/pr-wait.sh`: `${CLAUDE_SKILL_DIR}/scripts/pr-wait.sh` in Claude Code, and in Codex, the path resolved against this skill's `SKILL.md`.

  ```sh
  pr-wait.sh <pr> [--repo owner/name] [--until green|ready|any-change] [--timeout <seconds>]
  ```

  It prints one line per event. It exits 0 when the condition holds or the PR merged, 1 when it needs you (a check failed, a conflict, unresolved threads, the PR closed, GitHub unreachable), 2 on bad input or when another pr-wait watches the PR, and 3 at the timeout. Its header has the details.
  - The default, `--until green`, waits for the required checks only. Pass `--until ready` only when Greptile or Macroscope reviews this repo's PRs (their comments are on recent PRs): it also waits for their review of the head and for every thread to be resolved.
  - Pass `--timeout` with the seconds left of the waiting limit. Exit 3 means the limit is spent.
  - In Claude Code, run it with the Monitor tool, so each line wakes you. Elsewhere, run it as one command in the foreground.
  - Run it again after each push and after you handle an exit 1.

When an event needs no action, end the turn without a message. If GitHub's GraphQL rate limit runs out, read the PR over REST: `gh api repos/<owner>/<repo>/pulls/<n>`, and `gh api repos/<owner>/<repo>/commits/<sha>/check-runs` for its checks.

## Each round

Act only on checks and comments newer than the latest push.

- **A failed check**: read its log. Fix a failure the PR caused. Rerun a failure of the CI's own infrastructure once, and say so.
- **A review finding**: verify it against the code before changing anything. Fix it if it's real and inside the PR's purpose. Otherwise reply with a written reason and resolve the thread. CodeRabbit is advisory: answer its findings, but never wait for it or hold a merge for it.
- **The base branch moved**: rebase when the PR is behind or conflicts, prove again what the rebase touched, and push with `--force-with-lease`. `watch_pull_request` reports conflicts only, so check for a branch behind its base yourself.
- **Another PR makes this one obsolete**: stop watching, and ask the user before you close it.

Each push of fixes is one round. Post nothing when nothing changed.

## Finishing

The PR is ready when the checks are green on the latest head, every finding is fixed or answered, and the branch isn't behind its base. If the user asked for a merge, run `git fetch`, check the PR again, and squash-merge it through branch protection (`pull_request_merge` in T3 Code, otherwise `gh pr merge --squash`). Never merge a branch that is behind or conflicts. Otherwise, report the PR ready. Either way, report the PR, its head, its checks, each finding with its answer, and the follow-ups.
