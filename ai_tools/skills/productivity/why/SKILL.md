---
name: why
description: "Answers 'why does X work this way' with cited evidence from git, PRs, and the history MCPs connected in this session."
disable-model-invocation: true
---

# Why

## Step 1. Understand the target and the question

If the target is vague ("why do we do it this way?" with no clear referent), make your best guess from conversation context (open files, recent edits, cursor location, what was just discussed). State your interpretation briefly so the user can redirect if you're off, then proceed.

## Step 2. Establish the code anchor

Before investigating, anchor the investigation in concrete code. From the target's history (`git log --follow`, `git log -S`, and `git blame` on its lines), collect the seed context:

- PR numbers from merge commits (pattern `(#1234)` in the subject line)
- Ticket IDs mentioned in commit messages and PR bodies

## Step 3. Investigate

### Source control: you

Dig through source control yourself, following `references/sources/code-archaeology.md`: trace the history back past the last commit, and read the PR discussions, linked issues, code comments, and tests.

Skip to Step 4 only when all of these hold: the target came from a single commit, its PR or commit message states the complete answer, nothing in source control contradicts it, and for each other category you can name why searching it would add nothing. This should be rare. Record each category you skip this way in Sources consulted as "skipped: answered by <citation>".

### Other sources: one investigator per MCP

List the MCP servers available in this session and map each to one evidence category.

1. **Issue / ticket tracker** (e.g. Linear, Jira). You already read GitHub issues linked from PRs through `gh`, so GitHub Issues needs no investigator.
2. **Long-form documents** (e.g. Notion, Confluence, Google Docs).
3. **Real-time team chat** (e.g. Slack, Discord, Teams).
4. **Infrastructure observability** (e.g. Datadog, Grafana, Honeycomb).
5. **Error / exception tracking** (e.g. Sentry, Rollbar).
6. **Product analytics warehouse** (e.g. Databricks, Snowflake, BigQuery).

Start one read-only investigator sub-agent per MCP that could bear on the question, all at once, with your tool access so it can reach its MCP. Each gets `references/investigator-prompt.md`, its category's playbook from `references/source-playbook.md` (adapted to the actual MCP), `references/sources/incident-postmortem.md` when the code looks defensive, the seed context, and the user's question. A category with no MCP, or one that can't bear on the question (error tracking for a build-time script), gets no investigator. Record it, with the reason, for Sources consulted.

Chase every lead that points into source control yourself. If a lead points into another MCP's source and bears directly on the question, follow it yourself with that MCP's read-only tools. Record every other lead as a gap in What we don't know.

## Step 4. Synthesize

Write the answer yourself from `references/answer-guide.md`: weigh the evidence, surface contradictions, tier every claim, and spot-check any citation you're unsure of before you rely on it. You may add context from the conversation, but every claim keeps its tier.

The tier hedges ("appears to", "likely", "suggests") are required. When you apply the unslop skill to the answer, keep every hedge that marks a claim's tier.

## Output format

Keep the confidence separation intact, and keep Sources consulted as one line per evidence category, including the ones that returned nothing or were skipped, with the reason.

After the Sources consulted block, if the user's `why` question is a precursor to actually changing this code, convert the lineage findings into a Preserve / Change / Avoid / Risk constraint set suitable for planning the change.
