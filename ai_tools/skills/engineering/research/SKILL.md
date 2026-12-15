---
name: research
description: Research a question using primary sources and save findings.
---

For a quick question answer in chat without broad searches or file writes. Stop unless the user requested research.

For explicit research, check each question against primary sources such as code, official docs, specifications and first-party APIs. Stop when every part is answered or the responsible sources are silent. Cite each finding directly and flag conflicting or missing evidence.

Use the question as title, then Answer, Findings and any Open questions. Save the report under `.scratch/research/<research-slug>.md` unless asked for chat only. Preserve existing work. Return the answer and report path.
