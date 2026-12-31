# Split into tickets

Save each as `.scratch/<slug>/tickets/<NN>-<name>.md`:

```md
# <NN>: <Title>

**Build:** <what someone can see working afterwards>
**Waits for:** <ticket numbers, or none>
**Status:** ready | in progress | blocked: <why> | done

- [ ] <how to tell it works>
```

- Make each a slice that works from end to end. Two tickets that change the same code wait for each other or become one.
- Build ready tickets in order. Give independent ones to parallel agents, each in its own worktree on a branch from the feature's branch. Squash each back as `<NN>: <title>`, and run the shared checks once on the result.
- Mark a ticket done only when it is merged into the feature's branch and passes.
- When you resume, check statuses against the code and Git history first. Reopen what no longer holds.
- When a ticket is blocked, go on with the others, then ask about all blockers together.
- Deliver the whole feature at the end, unless the owner wants each ticket on its own.
