# Skill examples

One example per skill. Type `/name` in Claude Code and `$name` in Codex. Everything after the name is plain words, so say what you want.

## Feature workflow

```
/research does Postgres 17 logical replication copy sequences?
/grill my plan to move sessions from cookies to tokens
/to-spec
/architect the rate limiter from the spec
/best-of 3 design the cache key format
/to-tickets
/build rate-limiter
/tdd add retry with backoff to the upload client
```

## Review

```
/code-review
/code-review deep #482 --comment
/code-review-council high the last commit
/code-review-council --proof since main
/code-review-loop
/code-review-loop --fix
/code-review-council-loop since main
/code-review-council-loop with Sonnet and Astra, Astra non-blocking, since main
/spec-check .scratch/rate-limiter/SPEC.md
/to-spec the findings I accepted, all but R3
/build rate-limiter-fixes
```

## PRs and unattended runs

```
/open-pr
/babysit-pr #482
/ship with proof
/land
/autopilot make the parser test suite pass, then ship
/autopilot cut cold start below 300 ms, at least 15 attempts
```

## Bugs, docs, and manual steps

```
/diagnose checkout sometimes returns a 500 after the deploy
/why does the upload client retry 7 times?
/fix-docs since main
/walkthrough set up Stripe keys and the CI secrets for this repo
```

## Writing

```
/write-docs write the README section for the new export command
/unslop the PR description
/write-agent-docs tighten AGENTS.md
/trim-agent-docs AGENTS.md
```

## In a long conversation

```
/catch-up
/simpler
/decisions since the last commit
/handoff the migration is half done, next session finishes the backfill
/retro last two weeks
```
