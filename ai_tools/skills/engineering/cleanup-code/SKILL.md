---
name: cleanup-code
description: Improves a codebase's structure without changing what it does, with clearer owners, fewer layers, no dead code and parts that can be tested alone. Shows a plan first. Only for a requested cleanup, not while building or fixing something.
argument-hint: "[repo or part of it]"
---

# Clean up code

The aim is that the next change is easy and safe. What the product does stays the same. Follow [how a cleanup runs](cleanup.md).

**Measure:** which files change most and which bug fixes keep returning to (`git log`), size, circular dependencies, duplicate and unused code, with the tools the repo has. The numbers say where to look, not what to change.

## Look for

Start where code changes often or keeps breaking. Follow one real change from the past through it, and note where it hurt.

- **Unclear owners:** several parts write the same state, or a rule lives in more than one place.
- **Two ways to do one thing,** often an old way and its replacement.
- **Layers that only pass things on.** Imagine removing it. If the complexity disappears, it should go. If it spreads to every caller, it earns its place.
- **Leaks:** callers must know the storage, framework or order of calls inside.
- **Tangles:** circular dependencies, functions that do unrelated things by flag, hidden shared state.
- **Hard to test:** logic that can't run without faking the repo's own code. Separate deciding from doing.
- **Dead code,** unused options, and flexibility nobody uses. Check dynamic use, other repos and saved data first.

## Rules

- Propose at most five items that go beyond tidying up. For each, name a real past change that it would have made easier, and show the callers' code before and after. Drop an item you can't do that for.
- Leave working code alone when it is merely old, long or not to your taste. Three similar lines beat a wrong abstraction.
- Before you change something no test protects, add one at its outer edge that will hold before and after.
- Move all callers and delete the old way in the same item. Leave no wrapper behind "for compatibility" unless someone outside the repo needs it.
- Keep moving code and changing it in separate commits.
- Report a bug or an odd business rule; don't quietly fix it.
- Note a turned-down idea with its reason in `AGENTS.md` only if agents would keep proposing it.
