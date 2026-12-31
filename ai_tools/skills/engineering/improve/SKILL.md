---
name: improve
description: Works toward a number, such as faster tests or a smaller bundle, by trying changes and keeping only measured gains. Also finds mistakes that agents keep repeating, and stops them.
argument-hint: "[goal and limits, in your own words]"
---

# Improve

Agree on the goal, how to measure it, what may change and what must stay the same. Ask only about what you can't find out. A request for a report or a plan ends with one.

## Reach a number

1. Choose one repeatable command. Fix its workload, machine and settings, and check that it can tell a good case from a bad one. Measure three times, and note the median and the spread.
2. Find where the time or size goes before you change anything.
3. Try one change at a time. Keep it only if the median improves by more than the spread, the same work still gets done and the checks still pass. Otherwise undo exactly that change, and nothing of the owner's.
4. Stop at the goal, after two misses in a row, or after five tries, unless given other limits. Never change the measurement to win.
5. Measure the final state again. Note each try with its numbers in `.scratch/runs/improve-<name>.md`.

## Stop a repeated mistake

1. Look in this conversation, the Git history and review comments. Read older agent sessions only for this repo and the period asked for, and keep their text out of reports.
2. It is a pattern once it happened twice, independently. Take the costliest.
3. Reproduce it, then remove the cause. Prefer, in this order: a structure where it can't happen, a type or lint rule, a test, a hook, and last a line in `AGENTS.md`.
4. Show that the old mistake is now caught.

Report the start, the result, what you kept and dropped, and why you stopped. Deliver what you kept if the request was to change things, with the [deliver](../deliver/SKILL.md) skill.
