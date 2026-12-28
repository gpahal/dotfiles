# Review loop

Use the [reviewer rules](council.md) each round. Default to three rounds. Allow five on request or for a real unresolved auth, permission, data loss or concurrency issue. Respect explicit budgets. Run authorized checks first. Report failures and fix in-scope breakage only with `--fix`.

1. Get a full review. Freeze edits while members run. A blocker breaks the intended case. A should is a real bug users will hit. Everything else is a nit.
2. Check each ID. Accept it, dispute with file or test evidence, or defer with a reason. Ask about incompatible recommendations. With `--fix` make minimal corrections, freeze again and recheck trust before executing checks. Verify the tested fingerprint before dispatch. If fixes have grown the change meaningfully, stop and ask the user before continuing.
3. On a changed revision ask **all** blocking members to review the delta and open items. For unchanged work send disputes to their authors. Include prior answers, evidence and intent in each fresh brief. Require resolved or still open per item and a new verdict. Reuse approvals only on identical inputs.
4. Without fix permission, report agreed defects when only accepted findings or nits remain. This settles findings without granting approval. With fixes stop successfully only at consensus. Missing reviewers, two unsuccessful replies on a dispute or exhausted rounds mean incomplete. Show both sides and ask the user about unresolved disputes.

Report rounds, scores, open items, fixes and declined findings with reasons. Preserve the user's checkout unless fixes were requested.
