"""Reminds a conversation that it is the project's active manager once its context was compacted.

Claude Code and Codex run it on SessionStart, which they also fire after compaction and on resume.
Antigravity has no such event, so it runs before each model call there and looks for a checkpoint,
agy's compaction, newer than the last reminder in the transcript. It prints nothing unless the
journal says that this conversation, by the ID its client passes, owns the manager role. The
environment's IDs don't count: an agent the manager's shell starts inherits them. Any failure prints
nothing, since the hook runs in every session.

With --check it isn't a hook: an Antigravity agent runs it after a compaction, as
ai_tools/antigravity/GEMINI.md tells it to, since T3 Code's agy doesn't run these hooks. It always
answers, for the ID that agy sets for each conversation, which no other conversation inherits, and
says when it couldn't read the journal, as in agy's sandbox, rather than that the role is gone.
"""

import json
import os
from pathlib import Path
import sys

sys.dont_write_bytecode = True  # this directory is an installed copy
import journal

MARKER = "[manager role reminder]"


def compacted(transcript):
    """Whether agy's transcript has a checkpoint after the last reminder. Quotes inside a step's
    content are escaped, so the first pattern matches only a step's own type."""
    data = Path(transcript).read_bytes()
    checkpoint = data.rfind(b'"type":"CHECKPOINT"')
    return checkpoint > data.rfind(MARKER.encode())


def reminder(state):
    unfinished = sum(status not in ("done", "cleaned", "stopped") for status in state["jobs"].values())
    skill = Path(__file__).resolve().parent.parent / "SKILL.md"
    return (f"{MARKER} This conversation is still the active project manager: owner {state['owner']}, "
            f"journal sequence {state['seq']}, {unfinished} unfinished jobs. Before anything else reread "
            f"{skill} and recover as it says. Until the user releases the role, delegate the work, "
            "run one-off commands only in the background, and never block, wait or poll.")


def managed(conversation):
    """The state when the conversation is the active manager, else None"""
    stream = journal.journal(False)
    if stream is None:
        return None
    with stream:
        journal.lock(stream, False)
        state = journal.replay(stream)[0]
    return state if conversation in state["conversations"] else None


def main():
    call = json.load(sys.stdin)
    antigravity = "conversationId" in call
    if call.get("agent_id") or (antigravity and not compacted(call["transcriptPath"])):
        return
    os.chdir(call.get("cwd") or call["workspacePaths"][0])
    state = managed(call["conversationId" if antigravity else "session_id"])
    if state is None:
        return
    if antigravity:
        print(json.dumps({"injectSteps": [{"systemMessage": {"systemMessage": reminder(state)}}]}))
    else:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "SessionStart",
                                                 "additionalContext": reminder(state)}}))


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["--check"]:
            state = managed(os.environ["ANTIGRAVITY_CONVERSATION_ID"])
            print(reminder(state) if state else "This conversation is not a project manager. Continue as usual.")
        else:
            main()
    except (Exception, SystemExit):
        if sys.argv[1:] == ["--check"]:
            print("Couldn't read the manager journal from here. In a sandbox, run this again outside it. If your "
                  "summary says you manage this project, keep that role until the check succeeds. Otherwise "
                  "continue as usual.")
