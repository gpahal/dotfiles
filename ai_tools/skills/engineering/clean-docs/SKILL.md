---
name: clean-docs
description: Makes docs, AGENTS.md, CLAUDE.md, skills and code comments correct, short and well organized. Shows a plan first. Use also when writing or editing a README, guide, AGENTS.md or skill.
argument-hint: "[repo, file or what to write]"
---

# Docs that are true, short and easy to find

To write or edit one thing, apply the rules below and skip the plan. To clean up a repo's docs, follow [how a cleanup runs](../clean-code/cleanup.md).

**Measure:** files and words, claims checked and wrong, broken links and commands, and how much an agent must read before it can start.

## Look for

Read every guide, README, agent file, help text, example and comment in scope. Check each claim, name, path, command, default and link against the code, and run the commands that are safe to run. Note what is wrong, missing, said twice, in the wrong place, or of no use to anyone. When the docs and the code disagree and either could be right, ask in the plan.

## Rules for every document

- One home for each fact. Elsewhere link to it.
- Know the reader and what they came to do, and lead with that. Keep a walkthrough, a how-to, a reference and an explanation apart.
- Say what it does now. Leave out history, plans, praise, and what the code or `--help` already shows well.
- In instructions, give one action per step, with what comes before it first and the expected result after it.
- Use the unslop skill for the wording. Keep sentences that are already good.

## Comments

Keep those that say why: a limit, a trap, a decision that looks wrong, a link to the cause. Remove those that repeat the code, tell its history or are out of date. If a comment explains confusing code, suggest the clearer code.

## Agent files

[Agent files](agent-files.md) has the rules for `AGENTS.md`, `CLAUDE.md` and rule files, and [skill mechanics](SKILL-MECHANICS.md) for skills. Read the one you need before you change such a file.
