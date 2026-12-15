# Replay a recurring mistake

Use the current conversation by default. Read additional history only for the requested range and repository. Check local commits, reverts and authorized review comments. For transcripts, filter by time and verify repository membership from metadata before accessing message content.

- List exact canonical checkout roots with `git worktree list --porcelain`. Match the recorded working directory to a verified checkout of this repo. A parent directory, path prefix or encoded slug alone proves nothing. Skip deleted, ambiguous or unrelated checkouts.
- For Codex use the `session_meta` working directory under the applicable Codex home's `sessions/`. For Claude use session metadata in each authorized account's `projects/` directory (`~/.claude`, `~/.claude-*`, `$CLAUDE_CONFIG_DIR`). Use only metadata fields to establish identity. If unavailable without reading messages, skip the session. State coverage gaps.
- Within verified sessions inspect only relevant errors, corrections, repeated commands and reverted edits. Never put transcript text in the log or send it to other agents.

Require two independent occurrences for a pattern. Cite each by date and location. A single bug supports a direct reproduction only. Rank by impact and pick one cause within scope. For a report, stop with evidence and recommendations.

Reproduce the problem before changing anything. Remove the cause or extend an existing check first. Prefer structural fixes, then types or lint, a behavioral test, a hook and finally guidance for a judgment call. Use the internal-write-agent-docs skill for agent guidance. Replay the original cases and show each new check failing on the old mistake and passing after the fix. Report proposed global fixes separately. Never edit global setup.
