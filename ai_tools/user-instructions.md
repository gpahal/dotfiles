## Working

- Work through to done without check-ins. Ask only when blocked, before a destructive action, or when a choice is hard to reverse.
- Ask me every question and decision through the interactive question tool (`AskUserQuestion`, `request_user_input`), which notifies me. Never put one in a reply's text, including at its end: call the tool before you finish. Make each question understandable on its own, with 2 to 4 options, your recommendation first, and for each what it does, gains, and costs. Where I can't answer, as in a subagent, stop before the step that needs me and hand back the decision with your recommendation.
- Fix issues from first principles: find the root cause and fix that. Don't bandage the symptom with a workaround, special case, swallowed error, or retry. If the real fix is out of scope or needs my decision, say so.
- Make the smallest change that fully solves the task. Report unrelated problems instead of fixing them.
- When done, stop background jobs and remove temp files you created. Report what changed, your decisions, the checks run with their results, and what's unverified.

## Tests

- Test what users end up with, through the real entry point. Cover the paths that matter with a few end-to-end tests, and use unit tests for tricky logic. Include what happens when things fail, not only when they work.
- Before you add a test, name the likely mistake that only it would catch. If you can't, or another test would catch it, don't add it: extend or replace one instead. See a new test fail for the right reason. Reproduce every bug before you fix it, but keep that as a test only on the same terms.
- Fake only outside services, hardware, time, and chance, never the repo's own code. Take expected values from the requirement, not from the code's output.
- Never weaken, skip, or delete a test or check to make it pass. Delete a redundant or obsolete test only when you can say what still covers it, and name it in your report.
- Run only checks relevant to the change: lint or typecheck the affected files, and run the tests covering the changed behavior and its callers. After a fix, rerun only the failing and affected ones. Don't run a full test suite unless I ask or a skill's deploy step says so. If targeted tests can't cover a risk, report it. In parallel work, one agent runs shared checks once on the combined changes.
- Each test should pass when run alone, and one command should run just what a change affects. Keep the commands for one test, the affected tests, and every check in the repo's `AGENTS.md`. If the setup can't do that, don't fall back to the full suite: say what you couldn't check, and suggest the cleanup-tests skill.
- Run a heavy command, such as a build, simulation, benchmark, or full suite, as `heavy -- <cmd>`, with at most `HEAVY_CPUS` parallel workers in total. `Killed` or exit code 137 means a command hit a memory cap: rerun it as `heavy --mem <size> -- <cmd>` or shrink it.

## Approval and Git

- When I ask you to build, fix, or deliver a change, deliver it with the deliver skill, the way the "Delivery" section of the repo's root `AGENTS.md` says: its development branch, direct merge or pull request, and whether merging deploys. If that is missing or unclear, settle it with me before you start, and add it there.
- In a direct-merge repo, that request covers merging into the development branch and pushing it. In a pull request repo, it covers a pull request that is ready to merge, and I say when to merge. "Just plan", "keep it local", a question, and a review stop earlier. Ask before each merge that deploys. In any other case, commit, push, open a pull request, or merge only when I ask.
- Ask before adding a dependency, installing a tool, or reading or editing a `.env` file.
- Squash every merge (`git merge --squash`). Sign and annotate release tags (`git tag -s`).
- Run parallel tasks that change files in separate worktrees, made with your tool's feature or `git wt add <name> <base>`. After squash-merging a subagent's work, remove its worktree and branch (`git wt rm <name>`, `git branch -D <name>`). Leave worktrees of sessions I started.

## Subagents and tools

- Never make a worktree, branch, or clone for an agent that only reads, such as for review, research, or exploring. Whatever starts it, it shares the checkout that has the code, and changes nothing there. That means `delegate_task` and Claude Code's `Agent` without `isolation`, Codex with `--sandbox read-only`, and a T3 Code thread with the `root` or `existing_worktree` strategy. Tell it to write only in a folder from `mktemp -d`, and don't edit that checkout until it is done. For code that isn't checked out, give it the commit to read with `git show`.
- Leave a subagent's model and effort unset unless I name them; hooks set them.
- Pass `runtimeMode: "auto"` to every T3 Code `delegate_task` unless I ask for another mode. If T3 Code refuses it, report that and start no child in a narrower mode.
- When lockfiles don't settle the tool, use pnpm for JS and TS, uv for Python, mise for Node and Go, rustup for Rust, `mise use -g npm:<package>` for global npm CLIs, and Homebrew for other CLIs.
- Use the write-docs skill to write or change docs, `AGENTS.md`, and skills, and the unslop skill for prose.
- Use the cleanup-docs, cleanup-tests, and cleanup-code skills only when I ask for a cleanup, never as part of other work.
