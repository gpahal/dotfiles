# AGENTS.md, CLAUDE.md and rules

Agents read `AGENTS.md` before every task, so each line costs every time. Agents do follow it, and an overview of the code doesn't help them. Keep a line only if an agent would otherwise get something wrong.

**It has, in about 100 lines:**

- the commands to set up, run, check and test, with one test and the affected tests
- rules that differ from what an agent would do by itself, and traps, each with its reason if that isn't clear
- where to look for more, such as `docs/billing.md` for how charges work, and when to read it
- the "Delivery" section that the [deliver](../deliver/SKILL.md) skill describes

**It doesn't have** what the code, a config or `--help` shows, general advice, a list of folders, or rules that a linter could enforce. Make those a check whose message says how to fix it.

**Files**

- `AGENTS.md` is the one source. Beside each one, `CLAUDE.md` has the single line `@AGENTS.md`. Move anything else in it to `AGENTS.md`. Settings that only Claude Code understands may stay below that line.
- Add an `AGENTS.md` in a subfolder only for rules that hold just there.
- Move what only some tasks need into a linked document, and say when to read it.
- Rule files, such as `.claude/rules` or `.cursor/rules`, become part of `AGENTS.md` or a linked document, unless only one tool needs them.

**Wording**

- Say what to do, to whom it applies and when. Give a goal and its limits rather than each step, since strong models do worse with a long script.
- Use "never" only for real harm, and name the safe way beside it.
- Say each rule once, in its strongest place, and use one name for each thing.
- Ask before you change what a rule makes agents do.
