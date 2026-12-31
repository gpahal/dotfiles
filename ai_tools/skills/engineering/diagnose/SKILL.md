---
name: diagnose
description: Finds why a bug or slowdown happens now.
argument-hint: "[what goes wrong]"
---

# Diagnose

Find the cause. Fix it only if asked, with the feature skill. Keep secrets out of commands and output.

1. **Reproduce it** with one quick command that needs nobody, and make the case as small as you can. For one that comes and goes, measure how often. For one that needs a person, adapt [the capture script](scripts/hitl-loop.template.sh) and ask the owner to run it. If you can't reproduce it, say what access or evidence you need.
2. **List three to five possible causes**, likeliest first, each with something you can check that would rule it out. Then check them. For a slowdown, measure and profile first. Tag any logging you add, so you can find it again.
3. **Report the cause**, the evidence that leads to it, what you ruled out, and what is still uncertain. Suggest the fix, and what let this through.

Remove your logging and scripts at the end, and check that none is left.
