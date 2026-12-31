"""Adds hq's hand-over to what the owner writes in a manager's thread, and again after the chat was
shortened.

Claude Code and Codex run it on UserPromptSubmit and SessionStart, in every session. It prints
nothing unless T3 Code runs the thread and hq knows it as a manager's, and any failure prints nothing
too: a manager that got no hand-over asks for one with hq's hand_over tool.
"""

import json
import os
import re
import sys
import urllib.request

URL = "http://127.0.0.1:3775/hand-over"
# hq's own messages bring theirs
BROUGHT = re.compile(r"\[hq \d+, \d\d:\d\d, ")


def main():
    thread = os.environ.get("T3CODE_THREAD_ID")
    call = json.load(sys.stdin)
    event = call.get("hook_event_name")
    shortened = event == "SessionStart" and call.get("source") == "compact"
    # A manager's own helper has its thread ID too
    if call.get("agent_id") or not thread or not (shortened or event == "UserPromptSubmit") or BROUGHT.search(str(call.get("prompt"))[:1000]):
        return
    request = urllib.request.Request(os.environ.get("HQ_HAND_OVER_URL", URL), json.dumps({"thread": thread, "full": shortened}).encode(),
                                     {"Content-Type": "application/json"})
    # No proxy from the environment, which would see it
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(request, timeout=8) as answer:
        print(json.load(answer)["text"], end="")


try:
    main()
except Exception:  # it runs in every session, so it never gets in the way
    pass
