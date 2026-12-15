---
name: internal-walkthrough
description: Generate a shell wizard for manual setup.
---

Create a human-operated Bash wizard only on request. Default to a disposable scratch script. Ask before reading or editing `.env` or `.env.*`, including examples. Even after approval inspect only key names. Filter locally so values never enter tool output. Keep secrets out of chat and source.

1. Check setup docs, config examples and CI. Confirm ordered stages, exact UI or command path, value source, destination, secrecy and actions without captured values. Verify unfamiliar steps against current docs. Resolve gaps before writing.
2. Copy [template.sh](template.sh). Preserve the library above the STAGES marker. Replace sample stages and banner. Set TOTAL_STAGES. Keep each stage on one screen. Open URLs first. Use ask_secret for hidden input, write_env for persistence and set_secret or set_var only when CI needs it. Confirm before irreversible steps. Finish with a summary.
3. Make executable. Run `bash -n` and shellcheck when available. Statically trace every value and match secret names to CI references. Never run the interactive script. Give the run command. Link a requested reusable wizard from the README. No commit without authorization.
