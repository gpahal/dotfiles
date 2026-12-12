---
name: code-review-council-loop
description: "Has every council model, Opus, Astra, and Gemini Neon unless you name others, review a change and settles each finding with them until all of them and the author agree. With --fix, also fixes what holds up between rounds."
disable-model-invocation: true
argument-hint: "[low|medium|high|xhigh|max] [models] [scope] [--proof] [--fix]"
---

# Code review council loop

Run the code-review-loop skill, read from [`../code-review-loop/SKILL.md`](../code-review-loop/SKILL.md) (installed beside this skill), with these changes:

- The reviewers are every council member, picked as the _Council_ section of the code-review-council skill's `SKILL.md` (`../code-review-council/SKILL.md`) says: the models the user names, after the skill name or in their own words, and otherwise the table.
- The answer shape gains a `SCORE: <n>/10` line after `VERDICT`, for how ready the change is to merge.
- Edit nothing in scope until every blocking reviewer has finished. If you must edit while a non-blocking reviewer still runs, stop it first; it has no answer that round.
- You have agreed only when the loop's _Agreed_ condition holds for every blocking reviewer. A non-blocking reviewer's approval isn't needed, and its findings count as feedback for the next round. Without `--fix`, a later round goes only to the reviewers who raised a disputed finding. With `--fix`, a later round goes to every reviewer, since a fix for one can break what another approved.
- Report a table of each reviewer's model, verdict, and score per round. A reviewer that gave no `SCORE` line has `no score`, never a guessed one.
