---
name: write-docs
description: Writes or edits a README, guide, AGENTS.md, CLAUDE.md or skill, so it is correct, short and well organized.
argument-hint: "[file or what to write]"
---

# Write docs that are true, short and easy to find

Change only what was asked for. If the rest of the document has problems, report them.

## Rules for every document

- Check each claim, name, path, command, default and link you write against the code, and run the commands that are safe to run.
- One home for each fact. Elsewhere link to it.
- Know the reader and what they came to do, and lead with that. Keep a walkthrough, a how-to, a reference and an explanation apart.
- Say what it does now. Leave out history, plans, praise, and what the code or `--help` already shows well.
- In instructions, give one action per step, with what comes before it first and the expected result after it.
- Use the unslop skill for the wording. Keep sentences that are already good.

## Agent files

[Agent files](agent-files.md) has the rules for `AGENTS.md`, `CLAUDE.md` and rule files, and [skill mechanics](SKILL-MECHANICS.md) for skills. Read the one you need before you change such a file.
