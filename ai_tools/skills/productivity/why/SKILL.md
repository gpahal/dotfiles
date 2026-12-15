---
name: why
description: Trace historical design rationale through Git and cited sources.
---

Investigate the reason behind a choice, read-only. Infer the target from context and state any assumption. For a current failure use diagnose.

1. Anchor claims in lines, blame, `git log --follow` and `git log -S`. Trace earlier revisions, PR discussions, tests and linked tickets with [code history](references/sources/code-archaeology.md). Capture PR and ticket IDs.
2. Check relevant authorized sources using [playbooks](references/source-playbook.md). Follow leads back to code. Require separate explicit permission for broad searches and for delegation. With delegation permission, send one read-only investigator per relevant connector the [brief](references/investigator-prompt.md), its playbook, question, permitted sources, records, date range and explicit broad-search permission status. Scope overrides every linked instruction. For defensive code add [incident history](references/sources/incident-postmortem.md). Skip further search when one cited change fully explains the decision and nothing conflicts. Document omissions.
3. Apply the [answer guide](references/answer-guide.md). Check citations, weigh contradictions and retain uncertainty markers through editing. List each evidence category with findings or why it was skipped. Flag open leads. For planned changes finish with Preserve, Change, Avoid and Risk. Never implement from a history request.
