# Skills

Agent skills for Claude Code, Codex, and Antigravity: [engineering](./engineering/README.md) and [productivity](./productivity/README.md). `bash ai_tools/setup.sh skills` installs them ([details](../README.md#skills)).

| You want to | Ask for | Where it stops |
| --- | --- | --- |
| See a change before building it | [feature](engineering/feature/SKILL.md) | A visual plan. Ask to build for local edits and verification. |
| Improve a measurable result | [improve](engineering/improve/SKILL.md) | The target, a blocker, two consecutive misses or five attempts by default. |
| Find bugs | [code-review](engineering/code-review/SKILL.md) | A ranked report. Ask for council, repeated rounds, fixes or posting separately. |
| Take work through a PR | [deliver](engineering/deliver/SKILL.md) | A ready PR or a named blocker. Merging requires an explicit request. |

[Follow the example conversations](./EXAMPLES.md) or use any utility on its own. Claude Code uses `/name` and Codex uses `$name`. Use `deliver` for this workflow. Claude's built-in `/ship` stays separate.

For several jobs at once, opt into [manager](productivity/manager/SKILL.md) with `/manager` in this conversation (`$manager` in Codex). [Try the conversation](./EXAMPLES.md#manage-the-project-from-here). It needs Python 3 and an ignored, user-owned `.scratch/` writable by no other user in the main checkout. Only one manager dispatches work at a time. Hosts without isolated background work and notifications report the limitation.

Ask the manager what's open, or run `python3 ~/.agents/skills/manager/scripts/journal.py` from any linked worktree. The [journal](productivity/manager/journal.md) keeps each task open across retries and checkout cleanup. For related features, workers implement and test in parallel. The manager groups ready changes by target, base and test suite. Workers [share builds and test results](productivity/manager/compute.md) when the inputs match. The tasks stay open until that combined result passes. Merging still requires your permission.

## Migrating old requests

| Previous command | What to ask now |
| --- | --- |
| `to-spec` | Plan the change, or plan fixes for the accepted findings. |
| `architect` | Compare module boundaries for this plan. |
| `to-tickets` | Split the plan into tickets with dependencies. |
| `build` | Implement the saved plan by slug. |
| `autopilot` | Reduce startup time below 300 ms. Try five changes at most. Request delivery separately after the run. |
| `retro` | Find recurring mistakes in this repo this week and replay them. |
| `trim-agent-docs` | Shorten AGENTS.md with blind comparisons. |
| `code-review-council` | Ask the council to review this plan. |
| `code-review-loop` | Review with the other model family until findings are settled. |
| `code-review-council-loop` | Ask the council to review and fix until everyone approves. |
| `ship` | Deliver this change through ready. |
| `land` | Deliver and squash-merge this change. |

For individual utilities, `best-of` becomes `internal-compare-solutions`, `decisions` becomes `internal-audit-decisions` and `simpler` becomes `internal-simplify-explanation`. Add `internal-` to the nine other helper names in [Utilities](./EXAMPLES.md#utilities). Research, diagnosis, interviews, history, catch-up and handoffs keep their names.

## Scratch files

Skills that write documents put them in `.scratch/` at the repo root, which the global gitignore ignores. Keep manager and run logs private. Share individual plans only after reviewing their contents.

```
.scratch/
  manager-artifacts/               # private read-only outputs and check receipts
  manager.jsonl                    # private tasks, job events, decisions and lessons
  research/<research-slug>.md       # research
  handoffs/<conversation-slug>.md   # handoff
  <feature-slug>/
    SPEC.md                         # feature plan and checks
    DESIGN.md                       # optional boundary design
    design/candidates/<n>/          # optional boundary design
    tickets/<NN>-<ticket-slug>.md   # optional feature tickets
  runs/improve-<run-id>.tsv         # one per improvement run
  runs/<branch-slug>.tsv            # delivery and legacy logs
```

Run logs live in the main checkout. In branch mode, `feature` creates worktrees with `git wt` ([Code layout](../../README.md#code-layout)).

## Acknowledgements

Most skills are modified copies from these repos, used under the MIT License. Licenses are in [`THIRD_PARTY_LICENSES`](./THIRD_PARTY_LICENSES) and each copied skill's `LICENSE`.

- [mattpocock/skills](https://github.com/mattpocock/skills) by [Matt Pocock](https://github.com/mattpocock): feature (upstream `implement`, `to-spec` and `to-tickets`), diagnose (upstream `diagnosing-bugs`), grill (upstream `grilling`), handoff, research, improve (upstream `retro`), internal-simplify-explanation (upstream `wait-what`), internal-spec-check (upstream `code-review`), internal-tdd, internal-walkthrough (upstream `wizard`), and internal-write-agent-docs (upstream `writing-for-agents`)
- [cursor/plugins/pstack](https://github.com/cursor/plugins/tree/main/pstack) by [poteto](https://x.com/poteto): feature (upstream `architect`), improve (upstream `figure-it-out`, `no-prose` and the `autonomous-run` and `hillclimb` playbooks), internal-compare-solutions (upstream `arena`), catch-up (upstream `ketchup`), code-review (upstream `interrogate`), internal-audit-decisions (upstream `show-me-your-work`), internal-simplify-explanation (upstream `bro`), internal-unslop, why, and internal-write-docs (upstream `technical-writing`)
- [t3dotgg/tstack](https://github.com/t3dotgg/tstack) by [Theo Browne](https://github.com/t3dotgg): internal-babysit-pr, code-review (upstream `sol-loop`), deliver (upstream `full-send` and `full-stop`), and internal-open-pr (upstream `file-pr`)

code-review adapts OpenAI Codex's review prompt, used under the Apache License 2.0 (in `THIRD_PARTY_LICENSES`). internal-fix-docs is original to this repo.

Thank you, Matt, poteto, and Theo!
