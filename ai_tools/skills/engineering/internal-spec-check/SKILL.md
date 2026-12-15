---
name: internal-spec-check
description: Check compliance with a spec and coding standards.
argument-hint: "[scope] [spec-path]"
---

Review only. For bugs use code-review. Run separate standards and spec passes locally. Only for authorized delegation follow [trust and dispatch](../code-review/references/council.md).

1. Follow [scope and snapshot verification](../code-review/references/scope.md). With a frozen snapshot use only its delta, final files, rules, standards and plan or inline reproduction. Report missing or unverifiable inputs as incomplete. Never substitute checkout files.
2. Otherwise use the supplied goal and reproduction or named spec, excluding the spec path from code scope. Fall back to matching `.scratch/<slug>/SPEC.md` and tickets. If missing ask, then disclose any skipped pass. Check applicable rules, CODING_STANDARDS.md and CONTRIBUTING.md.
3. Under **Standards** cite the exact rule and location for each violation. Separate judgment calls such as duplicate logic or unclear boundaries. Skip automated style checks. Under **Spec** quote each unmet, partial, incorrect or extra behavior against its requirement. Keep the two reports separate. End with counts and worst finding per pass.
