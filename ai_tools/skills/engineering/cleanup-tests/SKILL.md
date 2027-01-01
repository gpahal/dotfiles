---
name: cleanup-tests
description: Makes a repo's tests lean, meaningful and quick to run in part. Removes redundant tests, covers what could really break, and sets up one command that runs only the affected tests. Shows a plan first. Only for a requested cleanup, not for writing or fixing tests as part of a change.
argument-hint: "[repo or part of it]"
---

# Clean up tests

A test earns its place by failing when something that matters breaks, and only then. Follow [how a cleanup runs](../cleanup-code/cleanup.md).

**Measure:** the number and lines of tests, the time for all of them and for a typical change, which ones fail now or only sometimes, and how much is faked.

## Look for

- **What could really hurt.** List the ways this product could lose data, money, trust or access, or stop working for its users. Note which test would catch each. Look hardest at errors, timeouts, retries, partial writes, bad input and permissions, since agents rarely test those. In a copy, break the riskiest rules one at a time and see what notices. When nothing does, check that the break does harm before you call it a gap: a second safeguard may cover it. The gaps matter more than the number of tests.
- **Tests that protect nothing.** They check how the code works inside, that a fake was called, a value computed the same way as the code does, a constant, wording, or what the type checker already proves. They break when code moves, and pass when the product breaks.
- **Tests that repeat others,** often one per past fix, where one test at a higher level would cover them all.
- **What makes tests slow or flaky:** real waiting, shared state, a heavy setup repeated in each test, order dependence.
- **Selective runs.** Whether one command runs only what a change affects. Try it on a few files: where tests import everything through one index file, `related` picks them all.

## What good looks like

- A few end-to-end tests walk the paths that matter, through the real entry point, and check what the user ends up with. Tests of single functions are for tricky logic, such as parsing, money, dates, ordering and state machines.
- Fakes stand in only for outside services, hardware, time and chance. Keep each true to the real thing with a recorded answer or a contract check. Use the real database and the repo's own modules.
- Expected values come from the requirement or a worked example, not from running the code.
- Each test runs alone and in any order.
- `AGENTS.md` names the command for one test, for what a change affects, and for all. Use what the runner has first: Vitest's `--changed` or `related`, a monorepo tool's affected mode, or a small script that maps folders to tests. It runs more when unsure, and also when shared code, config or the lockfile changes. CI runs everything before a merge or a release.

## Rules

- Remove a test only when you can name what still catches its break: break the code on purpose, see the remaining test fail, and undo it. A test that protects nothing worth protecting needs that reason instead. Update docs that cite it.
- Never remove or loosen a test because it fails. Find out why first: it may be right.
- Keep a test from a past bug unless another one fails on that same bug.
- See each new test fail for the right reason before you trust it.
- Change tests and product code in separate steps. Report bugs you find; don't fix them on the side.
- The coverage percentage is a hint for finding gaps, never the goal.
