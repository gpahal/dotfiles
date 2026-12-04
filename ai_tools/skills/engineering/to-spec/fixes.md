# Specs for review fixes

How the to-spec skill's process changes when the spec is for review findings the user accepted. The spec is then a **fix plan**, and it is the deliverable, so leave the code unchanged.

## Before step 1

1. **Collect.** The accepted findings are the ones the user names, after the skill name or in their own words ("all", "all but R3", "the blockers"). Take them from the review reports in the conversation, or from a file the user passes. If you can't tell which findings the user accepted, ask. Done when every accepted finding is listed with its `file:line` and the user's notes on it.
2. **Check.** Open the code behind each finding. If the code already fixes a finding, drop it. For every other finding, work out the smallest fix. Prefer deleting or narrowing code to adding a guard, an option, or a helper. Findings with one cause share one fix. Done when every finding has a fix or is dropped.

## Slug

Choose a slug that names the fixes and that no branch or `.scratch/` folder already uses. The build skill names its branch after the slug, and the reviewed feature's own folder keeps its spec.

## Seams

Most fixes need no new test. Sketch a seam only for a fix that changes behavior a caller depends on: name the existing test to extend, or the public interface a new test goes through.

## Open points

Each fix is an open point. A fix is small when one fix is clearly right and it stays local to the code the finding names. Beyond the conditions in step 3, a fix is a decision when it is large: it touches several modules, or rewrites more code than it patches.

## Template

Use this template in place of the spec template:

<fix-plan-template>

# Fixes: <the review's scope line>

## Fixes

A numbered list in the order to make them, one entry per fix:

1. **<What is wrong>** (`file:line`, the finding's id, and who raised it). The fix, in a sentence or two. The test change, if the fix needs one.

## Decisions

Each decision the user made, as the question and their answer. Then each call you made on a small fix that another engineer might have made differently, with the reason.

## Testing decisions

The seams, or "No test changes" when no fix needs one.

## Out of scope

The findings the user declined, and the findings you dropped as already fixed, each with the reason.

</fix-plan-template>

## After saving

Report the fix plan's path, each fix in one line, and the calls you made for the user. Then stop. The user implements the fix plan by running the build skill on the slug, or by asking you to.
