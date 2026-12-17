"""Reminds a conversation that it is the project's active manager once its context was compacted.

Claude Code and Codex run it on SessionStart, which they also fire after compaction and on resume.
Antigravity has no such event, so it runs before each model call there and looks for a checkpoint,
agy's compaction, newer than the last reminder in the transcript. It prints nothing unless the
journal says that this conversation, by the ID its client passes, owns the manager role. The
environment's IDs don't count: an agent the manager's shell starts inherits them. Any failure prints
nothing, since the hook runs in every session.

With --check it isn't a hook: an Antigravity agent runs it after a compaction, as
ai_tools/antigravity/GEMINI.md tells it to, since T3 Code's agy doesn't run these hooks. It always
answers, for the ID that agy sets for each conversation. When it can't read the journal, as in agy's
sandbox, or the journal can't tell, it says so rather than that the role is gone.
"""

import json
import os
from pathlib import Path
import sys

sys.dont_write_bytecode = True  # this directory is an installed copy
import journal

MARKER = "[manager role reminder]"
SKILL = Path(__file__).resolve().parent.parent / "SKILL.md"


def compacted(transcript):
    """Whether agy's transcript, a step per line, has no reminder after its last checkpoint, whose own
    summary can quote an earlier one. Quotes inside a step's content are escaped, so the pattern
    matches only a step's own type."""
    _, checkpoint, rest = Path(transcript).read_bytes().rpartition(b'"type":"CHECKPOINT"')
    return bool(checkpoint) and MARKER.encode() not in rest.partition(b"\n")[2]


def reminder(state):
    tasks = sum("closed" not in task for task in state["tasks"].values())
    jobs = list(state["jobs"].values())
    ended = jobs.count("done") + jobs.count("stopped")
    unfinished = len(jobs) - ended - jobs.count("cleaned")
    return (f"{MARKER} This conversation is still the active project manager: owner {state['owner']}, "
            f"journal sequence {state['seq']}, {tasks} open tasks, {unfinished} unfinished jobs, "
            f"{ended} ended but not cleaned up. Before anything else reread {SKILL} and recover as it says. Until the user releases the role, delegate the work, "
            "run one-off commands only in the background, and never block, wait or poll.")


def active():
    """The journal's state when the project has an active manager, else None"""
    stream = journal.journal(False)
    if stream is None:
        return None
    with stream:
        journal.lock(stream, False)
        state = journal.replay(stream)[0]
    return state if state["owner"] else None


def main():
    call = json.load(sys.stdin)
    antigravity = "conversationId" in call
    if call.get("agent_id"):
        return
    os.chdir(call.get("cwd") or call["workspacePaths"][0])
    state = active()
    if state is None or call["conversationId" if antigravity else "session_id"] not in state["conversations"]:
        return
    # Last, since it reads a whole transcript before each of agy's model calls
    if antigravity and not compacted(call["transcriptPath"]):
        return
    if antigravity:
        print(json.dumps({"injectSteps": [{"systemMessage": {"systemMessage": reminder(state)}}]}))
    else:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "SessionStart",
                                                 "additionalContext": reminder(state)}}))


def check():
    state = active()
    mine = journal.yours(state, os.environ.get("ANTIGRAVITY_CONVERSATION_ID")) if state else False
    if mine:
        return reminder(state)
    if mine is None:
        return (f"The journal can't tell whether this conversation is manager {state['owner']}. If your summary "
                f"says it is, keep that role: before anything else reread {SKILL} and recover as it says. "
                "Otherwise continue as usual.")
    return "This conversation is not a project manager. Continue as usual."


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["--check"]:
            print(check())
        else:
            main()
    except (Exception, SystemExit):
        if sys.argv[1:] == ["--check"]:
            print("Couldn't read the manager journal from here. In a sandbox, run this again outside it. If your "
                  "summary says you manage this project, keep that role until the check succeeds. Otherwise "
                  "continue as usual.")
