---
name: internal-write-agent-docs
description: Explain, write or review SKILL.md, agents/openai.yaml, AGENTS.md and CLAUDE.md for this repo.
---

For skills first read [skill mechanics](SKILL-MECHANICS.md) for packaging, discovery, paths and cross-skill calls. For an audit give findings only. Edit only within the requested scope.

1. Define the trigger and result. Put the shortest distinctive description in always-loaded guidance. Give one trigger per distinct use and distinguish the closest wrong match. Keep routing separate from authorization.
2. Put shared constraints and critical decisions before the steps. State inputs, authority, stop conditions and evidence. Order steps by dependency. Give each a concrete action and observable completion condition. Name the fallback for missing evidence.
3. Keep one source per rule. Keep frequent instructions inline. Link long or rare procedures with an exact loading condition and resolvable path. Avoid circular or hidden mandatory reads. Prefer enforceable checks and references to stale copies of discoverable facts.
4. Use one project term per concept. Lead with conditions. Prefer positive, imperative sentences with explicit actors and objects. Reserve prohibitions for guardrails and give the safe action. Keep articles, verbs and unambiguous pronouns. Preserve behavior outside the change.
5. Remove redundant rules and examples. Check links, commands, client metadata and actual selection for intended and nearby unrelated requests. For explicitly authorized blind comparisons use improve. Count descriptions and all loaded references as well as the entry file. Report unverified behavior.
