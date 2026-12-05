---
name: to-spec
description: "Turns the current conversation, or the review findings you accepted, into a spec saved in the repo, asking you only the open decisions."
disable-model-invocation: true
argument-hint: "[accepted findings]"
---

This skill takes the current conversation context and codebase understanding and produces a spec. Settle each small **open point** yourself, and put every **decision** to the user.

Choose a slug for the feature and save the spec as markdown at `.scratch/<feature-slug>/SPEC.md` in the repo. Tickets for the feature later go beside it under `.scratch/<feature-slug>/tickets/`, so pick a slug that names the feature, not the conversation.

If the spec is for review findings the user accepted, read [`fixes.md`](fixes.md) before step 1. It adds two steps and replaces the template.

## Process

1. Read any research files under `.scratch/research/` that bear on the feature.

2. Sketch out the seams at which you're going to test the feature.

3. List the open points: every unresolved question, doubt about what the user meant, and choice nobody made that the spec depends on. Look up a fact yourself instead of asking for it. An open point is small when one answer is clearly right, and you settle it yourself. An open point is a decision when any of these holds:

   - It changes design: a module boundary, a type other modules use, or which module owns a job.
   - It changes a public API, a wire format, a schema, or behavior the user already agreed.
   - It has two or more reasonable answers that differ in more than style.
   - It decides what is in or out of scope.
   - It adds a dependency.
   - Only the user can answer it, such as what they meant or what they prefer.

   If you can't tell which an open point is, it is a decision.

4. Put every decision to the user in one round through the question tool, each with your recommended answer first. Ask in the same round whether the seams from step 2 match their expectations. A decision that depends on another decision's answer waits for the next round. Done when no decision is open.

5. Write the spec using the template below, then save it as `.scratch/<feature-slug>/SPEC.md`.

<spec-template>

## Problem statement

## Solution

## User stories

## Implementation decisions

## Testing decisions

- The seams under test: the public interfaces the tests go through, as agreed with the user

## Out of scope

## Further notes

</spec-template>
