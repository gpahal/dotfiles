---
name: cleanup-docs
description: Cleans up a repo's existing docs, agent files, skills and code comments, by finding what is wrong, repeated, misplaced or useless. Shows a plan first. Only for a requested cleanup, not for writing or editing a doc.
argument-hint: "[repo or part of it]"
---

# Clean up docs

The aim is docs that are true, short and easy to find. Follow [how a cleanup runs](../cleanup-code/cleanup.md).

**Measure:** files and words, claims checked and wrong, broken links and commands, and how much an agent must read before it can start.

## Look for

Read every guide, README, agent file, help text, example and comment in scope. Check each claim, name, path, command, default and link against the code, and run the commands that are safe to run. Note what is wrong, missing, said twice, in the wrong place, or of no use to anyone. When the docs and the code disagree and either could be right, ask in the plan.

Judge and change documents by the rules in the [write-docs](../write-docs/SKILL.md) skill.

## Comments

Keep those that say why: a limit, a trap, a decision that looks wrong, a link to the cause. Remove those that repeat the code, tell its history or are out of date. If a comment explains confusing code, suggest the clearer code.
