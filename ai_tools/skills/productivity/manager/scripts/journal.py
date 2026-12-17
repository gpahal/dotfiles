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
    "batch": ({None}, "queued"),
    "claim": ({None, "queued"}, "claimed"),
    "started": ({"claimed"}, "running"),
    "question": ({"claimed", "running"}, "blocked"),
    "answer": ({"blocked"}, "answered"),
    "ack": ({"answered", "running"}, "running"),  # an answer, or a correction
    "stop": ({"queued", "claimed", "running", "blocked", "answered"}, "stopped"),
    "done": ({"running"}, "done"),
    "cleaned": ({"done", "stopped"}, "cleaned"),
}


def pending(state, job):
    return state["jobs"][job] not in ("done", "stopped", "cleaned")


def update_task(state, event):
    tasks = state["tasks"]
    key, action, detail = event["job"], event["action"], event["detail"]
    if action == "task":
        require(key != "-" and key not in tasks and key not in state["jobs"], "Expected a fresh task ID")
        tasks[key] = {"goal": detail, "jobs": [], "result": None}
        return
    require(key in tasks and "closed" not in tasks[key], "Expected an open task")
    task = tasks[key]
    if action == "decision":
        task["result"] = None
    elif action in ("complete", "cancel"):
        require(not any(pending(state, job) for job in task["jobs"]), "Task still has unfinished jobs")
        if action == "complete":
            require(detail == task["result"], "Expected the task's latest accepted job ID")
            require("batch" not in task or detail == task["batch"], "Task still needs an accepted batch")
        task["closed"] = action


def update_job(state, event):
    job, action = event["job"], event["action"]
    allowed, target = transitions[action]
    require(job != "-" and job not in state["tasks"] and state["jobs"].get(job) in allowed,
            "Invalid job transition")
    if action in ("queue", "batch"):
        ids = event.get("tasks", [])
        require(ids or action == "queue", "Expected a task ID")
        state["links"][job] = ids
        for key in ids:
            task = state["tasks"].get(key)
            require(task and "closed" not in task and job not in task["jobs"], "Expected distinct open tasks")
            if "batch" in task and task["result"] == task["batch"]:
                raise SystemExit("Batch accepted. Use a separate task for review or record a decision for changes.")
            if action == "batch":
                require("batch" not in task or not pending(state, task["batch"]), "Task already has a batch")
                task["batch"] = job
            elif "batch" in task and pending(state, task["batch"]):
                require(state["jobs"][task["batch"]] == "queued", "Batch already claimed. Reconcile it first.")
            task["jobs"].append(job)
    for key in state["links"].get(job, []):
        task = state["tasks"][key]
        batch = job == task.get("batch")
        if batch and action in ("claim", "done"):
            require(task["result"] and not any(pending(state, j) for j in task["jobs"] if j != job),
                    "Batch inputs are not ready")
        if action == "done":
            task["result"] = job
        elif (action == "stop" and not batch and state["jobs"][job] != "queued" and task["result"]
              and task["jobs"].index(job) > task["jobs"].index(task["result"])):
            # Dropping a queued job or stopping a superseded attempt leaves the accepted result intact.
            task["result"] = None
    state["jobs"][job] = target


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
            update_job(state, event)
        elif action in ("task", "complete", "cancel"):
            update_task(state, event)
        else:
            require(action in ("decision", "lesson", "note"), "Unknown action")
            if job in state["tasks"]:
                update_task(state, event)
            else:
                require(job == "-" or job in state["jobs"], "Unknown job")
    state["seq"] = event["seq"]
    # From every event, since a T3 Code thread can move to another client's session
    if state["owner"]:
        state["conversations"] += [i for i in event.get("conversation", []) if i not in state["conversations"]]


def replay(stream):
    """The state after every event in the journal, the events by ID, and every owner ID used."""
    state = {"owner": None, "seq": 0, "tasks": {}, "jobs": {}, "links": {}, "conversations": []}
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
# Keep evidence for open tasks even after their workers' checkouts are gone.
def show(state, everything=False):
    if not everything:
        closed = {key for key, task in state["tasks"].items() if "closed" in task}
        state["tasks"] = {key: task for key, task in state["tasks"].items() if key not in closed}
        linked = {job for task in state["tasks"].values() for job in task["jobs"]}
        cleaned = {job for job, status in state["jobs"].items() if status == "cleaned"}
        state["jobs"] = {job: status for job, status in state["jobs"].items() if job not in cleaned}
        state["cleaned"] = len(cleaned)
        if "events" in state:
            hidden = closed | (cleaned - linked)
            state["events"] = [e for e in state["events"]
                               if e["job"] not in hidden and e["action"] not in ("start", "off", "takeover")]
    del state["links"]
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
    require(not args or len(args) == 6 or (len(args) > 6 and args[4] in ("queue", "batch")),
            "Usage: journal.py [--all | OWNER SEQ EVENT ID ACTION DETAIL [TASK ...]]")
    stream = journal(bool(args))
    if stream is None:
        show(dict(replay([])[0], events=[]))
        return
    with stream:
        lock(stream, bool(args))
        stream.seek(0)
        state, seen, owners = replay(stream)
        if args:
            owner, seq, key, job, action, detail, *tasks = args
            require(all(a.strip() for a in args), "Empty field")
            event = dict(owner=owner, seq=int(seq) + 1, id=key, job=job, action=action, detail=detail)
            if tasks:
                event["tasks"] = tasks
            if key in seen:
                require(seen[key].get("tasks", []) == tasks and
                        all(seen[key][k] == v for k, v in event.items()), "Event ID collision")
                state["result"] = "duplicate"
            else:
                # Enforce links on new writes. Older journals can replay and retry their original events.
                if action in ("queue", "batch"):
                    require(tasks, "Expected a task ID")
                if action == "claim":
                    require(job in state["jobs"], "Queue a linked job before claiming it")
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
