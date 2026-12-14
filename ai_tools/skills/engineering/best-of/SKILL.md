---
name: best-of
description: "Runs several independent attempts at the same task, keeps the best one, and adds the strongest parts of the others."
disable-model-invocation: true
argument-hint: "[number of attempts] [task]"
---

# Best of

Run several attempts at the same task, keep the best as the base, and add what the others did better.

1. **Frame.** Say what each attempt must produce, and write down the few things that make a result good for this task. Attempts get only the task.
2. **Attempt.** Start the attempts as sub-agents, all at once, each with the same task and context. Run 2 unless the user gave a number. Give each attempt its own place to write: its own git worktree for code, or its own directory otherwise.
3. **Judge.** Once every attempt has finished, have a model from the other family score them: a Codex model when you are Claude, a Claude model when you are Codex. Take its model from the Council table in the code-review-council skill's [`SKILL.md`](../code-review-council/SKILL.md) (installed beside this skill), and run it the way that skill's _Run the members_ section says. In a `mktemp -d` directory, `<tmp>`, put each attempt's diff or files under a neutral label (`attempt-1`, `attempt-2`), and write `<tmp>/prompt.md`: the task, your list, and a brief to score each attempt on every item of the list, give a reason for each score, and name the base it would pick. Your own scores stay out of the prompt. Make a second `mktemp -d` directory, `<answers>`, for the answer, and run from the repo root, in the background:

   ```sh
   ${CLAUDE_SKILL_DIR}/../code-review-council/scripts/run-reviewer.sh <claude|codex> <model> high <tmp>/prompt.md <answers>/judge.md
   ```

   In Codex, resolve `../code-review-council/scripts/run-reviewer.sh` against this skill's `SKILL.md` path instead. If the runner is missing, or the run fails twice, pick without it and say so in the report.
4. **Pick.** Score each against your list yourself, item by item, before you read the judge's scores.

Report the base and why you picked it, the judge's model and where its scores split from yours, what you brought over and from which attempt, and what you rejected. Then remove the attempts' worktrees and branches and the temp directories, and leave the result uncommitted unless the user asked for a commit.
