---
name: to-tickets
description: Breaks a plan, spec, or conversation into tracer-bullet tickets that declare their blockers, saved in the repo.
disable-model-invocation: true
---

# To tickets

Break a plan, spec, or conversation into a set of **tickets**: tracer-bullet vertical slices, each declaring the tickets that **block** it.

Save one markdown file per ticket under `.scratch/<feature-slug>/tickets/` in the repo. If the feature already has a spec at `.scratch/<feature-slug>/SPEC.md`, reuse its slug so the tickets sit beside it; otherwise choose a slug that names the feature.

Present the proposed breakdown as a numbered list.

Iterate until the user approves the breakdown.

Save the approved tickets. Write one file per ticket at `.scratch/<feature-slug>/tickets/<NN>-<ticket-slug>.md`, numbered from `01` in dependency order (blockers first). Each file's "Blocked by" lists the numbers/titles it depends on. Use the ticket template below: one ticket per file, never a single combined file.

Every ticket starts with **Status:** `ready`.

<ticket-template>

# <NN>: <Ticket title>

**What to build:** the end-to-end behaviour this ticket makes work, from the user's perspective, not a layer-by-layer implementation list.

**Blocked by:** the numbers/titles of the tickets that gate this one, or "None (can start immediately)".

**Status:** ready

- [ ] Acceptance criterion 1
- [ ] Acceptance criterion 2

</ticket-template>
