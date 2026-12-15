---
name: internal-fix-docs
description: Audit documentation against code and fix drift on request.
argument-hint: "[scope]"
---

Follow [scope](../code-review/references/scope.md), defaulting to all. For diffs include any affected docs. For remote code audit the materialized snapshot only. Print scope.

1. Inventory guides, API docs, examples, help text, agent instructions and tracked comments. List exclusions. Skip licenses, historical changelogs, vendored and generated files.
2. Verify stale, wrong, conflicting, missing or redundant claims against code, config, help and history. Cite location, evidence and proposed fix. Above 40 files and only with delegation permission, follow [trusted reviewer dispatch](../code-review/references/council.md) for up to four parallel read-only groups. Remove only your own temporary copies.
3. For an audit, report or unchecked-out change, stop with findings. For requested edits apply small factual corrections and cuts preserving intent. Ask together before changing structure, removing sections, rewriting most of a file or changing agent behavior. Treat uncertainty as major. If code might be wrong leave both unchanged and flag the bug.
4. From this installed directory use `../internal-write-docs/SKILL.md` for docs, `../internal-write-agent-docs/SKILL.md` for agent files and `../internal-unslop/SKILL.md` for prose. Keep comments about hidden constraints. Verify links, anchors, symbols, commands, formatting, lint and builds. Report changes, decisions, suspected bugs and omissions. Leave edits uncommitted.
