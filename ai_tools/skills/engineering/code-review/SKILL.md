---
name: code-review
description: Find and rank bugs in code, a diff or PR. Review plans on request. Assess merge readiness without publishing.
argument-hint: "[deep] [scope] [--council] [--loop] [--proof] [--fix] [--comment]"
---

# Code review

Review once, locally and read-only by default. Resolve paths from this skill directory. Use the original request, including plain language. Require explicit intent for each option. Full delivery includes `--council --loop --fix`. A readiness question authorizes assessment only.

1. Resolve [scope](references/scope.md) and intent. For a supplied snapshot use only its frozen inputs. Otherwise infer intent from the request, PR, commits and applicable plan. For a plan review pin the exact text, assumptions and intended outcome. Ask if intent is unclear.
2. Before any delegation, execution or proof apply [trust](references/trust.md). For `--council`, `--loop`, named reviewers or `--proof` follow [reviewers](references/council.md). Use [rounds](references/rounds.md) only for a loop. Proof also requires [guarded runs](references/proof.md).
3. Read each hunk with its callers, tests and applicable rules. For plans check dependencies, feasibility and verification. Go deep on request or for large or high-risk changes such as auth, concurrency, migrations and public APIs. Split the search by risk and try to disprove each finding in a fresh pass. Only explicit `deep` authorizes separate read-only agents for those passes, subject to trust and reviewer rules. Otherwise work locally.
4. Check each finding against the code. Give scope, then reproducible defects first, most serious first in each group. Include path and line, trigger, consequence, reproduction, suggested fix and any rule citation. Mark blockers. Use one findings-tool call if available. Say “No findings” for a clean pass. State readiness, evidence and gaps. Follow proof reporting when requested.

## Explicit actions

- `--fix` applies the smallest accepted fixes after a pass or between rounds. Stay in scope. Freeze again and recheck trust before running relevant tests and report remaining issues. Leave edits uncommitted unless authorized. A remote PR needs a matching checkout. Changing plan text requires permission to edit that plan.
- `--comment` posts one review on the verified PR head. Recheck it first. Put findings outside the current hunks in the body. Use `pull_request_review` with verdict `comment` in T3, otherwise `gh api repos/{owner}/{repo}/pulls/<n>/reviews --method POST --input <file>`. Never post stale findings.
