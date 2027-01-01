# Skills

Agent skills for Claude Code, Codex, and Antigravity: [engineering](./engineering/README.md) and [productivity](./productivity/README.md). `bash setup.sh skills` installs them ([details](../README.md#skills)).

Say what you want in your own words. There are no flags: "deliver this and also merge" works. Agents pick the skill themselves, or you name it: `/name` in Claude Code, `$name` in Codex.

| You want to | Skill | Where it stops |
| --- | --- | --- |
| Plan, build or fix something | [feature](engineering/feature/SKILL.md) | An idea ends at the plan. A request to build ends delivered. |
| Get finished work into the repo | [deliver](engineering/deliver/SKILL.md) | On the development branch, or at a pull request that is ready to merge. |
| Find bugs | [code-review](engineering/code-review/SKILL.md) | A ranked list. Ask to have them fixed or posted. |
| Find out why something breaks | [diagnose](engineering/diagnose/SKILL.md) | The cause, with evidence. |
| Reach a number, or stop a repeated mistake | [improve](engineering/improve/SKILL.md) | The goal, two misses in a row, or five tries. |
| Get an answer with sources | [research](engineering/research/SKILL.md) | The answer. |
| Write or edit a doc, `AGENTS.md` or a skill | [write-docs](engineering/write-docs/SKILL.md) | The edited file. |
| Clean up tests, code or docs | [cleanup-tests](engineering/cleanup-tests/SKILL.md), [cleanup-code](engineering/cleanup-code/SKILL.md), [cleanup-docs](engineering/cleanup-docs/SKILL.md) | A plan you pick from. What you pick ends delivered. |
| Think a plan through | [grill](productivity/grill/SKILL.md) | The decisions. |
| See what you missed | [catch-up](productivity/catch-up/SKILL.md) | What needs you. |
| Make text easier to read | [unslop](productivity/unslop/SKILL.md) | The text. |

[Example conversations](./EXAMPLES.md) show each one.

## How work gets into a repo

Each repo's root `AGENTS.md` has a "Delivery" section: its development branch, whether changes get there by direct merge or by pull request, and whether merging deploys. If it's missing, the agent asks you once and adds it.

| The repo uses | A request to build or deliver ends with |
| --- | --- |
| Direct merges | The change squashed into the development branch and pushed |
| Pull requests | A pull request that is ready to merge. Say "also merge" to have it merged. |

A merge that deploys always waits for your yes. "Just plan" and "keep it local" stop earlier.

One reviewer from another company checks each change. Two do, from two other companies, when it is critical (such as sign-in, money, data or deployment) or big (over about 500 changed lines or several parts of the system).

## Managers

For lasting work on one area of a project, type `/manager camera` (`$manager camera` in Codex) in a T3 Code thread on the desktop. That thread becomes the [manager](productivity/manager/SKILL.md) you talk to. The skills do the same there, but the manager only talks, plans and decides. [`hq`](../README.md#hq) starts agents that do the research, building, testing and review. [Try the conversation](./EXAMPLES.md#a-manager-for-one-area).

## Scratch files

Skills save plans and reports in `.scratch/` at the repo root, which the global gitignore ignores.

```
.scratch/
  <feature>/SPEC.md             # plan, with DESIGN.md and tickets/ when needed
  <cleanup-tests|cleanup-code|cleanup-docs>/PLAN.md
  research/<question>.md
  runs/improve-<name>.md        # each try, with its numbers
```

## Acknowledgements

Most skills are modified copies from these repos, used under the MIT License. Licenses are in [`THIRD_PARTY_LICENSES`](./THIRD_PARTY_LICENSES) and each copied skill's `LICENSE`.

- [mattpocock/skills](https://github.com/mattpocock/skills) by [Matt Pocock](https://github.com/mattpocock): feature (upstream `implement`, `to-spec` and `to-tickets`), diagnose (upstream `diagnosing-bugs`), grill (upstream `grilling`), research, improve (upstream `retro`), cleanup-tests (upstream `tdd`), cleanup-code (ideas from upstream `improve-codebase-architecture`), and write-docs (upstream `writing-for-agents`)
- [cursor/plugins/pstack](https://github.com/cursor/plugins/tree/main/pstack) by [poteto](https://x.com/poteto): feature (upstream `architect`), improve (upstream `figure-it-out` and the `autonomous-run` and `hillclimb` playbooks), catch-up (upstream `ketchup`), code-review (upstream `interrogate`), research (upstream `why`), write-docs (upstream `technical-writing`), and unslop
- [t3dotgg/tstack](https://github.com/t3dotgg/tstack) by [Theo Browne](https://github.com/t3dotgg): code-review (upstream `sol-loop`), and deliver (upstream `full-send`, `full-stop`, `file-pr` and `babysit-pr`)

code-review adapts OpenAI Codex's review prompt, used under the Apache License 2.0 (in `THIRD_PARTY_LICENSES`).

Thank you, Matt, poteto, and Theo!
