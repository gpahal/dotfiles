---
name: decisions
description: "Lists the decisions behind the work so far, each with its phase, reason, evidence, and result, and flags the ones to check."
disable-model-invocation: true
argument-hint: "[what to cover] [--no-check]"
---

# Decisions

Reply with a numbered list of the decisions behind the work in this conversation. The reply is the deliverable: write no file in the repo.

If the work has a run log, build the list from it: the log the user names, or else the current branch's, at the path the autopilot skill's `references/run-log.md` gives (`../autopilot/references/run-log.md`, installed beside this skill). A row that a later row corrects becomes the corrected item. Add what the conversation shows and the log missed.

## List the decisions

One item per decision, in the order they happened: a fork taken, an approach dropped, a unit of work finished and how it was verified, a pivot or revert and its trigger, a blocker hit, and an assumption made without asking. Leave out routine actions, such as reading files or running the obvious command.

```
1. **<The decision: what was chosen or done, in one line>**
   - Phase: <the stage or workstream, in a word or two>
   - Why: <the reason, in plain words>
   - Evidence: <a pointer to follow: a commit SHA, `path:line`, a PR, or the command whose output showed it>
   - Result: <the outcome as a state, such as tests pass, reverted, open, or unverified>
```

Evidence is a pointer, never a paragraph. When there is none, write `none`.

## Audit the list

Before replying, check every item against what happened:

- Its evidence resolves and shows what the item claims: the commit exists (`git cat-file -e <sha>`), the line says it, the command's output showed that result.
- A fork, pivot, or dropped approach that shaped the work but has no item is a gap. Add it.

## Attention

End with an **Attention** section: the items the user should check first, by number. Flag decisions with weak or `none` evidence, verification claimed but never shown, choices that look risky now (premature, beyond scope, or treating a symptom), and assumptions the user never confirmed. `No flags.` is a valid answer.

Unless the user passed `--no-check`, have a reviewer from the other model family (a Codex model when you are Claude, a Claude model when you are Codex) scan the list before you write Attention. In a `mktemp -d` directory, `<tmp>`, write `prompt.md`: the list, the `git log --stat` of the commits it cites, and a brief to flag the problems above by item number, reading files in the repo to test the evidence. Make a second `mktemp -d` directory, `<answers>`, for the answer, and leave its path out of the prompt. The check depends on the code-review-council skill, whose runner is installed beside this skill. Run it from the repo root:

```sh
${CLAUDE_SKILL_DIR}/../code-review-council/scripts/run-reviewer.sh <claude|codex> <model> medium <tmp>/prompt.md <answers>/check.md
```

In Codex, resolve `../code-review-council/scripts/run-reviewer.sh` against this skill's `SKILL.md` path instead. Take the other family's model from the Council table in the code-review-council skill's `SKILL.md` (`../code-review-council/SKILL.md`, installed beside this skill). The runner needs network access, so in a sandbox, ask to run it outside (in Codex, request escalated permissions). If the runner is missing, or the run fails twice, write Attention without the check and say so in it. Otherwise open Attention with `reviewed by <model>` on its own line.
