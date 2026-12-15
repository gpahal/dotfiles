---
name: feature
description: Plans features visually, builds requested changes and fixes bugs. Use for a spec, architecture choices, tickets, implementation or a fix plan from accepted findings.
argument-hint: "[plan | build | fix] [idea, bug, slug or path]"
---

Use the user's request, including follow-ups, even without skill arguments. Resolve paths from this SKILL.md. If given only the command or modifiers, use the question tool to ask "What do you want to build?" first, even with earlier context. Offer describing new work or naming a plan, allow free text and wait. Remember the requested mode and any interview opt-out.

1. **Choose the stopping point.** An idea, sketch revision or planning request ends at the plan. For a bug report alone, diagnose and stop without editing. Treat "Add a Needs me filter" as an idea. Build only on a clear request to build, implement, fix or resume implementation. Planning a fix still stops at the plan. "Build it" accepts the last shown plan and test interfaces unless amended. Selection alone grants no permissions.
2. **Check context.** Inspect the affected code, callers, tests and relevant research. For a named plan, read its folder (default `.scratch/<slug>/`), including any SPEC.md, DESIGN.md and tickets. Reuse decisions. A spec alone or tickets alone suffice. For accepted findings use [fix plans](internal/fixes.md) in place of the standard plan in step 4, after settling the goal.
3. **Settle the goal.** Apply [question rules](internal/questions.md) to the desired outcome, scope and how to verify it. For a build from an existing plan or tickets, go to step 5 after resolving any gaps. A clear, requested bug fix needs zero questions. Reproduce it, use the expected behavior and reproduction as the inline spec, and go straight to step 5. If reproduction fails, investigate before editing.
4. **Show the plan.** Walk through a realistic input, the result and an empty or failure state. Use a clickable mockup for interactions, a state diagram or terminal transcript otherwise. In text-only clients sketch inline. Label sample data. Compare options only for material choices. For a boundary decision use [design](internal/design.md). Use [tickets](internal/tickets.md) for parallel work or a requested breakdown or handoff only.

   Save one `.scratch/<slug>/SPEC.md` with the goal, flow, decisions, protected behavior, exclusions, preview links and a check per success criterion and relevant edge case. Name public interfaces under "Testing decisions". Link existing designs and tickets. Show the path and stop for planning requests.
5. **Build and verify** with [the build steps](internal/build.md). Keep changes local and uncommitted by default. Report each goal with its expected outcome, observed evidence and **pass**, **fail** or **unverified**. Separate tested behavior from outcomes needing future data. Include blockers, assumptions and remaining findings.
