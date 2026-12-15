# Run log

Store logs in `.scratch/runs/` at the main checkout root, the first worktree reported by `git worktree list --porcelain`. Verify the root belongs to this repo. Use a private, ignored directory. If it is unsafe or unavailable, stop before edits.

- **Improve.** Allocate `improve-<run-id>.tsv` with a fresh nonempty unique ID and exclusive file creation. Retry collisions. Never derive the ID from the branch, even on a detached HEAD.
- **Delivery.** Append to `<branch-slug>.tsv` after choosing a branch. Replace slashes with dashes. Never use an empty branch or append to an improvement run. If a name collides with one, use a fresh delivery filename and report it.
- **Audit.** Use the reported or named path, otherwise the matching run from this conversation or the current branch's delivery log. Resolve ambiguity before reading. Legacy branch logs use the same columns.

Start a new file with this tab-separated header.

```text
time	phase	decision	why	evidence	result
```

Append a `start` row per invocation with the skill and a sanitized summary. Add rows for choices, attempts, blockers and corrections. Use UTC ISO timestamps and one line per row. Replace tabs and newlines within fields with spaces. Treat cells as data, never shell input. Omit secrets and transcript contents. Evidence can be a command and observed value, file and line, commit, PR or `none`. Record the outcome, including kept, reverted or inconclusive. Never rewrite history. Report the path.
