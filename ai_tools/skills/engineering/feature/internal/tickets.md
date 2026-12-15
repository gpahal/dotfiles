# Tickets and resume

For a requested breakdown show the numbered end-to-end slices. Put blockers first and settle material choices with the normal question rules. Save each new ticket as `.scratch/<slug>/tickets/<NN>-<ticket-slug>.md`, starting at 01. Preserve existing files and statuses.

```md
# <NN>: <Title>

**What to build:** <observable behavior>

**Blocked by:** <ticket numbers or titles, or None (can start immediately)>

**Status:** ready

- [ ] <acceptance criterion>
```

1. Resolve numbers and titles against all tickets. Prioritize these checks before implementation. Before edits, report ambiguous or missing dependencies and cycles with the faulty edges. Resolve them with the user.
2. On resume verify progress against files, tests and recorded evidence, even for completed tickets. For a branch run inspect [integration state](branches.md) first. Resume partial work in place. Return unfinished tickets with no remaining work in progress to `ready`. Reopen stale completions and recheck their dependents.
3. Start only `ready` tickets whose dependencies are `done`. Mark each `in-progress`. Check off each verified criterion. Mark `done` only when integrated and passing.
4. For an obstacle mark `blocked` with a **Blocker:** line and preserve partial work. Continue independent work only if isolated from it. When nothing else can proceed, ask about unresolved blockers together. Resume resolved tickets, report any left blocked and their dependents. Never describe a partial build as complete.
