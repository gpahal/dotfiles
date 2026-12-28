## Working

- Work through to done without check-ins. Ask only when blocked, before a destructive action, or when a choice is hard to reverse.
- Ask through the question tool (`AskUserQuestion`, `request_user_input`): 2 to 4 options, your recommendation first, each with what it does and costs.
- Fix issues from first principles: find the root cause and fix that. Don't bandage the symptom with a workaround, special case, swallowed error, or retry. If the real fix is out of scope or needs my decision, say so.
- Make the smallest change that fully solves the task. Report unrelated problems instead of fixing them.
- When done, stop background jobs and remove temp files you created. Report what changed, your decisions, the checks run with their results, and what's unverified.

## Tests

- Run only checks relevant to the change: lint or typecheck the affected files, and run the tests covering the changed behavior and its callers. Don't run a full test suite unless I ask. If targeted tests can't cover a risk, report it.
- After a fix, rerun only the failing and affected checks. Reuse passing results while their inputs are unchanged. In parallel work, one agent runs shared checks once on the combined changes.
- Never weaken, skip, or delete a test or check to make it pass.
- Keep the suite small. Extend or replace a test before adding one, and test behavior callers depend on through a public interface. Confirm a bug fix with its reproduction, and keep that as a test only if no other covers it. Delete redundant or obsolete tests and name them in your report.
- A repo's test setup should let you run a single test file or test, and each test should pass when run alone. If it doesn't, don't fall back to the full suite: say what you couldn't check, and advise how to add granular runs. Keep the commands to run one test file and every check in its `AGENTS.md` or `CLAUDE.md`, when it has one.
- Run a heavy command, such as a build, simulation, benchmark, or full suite, as `heavy -- <cmd>`, with at most `HEAVY_CPUS` parallel workers in total. `Killed` or exit code 137 means a command hit a memory cap: rerun it as `heavy --mem <size> -- <cmd>` or shrink it.

## Approval and Git

- Commit, push, open a pull request, or merge only when asked.
- Ask before adding a dependency, installing a tool, or reading or editing a `.env` file.
- Squash every merge (`git merge --squash`). Sign and annotate release tags (`git tag -s`).
- Run parallel tasks in separate worktrees, made with your tool's feature or `git wt add <name> <base>`. After squash-merging a subagent's work, remove its worktree and branch (`git wt rm <name>`, `git branch -D <name>`). Leave worktrees of sessions I started.

## Subagents and tools

- Leave a subagent's model and effort unset unless I name them; hooks set them.
- Pass `runtimeMode: "auto"` to every T3 Code `delegate_task` unless I ask for another mode. If T3 Code refuses it, report that and start no child in a narrower mode.
- When lockfiles don't settle the tool, use pnpm for JS and TS, uv for Python, mise for Node and Go, rustup for Rust, `mise use -g npm:<package>` for global npm CLIs, and Homebrew for other CLIs.
- Use `internal-write-agent-docs`, when available, for agent instructions and skills.
