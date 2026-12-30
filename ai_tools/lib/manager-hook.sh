# shellcheck shell=bash

# The command Claude Code and Codex run when you send a message and after the chat was shortened, which
# adds hq's hand-over in a manager's thread. It is the copy the skills step installs, does nothing
# until that step has run, and never fails, since it runs in every session. It has no quotes, as each
# step puts it in a jq string. Codex keys your trust in the hook to this text.
# shellcheck disable=SC2034,SC2088 # the steps that source this read it; the client's shell expands the ~
MANAGER_HOOK_COMMAND="[ ! -f ~/.agents/skills/manager/scripts/role-hook.py ] || python3 ~/.agents/skills/manager/scripts/role-hook.py || true"
