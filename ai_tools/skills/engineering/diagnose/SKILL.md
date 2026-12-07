---
name: diagnose
description: Runs a diagnosis loop for hard bugs and performance regressions of unknown cause. Use when the user says "diagnose" or "debug this", or asks why something fails or slows.
---

# Diagnose

Skip a phase only after telling the user why.

## Redact

This skill has you show commands, outputs and captured artifacts. **Redact every secret first**: write `<REDACTED>` in its place. Captured artifacts carry auth headers: quote only the lines that carry the signal.

If the redacted output is not enough to diagnose the bug, say so and ask the user.

## Phase 1: Build a feedback loop

**HITL bash script.** If only a human can trigger the bug, drive _them_ with `scripts/hitl-loop.template.sh` so the loop is still structured. Copy it and edit its steps. Your shell has no terminal the user can type into, so ask the user to run the copy in a separate terminal window and paste the `--- Captured ---` block back.

### When you genuinely cannot build a loop

Stop and say so explicitly. Ask the user for: (a) access to whatever environment reproduces it, (b) a redacted captured artifact (HAR file, log dump, core dump, screen recording with timestamps), or (c) permission to add temporary production instrumentation. Do **not** proceed to hypothesise without a loop.

### Completion criterion: a tight loop that goes red

Phase 1 is done when the loop is **tight** and **red-capable**: you can name **one command** (a script path, a test invocation, a curl) that you have **already run at least once** (show the invocation and its output, redacted), and that is:

- [ ] **Red-capable**: it drives the actual bug code path and asserts the **user's exact symptom**, so it can go red on this bug and green once fixed.
- [ ] **Deterministic**: same verdict every run (flaky bugs: a pinned, high reproduction rate).
- [ ] **Fast**: seconds, not minutes.
- [ ] **Agent-runnable**: you can run it unattended. The one exception is a copy of `scripts/hitl-loop.template.sh`, which the user runs and reports back from.

No red-capable command, no Phase 2.

## Phase 2: Reproduce + minimise

Do not proceed until you have reproduced **and** minimised.

## Phase 3: Hypothesise

Generate **3 to 5 ranked hypotheses** before testing any of them.

**Show the ranked list to the user before testing.** Don't block on it; proceed with your ranking if the user is AFK.

## Phase 4: Instrument

**Tag every debug log** with a unique prefix, e.g. `[DEBUG-a4f2]`.

**Perf branch.** For performance regressions, logs are usually wrong. Instead: establish a baseline measurement (timing harness, `performance.now()`, profiler, query plan), then bisect. Measure first, fix second.

## Phase 5: Fix + regression test

Write the regression test **before the fix**, but only if there is a **correct seam** for it.

**If no correct seam exists, that itself is the finding.** Record it in the report, and in the commit message if the user asks you to commit.

## Phase 6: Cleanup

Required before declaring done:

- [ ] Original repro no longer reproduces (re-run the Phase 1 loop)
- [ ] Regression test passes (or absence of seam is documented)
- [ ] All `[DEBUG-...]` instrumentation removed (`grep` the prefix)
- [ ] Throwaway harnesses and scripts deleted (or moved to a clearly-marked debug location)
- [ ] The hypothesis that turned out correct is stated in the report, and in the commit or PR message if the user asks you to commit, so the next debugger learns
