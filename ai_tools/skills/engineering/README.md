# Engineering

Skills for code work. The review skills and fix-docs share one scope syntax: [`code-review/references/scope.md`](./code-review/references/scope.md). The four review skills take `--proof`, which keeps only the findings a run shows: [`code-review/references/proof.md`](./code-review/references/proof.md).

## User-invoked

Only when you type them. The first four are the feature workflow.

- **[to-spec](./to-spec/SKILL.md)**: Turn the conversation, or the review findings you accepted, into `.scratch/<feature-slug>/SPEC.md`, asking you the open decisions.
- **[architect](./architect/SKILL.md)**: Design types and module boundaries from two candidates into `DESIGN.md`, then implement against it.
- **[to-tickets](./to-tickets/SKILL.md)**: Break a plan or spec into tracer-bullet tickets with blockers.
- **[build](./build/SKILL.md)**: Build a spec's tickets in dependency order with sub-agents, then review.
- **[fix-docs](./fix-docs/SKILL.md)**: Make docs, agent files, and comments true to the code and terse.
- **[code-review-council](./code-review-council/SKILL.md)**: Independent review by Opus, Astra, and Gemini Neon, or the models you name, judged by the lead.
- **[code-review-loop](./code-review-loop/SKILL.md)**: Review by the other model family, with each finding argued until both agree. `--fix` also fixes between rounds.
- **[code-review-council-loop](./code-review-council-loop/SKILL.md)**: The same loop with every council model, or the models you name, as a reviewer.
- **[best-of](./best-of/SKILL.md)**: Run several attempts at one task and keep the best parts.
- **[autopilot](./autopilot/SKILL.md)**: Drive a task to a checkable done condition in its own worktree while you're away, one verified step at a time.
- **[ship](./ship/SKILL.md)**: Prove, review, open, and babysit a PR until it's ready for you to merge.
- **[land](./land/SKILL.md)**: The same as ship, then squash-merge the PR.

## Model-invoked

When you type them, or when the model reaches for them.

- **[research](./research/SKILL.md)**: Answer a question from primary sources into `.scratch/research/`.
- **[tdd](./tdd/SKILL.md)**: Red-green test-driven development, one slice at a time.
- **[code-review](./code-review/SKILL.md)**: Bug review with checked, ranked findings, and a `deep` mode. Replaces Claude Code's `/code-review`.
- **[spec-check](./spec-check/SKILL.md)**: Review a change against the repo's standards and the spec.
- **[diagnose](./diagnose/SKILL.md)**: Diagnosis loop for hard bugs and performance regressions.
- **[walkthrough](./walkthrough/SKILL.md)**: Generate a bash wizard for steps only a human can do.
- **[open-pr](./open-pr/SKILL.md)**: Open a PR whose title says why and whose body starts with the problem.
- **[babysit-pr](./babysit-pr/SKILL.md)**: Watch a PR through checks and review bots, fixing what fails, within set limits.
