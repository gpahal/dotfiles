---
name: internal-open-pr
description: Open or update a pull request only.
---

Draft text only for an assessment or writing request. Require explicit publication permission to open or update a PR. An explicit request to open a PR includes the necessary push of existing commits on the intended topic branch, subject to project rules. Never push the default branch or commit pending edits. In full delivery apply [deliver](../deliver/SKILL.md) gates before pushing or publishing.

Check branch, base and existing PR. Lead the title with the benefit. Write the problem, fix and evidence. Check both title and body for secrets and private details. Remove them before publishing. Push only the intended branch if necessary. Update an existing PR or create one ready for review unless a draft was requested. Use T3 PR tools or `gh pr create`. On GraphQL rate limits outside T3 use the REST pulls endpoint with the same fields and draft state. Return the URL and stop.
