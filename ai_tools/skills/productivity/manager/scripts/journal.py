"""Local manager journal. Every writer uses the same inode and optimistic revision."""

import datetime
import fcntl
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import time


# Each client's ID for the conversation, in the environment of the commands it runs
CLIENT_IDS = ("CLAUDE_CODE_SESSION_ID", "CODEX_THREAD_ID", "ANTIGRAVITY_CONVERSATION_ID")


def client_id():
    """This conversation's ID, or None when several clients' are set: one client started the other
    from its shell, and nothing says which ID is this conversation's."""
    ids = [os.environ[name] for name in CLIENT_IDS if os.environ.get(name)]
    return ids[0] if len(ids) == 1 else None


def thread_id():
    """The T3 Code thread's ID. It stays the same when the thread moves to another client, but agents
    started from the thread's shell inherit it, so it only hints at whose conversation this is."""
    return os.environ.get("T3CODE_THREAD_ID")


def yours(state, conversation):
    """Whether the conversation is the active manager, or None when the journal can't tell"""
    recorded = state["conversations"]
    if conversation and conversation in recorded:
        return True
    if not conversation or not recorded or thread_id() in recorded:
        return None
    return False


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def git(*args, cwd=None):
    return subprocess.check_output(["git", *args], cwd=cwd, timeout=3, stderr=subprocess.DEVNULL)


def journal(write):
    entry = git("worktree", "list", "--porcelain", "-z").split(b"\0", 1)[0]
    require(entry.startswith(b"worktree "), "Missing main checkout")
    root = Path(os.fsdecode(entry[9:])).resolve(strict=True)
    require(git("rev-parse", "--show-toplevel", cwd=root).rstrip(b"\n") == os.fsencode(root),
            "Main checkout unavailable")
    relative = ".scratch/manager.jsonl"
    git("check-ignore", "-q", "--", relative, cwd=root)
    scratch = root / ".scratch"
    if write:
        scratch.mkdir(mode=0o700, exist_ok=True)
    elif not scratch.exists() and not scratch.is_symlink():
        return None
    directory = os.open(scratch, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(directory)
        require(info.st_uid == os.getuid() and not info.st_mode & 0o022,
                "Require user-owned .scratch without group or world write access")
        access = (os.O_RDWR | os.O_APPEND | os.O_CREAT) if write else os.O_RDONLY
        try:
            fd = os.open("manager.jsonl", access | os.O_NOFOLLOW | os.O_NONBLOCK,
                         0o600, dir_fd=directory)
        except FileNotFoundError:
            if write:
                raise
            return None
    finally:
        os.close(directory)
    info = os.fstat(fd)
    require(stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid()
            and info.st_nlink == 1 and not info.st_mode & 0o077, "Unsafe journal")
    return os.fdopen(fd, "a+b" if write else "rb")


def lock(stream, write):
    mode = fcntl.LOCK_EX if write else fcntl.LOCK_SH
    deadline = time.monotonic() + 0.2
    while True:
        try:
            fcntl.flock(stream, mode | fcntl.LOCK_NB)
            return
        except BlockingIOError:
            if time.monotonic() >= deadline:
                raise
            time.sleep(0.01)


# An unanswered question survives a correction or lesson. Stop/release never implies success.
transitions = {
    "queue": ({None}, "queued"),
    "claim": ({None, "queued"}, "claimed"),
    "started": ({"claimed"}, "running"),
    "question": ({"claimed", "running"}, "blocked"),
    "answer": ({"blocked"}, "answered"),
    "ack": ({"answered", "running"}, "running"),  # an answer, or a correction
    "stop": ({"queued", "claimed", "running", "blocked", "answered"}, "stopped"),
    "done": ({"running"}, "done"),
    "cleaned": ({"done", "stopped"}, "cleaned"),
}


def apply(state, event, owners):
    owner, job, action = event["owner"], event["job"], event["action"]
    require(event["seq"] == state["seq"] + 1, "Stale sequence. Read the journal again.")
    if action in ("start", "takeover"):
        require(owner not in owners, "Owner ID already used. Choose a fresh ID.")
        owners.add(owner)
        state["conversations"] = []
    if action == "takeover":
        require(job == "-" and state["owner"] and owner != state["owner"]
                and event["detail"] == "confirmed-inactive:" + state["owner"],
                "Expected explicit confirmation for the current lost owner")
        state["owner"] = owner
    elif action == "start":
        require(not state["owner"] and job == "-", "Another manager is active")
        state["owner"] = owner
    else:
        require(owner == state["owner"], "Not the active manager")
        if action == "off":
            require(job == "-", "Release the manager with job -")
            state["owner"] = None
            state["conversations"] = []
        elif action in transitions:
            allowed, target = transitions[action]
            require(job != "-" and state["jobs"].get(job) in allowed, "Invalid job transition")
            state["jobs"][job] = target
        else:
            require(action in ("decision", "lesson", "note"), "Unknown action")
            require(job == "-" or job in state["jobs"], "Unknown job")
    state["seq"] = event["seq"]
    # From every event, since a T3 Code thread can move to another client's session
    if state["owner"]:
        state["conversations"] += [i for i in event.get("conversation", []) if i not in state["conversations"]]


def replay(stream):
    """The state after every event in the journal, the events by ID, and every owner ID used."""
    state = {"owner": None, "seq": 0, "jobs": {}, "conversations": []}
    seen = {}
    owners = set()
    for line in stream:
        require(line.endswith(b"\n"), "Incomplete last entry. Preserve the log for recovery.")
        event = json.loads(line)
        require(event["id"] not in seen, "Duplicate event in journal")
        apply(state, event, owners)
        seen[event["id"]] = event
    return state, seen, owners


# Every result repeats the role, since a long or compacted conversation can lose the skill's text.
# It counts the cleaned jobs and leaves out their events, and who held the role before, unless
# everything is asked for.
def show(state, everything=False):
    if not everything:
        cleaned = {job for job, status in state["jobs"].items() if status == "cleaned"}
        state["jobs"] = {job: status for job, status in state["jobs"].items() if job not in cleaned}
        state["cleaned"] = len(cleaned)
        if "events" in state:
            state["events"] = [e for e in state["events"]
                               if e["job"] not in cleaned and e["action"] not in ("start", "off", "takeover")]
    if state["owner"]:
        state["yours"] = yours(state, client_id())
        skill = Path(__file__).resolve().parent.parent / "SKILL.md"
        state["role"] = (f"If you are owner {state['owner']}, you only manage: delegate the work, run one-off "
                         f"commands only in the background, and never block, wait or poll. If unsure, reread {skill}.")
    del state["conversations"]
    print(json.dumps(state))


def main(args):
    everything = args == ["--all"]
    if everything:
        args = []
    require(not args or len(args) == 6, "Usage: journal.py [--all | OWNER SEQ EVENT JOB ACTION DETAIL]")
    stream = journal(bool(args))
    if stream is None:
        show(dict(replay([])[0], events=[]))
        return
    with stream:
        lock(stream, bool(args))
        stream.seek(0)
        state, seen, owners = replay(stream)
        if args:
            owner, seq, key, job, action, detail = args
            require(all(a.strip() for a in args), "Empty field")
            event = dict(owner=owner, seq=int(seq) + 1, id=key, job=job, action=action, detail=detail)
            if key in seen:
                require(all(seen[key][k] == v for k, v in event.items()), "Event ID collision")
                state["result"] = "duplicate"
            else:
                event["conversation"] = [i for i in (client_id(), thread_id()) if i]
                apply(state, event, owners)
                event["time"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
                stream.write((json.dumps(event) + "\n").encode())
                stream.flush()
                os.fsync(stream.fileno())
                state["result"] = "recorded"
        else:
            state["events"] = list(seen.values())
    show(state, everything)


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except BlockingIOError:
        sys.exit("Journal busy. Reconcile before retrying.")
    except (KeyError, TypeError, ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"Journal unavailable. Check Git, ignore rules, permissions or integrity ({type(error).__name__}).")
