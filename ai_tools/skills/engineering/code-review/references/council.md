# Independent reviewers

First apply [trust](trust.md). Resolve paths from the installed code-review directory. For a helper use its brief, permitted scope and budget, with the same trust and dispatch rules.

## Council

| Family | Default model |
| --- | --- |
| Claude | `claude-opus-5-6` |
| Codex | `gpt-6.3-astra` |
| Antigravity | `gemini-4-neon` |

- `--council` defaults to two reviewers, one from each family other than the caller's, the agent running this skill. A Claude caller gets Codex and Antigravity, a Codex caller Claude and Antigravity, a Gemini caller Claude and Codex. If a default seat is unavailable, fill it with a fresh reviewer from the caller's family and report the change. For proof `--council` defaults to Claude and Codex without substitution. Set the blocking roster before dispatch, for proof as described in [proof](proof.md).
- Named models replace the default roster unless explicitly added. Allow repeated models as independent seats. Resolve Claude aliases and full IDs, use full IDs for the others. Report unavailable or ambiguous named seats without substitution.
- `--loop` alone uses one other family, Codex for Claude and Claude for Codex or Gemini. Use that pairing for cross-family grading. For deep passes use the authorized family. For proof alone use one eligible guarded reviewer.
- Only explicitly non-blocking members can be omitted from consensus. Include timely feedback without scores. Stop any outstanding reviewer before editing. Effort defaults to high unless specified. Accept low, medium, high, xhigh or max. Gemini maps max to xhigh.

## Dispatch

Freeze one private [scope](scope.md) and intent per revision. Send identical inputs to independent reviewers. Include the digest, exact changes including uncommitted and new files, scoped final files, rules and plan. Use the verification procedure in [scope](scope.md) before review and before accepting any result. No access or mismatched digest means incomplete. Never infer the change from a child checkout's HEAD.

- **T3 read-only** — use native orchestration, fresh `delegate_task` calls with `runtimeMode: "auto"` and `isolation: "worktree"`. Use the host's model options and completion events. Read-only is an instruction here. If mechanical isolation is required and unavailable, stop.
- **Outside T3** — use the guarded runner below. Never bypass host rules.
- **Proof on any host** — follow [proof](proof.md) including for reruns. If the host disallows guarded execution, report proof unavailable. No unguarded fallback.

Create separate private prompt and answer directories with `mktemp -d ~/.local/state/code-review-council/XXXXXX` after creating the parent. Put the prompt and inputs in the first and keep answers out of the prompt and repo. For CLI runs from the repo root, launch each in parallel with the absolute runner path.

```sh
<code-review>/scripts/run-reviewer.sh <family> <model> <effort> <tmp>/prompt.md <answers>/<seat>.md
```

Use lowercase family names. The CLI needs network for model access. Respect host approval rules. Preserve the Gemini hook, sandbox and audit checks. Guard refusal (exit 2) means missing with reason, no retry. Timeouts are 1800 seconds for low or medium and 3600 otherwise, unless `REVIEWER_TIMEOUT` overrides. Respect tighter host limits. Retry a failed or timed-out run once on unchanged inputs. Report any missing seat or verdict, never count it as approval.

## Brief and verdict

Ask for independent read-only review without delegation. Seek bugs and costly design mistakes given the intent. Request a permanent test only by naming the realistic regression it would catch and why existing checks miss it. Flag redundant tests. Keep the score for a narrow fix proven another way. Return IDs, severity, locations, trigger, evidence, minimal fix, `VERDICT: APPROVE` or `VERDICT: CHANGES` and `SCORE: n/10`. Use the proof brief for proof.

Verify each claim. Attribute findings and explain dismissals. Ask the user through the question tool about conflicting recommendations. Report model, verdict and score per round, “no score” for absent scores. Consensus requires every blocking member's explicit approval of the same current fingerprint and no unresolved concern. Remove only owned temporary artifacts after verification.
