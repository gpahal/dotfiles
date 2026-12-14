# Run log

The record the autopilot, ship, and land skills keep of a run, so the user can audit it later with the decisions skill. One file per piece of work, with one row per step or decision.

## Where it lives

`.scratch/runs/<slug>.tsv` at the root of the main checkout, so every worktree of the repo writes to the same file. `<slug>` is the work's branch name with each `/` turned into `-`: `autopilot-faster-parser` for the branch `autopilot/faster-parser`. Set `log` on the work's branch:

```sh
log="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/.scratch/runs/$(git branch --show-current | tr / -).tsv"
[ -s "$log" ] || { mkdir -p "$(dirname "$log")" && printf 'time\tphase\tdecision\twhy\tevidence\tresult\n' > "$log"; }
```

## Rows

Append one row per step or decision: a fork taken, a step kept or reverted, a fix pushed, a finding dismissed, a pivot and what triggered it, a blocker, and an assumption made without asking. Leave out routine reads and commands.

```sh
printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "<phase>" "<decision>" "<why>" "<evidence>" "<result>" >> "$log"
```

- `phase`: the stage, in a word or two, such as `frame`, `step 12`, `review`, `ci`, or `merge`.
- `decision`: what was chosen or done, in one line.
- `why`: the reason, in plain words.
- `evidence`: a pointer, never a paragraph: a commit SHA, `path:line`, a PR URL, or the command whose output showed it. Write `none` when there is none.
- `result`: the outcome as a state, such as `kept`, `reverted`, `tests pass`, or `open`.

Each cell is one line, with no tab in it, and a `"`, `$`, or backtick in it escaped with `\`. Write a row the way you'd tell a teammate what you did.

A skill's first row in a run has phase `start`, with the skill and the user's request as its decision, so a log that several runs wrote reads in order. Rows are only appended. A wrong row stays, and a later row corrects it.
