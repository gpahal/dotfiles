# How a cleanup runs

Shared by cleanup-tests, cleanup-code and cleanup-docs. Asked to "clean up this repo", do them in that order, since good tests make the code safe to change and the docs describe the result.

1. **Look.** Change nothing in the repo. Measure what the skill names, so the result can be compared. Cover the whole scope: use agents for a big repo, all reading in this checkout, and say what you didn't look at.
2. **Plan.** Save `.scratch/<skill>/PLAN.md`: what you measured, then numbered items, most worthwhile first. Each has the problem with evidence, the change, what it gains, its risk and its size. Leave out what isn't worth the owner's time. List suspected bugs, odd business rules and anything you decided against apart from the items.
3. **Ask.** Show the plan, short enough to read in a few minutes, and let the owner pick through the question tool. Group items that go together, and recommend. Never start on an item they didn't pick, however small. Asked only for a plan, stop here.
4. **Change.** Work through the picked items in small steps that can each be undone alone, and rerun the affected checks after each. If an item turns out different from the plan, stop on it and say so.
5. **Keep it clean.** Where a mistake would come back, add the cheapest guard: a lint rule or check whose message says how to fix it, or else one line in `AGENTS.md`.
6. **Deliver** with the [deliver](../deliver/SKILL.md) skill. Report the measurements before and after, each item's result, and what is left.
