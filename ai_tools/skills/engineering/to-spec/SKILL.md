---
name: to-spec
description: "Turns the current conversation, or the review findings you accepted, into a spec saved in the repo, asking you only the open decisions."
disable-model-invocation: true
argument-hint: "[accepted findings]"
---

This skill takes the current conversation context and codebase understanding and produces a spec. Synthesize it from what you already know. Settle each small **open point** yourself, and put every **decision** to the user.

Choose a slug for the feature and save the spec as markdown at `.scratch/<feature-slug>/SPEC.md` in the repo. Tickets for the feature later go beside it under `.scratch/<feature-slug>/tickets/`, so pick a slug that names the feature, not the conversation.

If the spec is for review findings the user accepted, read [`fixes.md`](fixes.md) before step 1. It adds two steps and replaces the template.

## Process

1. Explore the repo to understand the current state of the codebase, if you haven't already. Read any research files under `.scratch/research/` that bear on the feature. Use the codebase's existing vocabulary throughout the spec.

2. Sketch out the seams at which you're going to test the feature. Existing seams should be preferred to new ones. Use the highest seam possible. If new seams are needed, propose them at the highest point you can. The fewer seams across the codebase, the better. The ideal number is one.

3. List the open points: every unresolved question, doubt about what the user meant, and choice nobody made that the spec depends on. Look up a fact yourself instead of asking for it. An open point is small when one answer is clearly right, and you settle it yourself. An open point is a decision when any of these holds:

   - It changes design: a module boundary, a type other modules use, or which module owns a job.
   - It changes a public API, a wire format, a schema, or behavior the user already agreed.
   - It has two or more reasonable answers that differ in more than style.
   - It decides what is in or out of scope.
   - It adds a dependency.
   - Only the user can answer it, such as what they meant or what they prefer.

   If you can't tell which an open point is, it is a decision.

4. Put every decision to the user in one round through the question tool, each with your recommended answer first. Ask in the same round whether the seams from step 2 match their expectations. Write each question to stand alone: name the open point and the fact the decision rests on. A decision that depends on another decision's answer waits for the next round. Done when no decision is open.

5. Write the spec using the template below, then save it as `.scratch/<feature-slug>/SPEC.md`. Under Implementation decisions, record each decision the user made, and each open point you settled that another engineer might have settled differently, with the reason.

<spec-template>

## Problem statement

The problem that the user is facing, from the user's perspective.

## Solution

The solution to the problem, from the user's perspective.

## User stories

A numbered list of user stories, one per distinct behavior the feature adds, covering every behavior the conversation settled. Each user story should be in the format of:

1. As an <actor>, I want a <feature>, so that <benefit>

<user-story-example>
1. As a mobile bank customer, I want to see balance on my accounts, so that I can make better informed decisions about my spending
</user-story-example>

## Implementation decisions

A list of implementation decisions that were made. This can include:

- The modules that will be built/modified
- The interfaces of those modules that will be modified
- Technical clarifications from the developer
- Architectural decisions
- Schema changes
- API contracts
- Specific interactions

Leave out specific file paths and code snippets, since they go stale fast.

Exception: if the conversation produced a snippet that encodes a decision more precisely than prose can (state machine, reducer, schema, type shape), inline it within the relevant decision. Trim to the decision-rich parts, not a working demo, just the important bits.

## Testing decisions

A list of testing decisions that were made. Include:

- A description of what makes a good test (only test external behavior, not implementation details)
- Which modules will be tested
- The seams under test: the public interfaces the tests go through, as agreed with the user
- Prior art for the tests (i.e. similar types of tests in the codebase)

## Out of scope

A description of the things that are out of scope for this spec.

## Further notes

Any further notes about the feature.

</spec-template>
