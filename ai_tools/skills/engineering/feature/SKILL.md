---
name: feature
description: Plans and builds a change of any size, from a clear bug fix to a big feature, then delivers it. Also for a spec, architecture choices, splitting work into tickets, or fixing accepted findings.
argument-hint: "[idea, bug or saved plan, in your own words]"
---

# Feature

With no task given, ask what to build.

**Where to stop.** An idea or a request to plan ends at the plan. A bug report alone ends at the cause, with the diagnose skill. A request to build, fix or go on with a plan ends delivered. "Build it" accepts the plan last shown.

1. **Look first.** Read the affected code, its callers and tests, and any saved plan in `.scratch/<slug>/`. Before you build, check that the root `AGENTS.md` says how the repo takes changes, as the [deliver](../deliver/SKILL.md) skill describes, and settle it now if not.
2. **Settle the goal.** Small and clear work needs no questions: go to step 4. Otherwise find out the outcome, the limits and how to tell that it works. Answer from the code what the code can answer, choose small reversible things yourself, and ask the owner the rest through the question tool. When several choices hang together, use the grill skill, unless told not to.
3. **Show the plan** for anything big, unclear or hard to undo. Walk through one real example, with what the user sees, and one empty or failing case. Use a clickable mockup for a screen, otherwise a diagram or a sample session. For a choice of module boundaries, [compare two designs](internal/design.md). For work too big for one go, [split it into tickets](internal/tickets.md). Save the goal, decisions, limits and a check for each promise in `.scratch/<slug>/SPEC.md`. If the request was to build, get a yes to the plan before you go on.
4. **Build** in small slices that each work from end to end. Reproduce a bug before you fix it. Add a test only where a likely mistake would otherwise go unseen. If the design keeps needing workarounds, stop and rethink it.
5. **Check it against the plan**, promise by promise, by using it. Fix what is missing, and take out what nobody asked for.
6. **Deliver** with the [deliver](../deliver/SKILL.md) skill, giving it the plan and the limits of this request. Report each promise as pass, fail or unverified, with what you saw.
