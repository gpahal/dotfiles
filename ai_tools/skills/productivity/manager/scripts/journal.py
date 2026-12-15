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


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def git(*args, cwd=None):
    return subprocess.check_output(["git", *args], cwd=cwd, timeout=3)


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
    "claim": ({None}, "claimed"),
    "started": ({"claimed"}, "running"),
    "question": ({"claimed", "running"}, "blocked"),
    "answer": ({"blocked"}, "answered"),
    "ack": ({"answered"}, "running"),
    "stop": ({"claimed", "running", "blocked", "answered"}, "stopped"),
    "done": ({"running"}, "done"),
    "cleaned": ({"done", "stopped"}, "cleaned"),
}


def apply(state, event, owners):
    owner, job, action = event["owner"], event["job"], event["action"]
    require(event["seq"] == state["seq"] + 1, "Stale sequence. Read the journal again.")
    if action in ("start", "takeover"):
        require(owner not in owners, "Owner ID already used. Choose a fresh ID.")
        owners.add(owner)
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
        elif action in transitions:
            allowed, target = transitions[action]
            require(job != "-" and state["jobs"].get(job) in allowed, "Invalid job transition")
            state["jobs"][job] = target
        else:
            require(action in ("decision", "lesson", "note"), "Unknown action")
            require(job == "-" or job in state["jobs"], "Unknown job")
    state["seq"] = event["seq"]


def main(args):
    require(not args or len(args) == 6, "Usage: journal.py [OWNER SEQ EVENT JOB ACTION DETAIL]")
    state = {"owner": None, "seq": 0, "jobs": {}}
    seen = {}
    owners = set()
    stream = journal(bool(args))
    if stream is None:
        print(json.dumps(dict(state, events=[])))
        return
    with stream:
        lock(stream, bool(args))
        stream.seek(0)
        for line in stream:
            require(line.endswith(b"\n"), "Incomplete last entry. Preserve the log for recovery.")
            event = json.loads(line)
            require(event["id"] not in seen, "Duplicate event in journal")
            apply(state, event, owners)
            seen[event["id"]] = event
        if args:
            owner, seq, key, job, action, detail = args
            require(all(a.strip() for a in args), "Empty field")
            event = dict(owner=owner, seq=int(seq) + 1, id=key, job=job, action=action, detail=detail)
            if key in seen:
                require(all(seen[key][k] == v for k, v in event.items()), "Event ID collision")
                state["result"] = "duplicate"
            else:
                apply(state, event, owners)
                event["time"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
                stream.write((json.dumps(event) + "\n").encode())
                stream.flush()
                os.fsync(stream.fileno())
                state["result"] = "recorded"
        else:
            state["events"] = list(seen.values())
    print(json.dumps(state))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except BlockingIOError:
        sys.exit("Journal busy. Reconcile before retrying.")
    except (KeyError, TypeError, ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"Journal unavailable. Check Git, ignore rules, permissions or integrity ({type(error).__name__}).")
