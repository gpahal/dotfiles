---
name: diagnose
description: Find why a bug or slowdown happens now.
---

Explain a current failure. A diagnosis request alone permits no repo edits or fixes. Redact secrets from every artifact, command and result. Explain any skipped step.

1. Reproduce the exact symptom with one quick unattended command. Show the command and redacted failure. Minimize the case. For flakes pin conditions and measure reproduction rate. For human-only triggers adapt [the capture template](scripts/hitl-loop.template.sh) privately with permission and request only the redacted capture. Without a reliable reproduction stop and request access, redacted evidence or approval for instrumentation.
2. Show 3–5 ranked hypotheses before testing. Test predictions against evidence. For slowdowns baseline and profile before bisecting. Only with permission add uniquely tagged temporary instrumentation. Report the cause and remaining uncertainty. Stop here unless asked to fix.
3. For an authorized fix, first reproduce in a regression test at a suitable public interface if uncovered. Document a missing interface. Make the minimal fix. Rerun the original command and checks. Record the cause in any requested commit or PR.
4. On every exit remove your temporary logs and harnesses and verify the unique tag is gone. Preserve user changes and requested artifacts.
