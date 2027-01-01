# Skill examples

Say it in your own words, or start with `/name` in Claude Code and `$name` in Codex. Send each message separately.

## Build and deliver

An idea gets you a plan. "Build it" gets it built, reviewed and into the repo.

```text
/feature a filter in the PR inbox for reviews I owe
Exclude drafts.
Build it.
```

A clear fix needs no plan.

```text
/feature fix the filter showing drafts
```

Stop earlier or go further by saying so.

```text
/feature build the saved pr-inbox plan, but keep it local
/deliver
/deliver this and also merge
/deliver only open the PR
Is this ready to merge?
```

## Review

You get a ranked list. Nothing changes unless you ask.

```text
/code-review
/code-review PR 482 with a council, and post the findings
/code-review my plan, with Astra
/code-review since main and fix what you find
```

## Clean up

Each looks first, shows you a plan with numbered items, and asks which to do. Then it makes the changes and delivers them. Add "plan only" to stop there.

```text
/cleanup-tests
/cleanup-code the billing package
/cleanup-docs plan only
Clean up this repo.
```

## Write docs

You get the one document or section you asked for, without a plan.

```text
/write-docs write the README section for the new export command
/write-docs add the staging setup to AGENTS.md
```

## Find out

```text
/diagnose checkout sometimes returns a 500 after the deploy
/research does Postgres 17 logical replication copy sequences?
/research why does the upload client retry 7 times?
/improve get the tests under 30 seconds on this machine, keep every check
/improve find mistakes agents repeated in this repo this week, report only
```

## Think and read

```text
/grill my plan to move sessions from cookies to tokens
/catch-up
/unslop the PR description
```

## A manager for one area

In a T3 Code thread on the desktop, type the first line. Use `$manager` in Codex. Send the others whenever you like, while work goes on.

```text
/manager camera
Fix the flicker at start, and find out if we can read two cameras at once.
From now on, never touch the old camera.
Clean up the camera's tests.
What's running, and when is it done?
```

It writes down each request, asks its questions in the chat, and starts agents. For a cleanup, an agent looks first and the manager brings you the plan. A panel beside the chat shows what each agent does and how long it still takes. You get one message for each finished request, with what changed and how it was checked. `/catch-up` tells you what you missed.

```text
/manager off
```

If work is open, it asks whether to finish or cancel it. `/manager camera` in any thread brings the manager back with its rules and notes. [hq](../README.md#hq) has the details.
