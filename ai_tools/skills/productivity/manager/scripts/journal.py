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

sys.dont_write_bytecode = True
import artifacts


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


def project_root():
    entry = git("worktree", "list", "--porcelain", "-z").split(b"\0", 1)[0]
    require(entry.startswith(b"worktree "), "Missing main checkout")
    root = Path(os.fsdecode(entry[9:])).resolve(strict=True)
    require(git("rev-parse", "--show-toplevel", cwd=root).rstrip(b"\n") == os.fsencode(root),
            "Main checkout unavailable")
    return root


def journal(write, root=None):
    root = root or project_root()
    relative = ".scratch/manager.jsonl"
    git("check-ignore", "-q", "--", relative, cwd=root)
    scratch = root / ".scratch"
    if write:
        scratch.mkdir(mode=0o700, exist_ok=True)
    elif not scratch.exists() and not scratch.is_symlink():
        return None
    directory = os.open(scratch, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        require(artifacts.only_owner_writes(directory),
                "Require a user-owned .scratch that only you can write to")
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
    "prepared": ({"running"}, "verifying"),
    "stop": ({"queued", "claimed", "running", "blocked", "answered", "verifying"}, "stopped"),
    "done": ({"running", "verifying"}, "done"),
    "cleaned": ({"done", "stopped"}, "cleaned"),
}


def pending(state, job):
    return state["jobs"][job] not in ("done", "stopped", "cleaned")


def checks_passed(state, task):
    return not task.get("stale") and all(state["computes"][key].get("artifact") for key in task.get("checks", []))


def ready_batches(state):
    """Pick one compatible group per idle target, in dependency order."""
    busy = {target for job, target in state["targets"].items() if pending(state, job)}
    if "-" in busy:
        return {}
    groups = {}
    for name, task in state["tasks"].items():
        group = task.get("group")
        if (not group or "closed" in task or not task["result"] or task["result"] == task.get("batch")
                or not checks_passed(state, task) or any(pending(state, j) for j in task["jobs"])):
            continue
        target, base, suite = group
        if target not in busy:
            groups.setdefault((target, base, suite), []).append(name)

    ready = {}
    for (target, base, suite), candidates in groups.items():
        selected = []
        while candidates:
            before = len(selected)
            for name in candidates:
                if all(dep in selected or state["tasks"][dep].get("closed") == "complete"
                       for dep in state["tasks"][name]["needs"]):
                    selected.append(name)
            if len(selected) == before:
                break
            candidates = [name for name in candidates if name not in selected]
        if selected and target not in ready:
            ready[target] = dict(base=base, suite=suite, tasks=selected)
    return ready


def register_group(state, name, task, detail):
    require("batch" not in task or not pending(state, task["batch"]), "Reconcile active batch first")
    try:
        spec = json.loads(detail)
    except ValueError:
        raise SystemExit("Expected a group as a JSON object")
    require(isinstance(spec, dict), "Expected a group as a JSON object")
    group = [spec.get(k) for k in ("target", "base", "suite")]
    needs = spec.get("needs", [])
    require(all(isinstance(v, str) and v.strip() for v in group), "Expected target, base and suite")
    require(isinstance(needs, list) and all(isinstance(k, str) and k in state["tasks"] for k in needs),
            "Unknown dependency")
    todo, seen = list(needs), set()
    while todo:
        dep = todo.pop()
        require(dep != name, "Dependency cycle")
        if dep not in seen:
            seen.add(dep)
            todo.extend(state["tasks"][dep].get("needs", []))
    if task.get("group") and (task["group"] != group or task["needs"] != needs):
        require(not task["result"], "Record a decision and revalidate the changed inputs")
    task.update(group=group, needs=needs)


def digest(value):
    return len(value) == 64 and all(c in "0123456789abcdef" for c in value)


def compute(state, event):
    """One current attempt per fingerprint. Consumers depend on the check, never on its worker."""
    job, action, detail = event["job"], event["action"], event["detail"]
    if action == "compute":
        require(digest(detail), "Expected a SHA-256 compute key")
        check = state["computes"].get(detail)
        if not check or check.get("failed"):
            require(job != "-" and job not in state["jobs"] and job not in state["tasks"], "Expected fresh compute ID")
            state["jobs"][job] = "queued"
            state["keys"][job] = detail
            check = state["computes"][detail] = dict(job=job, requests=0)
        check["requests"] += 1
        for key in event["tasks"]:
            task = state["tasks"].get(key)
            require(task and "closed" not in task, "Expected open consumer task")
            checks = task.setdefault("checks", [])
            if detail not in checks:
                checks.append(detail)
        return

    require(job in state["keys"], "Expected a compute job")
    key = state["keys"][job]
    check = state["computes"][key]
    require(check["job"] == job, "Superseded computation")
    if action == "withdraw":
        task = state["tasks"].get(detail)
        require(task and "closed" not in task and key in task.get("checks", []), "Expected an open consumer")
        task["checks"].remove(key)
        if key in task.get("stale", []):
            task["stale"].remove(key)
    elif action == "invalidate":
        require(check.pop("artifact", None), "Expected a completed computation")
        check["failed"] = detail
    elif action == "claim":
        require(any(key in t.get("checks", []) and "closed" not in t for t in state["tasks"].values()),
                "No consumers")
    elif action == "done":
        require(digest(detail), "Expected the SHA-256 digest of the verified artifact or test receipt")
        check["artifact"] = detail
        check["stamp"] = event["stamp"]
    elif action == "stop":
        check["failed"] = detail


def update_task(state, event):
    tasks = state["tasks"]
    key, action, detail = event["job"], event["action"], event["detail"]
    if action == "task":
        require(key != "-" and key not in tasks and key not in state["jobs"], "Expected a fresh task ID")
        tasks[key] = {"goal": detail, "jobs": [], "result": None}
        return
    require(key in tasks and "closed" not in tasks[key], "Expected an open task")
    task = tasks[key]
    if action == "group":
        register_group(state, key, task, detail)
    elif action == "decision":
        task["result"] = None
        if task.get("checks"):
            task["stale"] = task["checks"].copy()
    elif action in ("complete", "cancel"):
        require(not any(pending(state, job) for job in task["jobs"]), "Task still has unfinished jobs")
        if action == "complete":
            require(checks_passed(state, task), "Unverified computations")
            require("group" not in task or "batch" in task, "Task needs integration")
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
        if action == "batch":
            state["targets"][job] = event.get("target", "-")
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
    if job in state["keys"] and action in ("claim", "done", "stop"):
        compute(state, event)
    if action == "prepared":
        require(job in state["targets"], "Only an integration worker can hand off a prepared batch")
    if action == "claim":
        state["active"][job] = 1 + event.get("grant", 0)
    elif action in ("prepared", "done", "stop"):
        state["active"].pop(job, None)
    if action == "done" and job in state["targets"]:
        state["integrations"][state["targets"][job]] = dict(job=job, evidence=event["detail"])
    for key in state["links"].get(job, []):
        task = state["tasks"][key]
        batch = job == task.get("batch")
        if batch and action in ("claim", "done"):
            require(checks_passed(state, task), "Unverified computations")
            require(task["result"] and not any(pending(state, j) for j in task["jobs"] if j != job),
                    "Batch inputs are not ready")
        if action == "done":
            task["result"] = job
        elif (action == "stop" and not batch and state["jobs"][job] != "queued" and task["result"]
              and task["jobs"].index(job) > task["jobs"].index(task["result"])):
            # Dropping a queued job or stopping a superseded attempt leaves the accepted result intact.
            task["result"] = None
    state["jobs"][job] = target


def apply(state, event, owners, root=None):
    owner, job, action = event["owner"], event["job"], event["action"]
    require(event["seq"] == state["seq"] + 1, "Stale sequence. Read the journal again.")
    if action not in ("start", "takeover"):
        require(owner == state["owner"], "Not the active manager")
        if root is not None:
            prepare(state, event, root)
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
        if action == "off":
            require(job == "-", "Release the manager with job -")
            state["owner"] = None
            state["conversations"] = []
        elif action in transitions:
            update_job(state, event)
        elif action in ("compute", "withdraw", "invalidate"):
            compute(state, event)
        elif action in ("task", "complete", "cancel", "group"):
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
    state.update(computes={}, keys={}, targets={}, active={}, integrations={})
    seen = {}
    owners = set()
    for line in stream:
        require(line.endswith(b"\n"), "Incomplete last entry. Preserve the log for recovery.")
        event = json.loads(line)
        require(event["id"] not in seen, "Duplicate event in journal")
        apply(state, event, owners)
        seen[event["id"]] = event
    return state, seen, owners


RECENT = 20  # Project-wide events a plain read shows


def closing(events, jobs):
    """The IDs of the last event that ended one of the jobs, if any."""
    ended = [e["id"] for e in events if e["job"] in jobs and e["action"] in ("done", "stop")]
    return ended[-1:]


def current(state):
    """The events to resume from, without who recorded them. Everything about unfinished jobs, but
    only the latest note of a queued one, and for each open task its own decisions, its latest note,
    and how its accepted and latest jobs ended."""
    events = state["events"]
    unfinished = {job for job in state["jobs"] if pending(state, job)}
    keep = {e["id"] for e in events if e["job"] in unfinished
            and not (e["action"] == "note" and state["jobs"][e["job"]] == "queued")}
    # By job, so the last one stays
    keep.update({e["job"]: e["id"] for e in events if e["job"] in unfinished and e["action"] == "note"}.values())
    for name, task in state["tasks"].items():
        if "closed" in task:
            continue
        own = [e for e in events if e["job"] == name]
        keep.update(e["id"] for e in own if e["action"] == "decision")
        keep.update([e["id"] for e in own if e["action"] == "note"][-1:])
        keep.update(closing(events, {task["result"]}))
        keep.update(closing(events, set(task["jobs"][-1:])))
    for key, check in state["computes"].items():
        if check["consumers"]:
            keep.update(closing(events, {job for job, k in state["keys"].items() if k == key}))
    project = [e for e in events if e["job"] == "-" and e["action"] not in ("start", "off", "takeover")]
    keep.update(e["id"] for e in project[-RECENT:])
    return [{k: v for k, v in e.items() if k not in ("owner", "conversation")} for e in events if e["id"] in keep]


# Every result repeats the role, since a long or compacted conversation can lose the skill's text.
# Keep evidence for open tasks even after their workers' checkouts are gone.
def show(state, everything=False):
    state["ready"] = ready_batches(state)
    for check in state["computes"].values():
        check["consumers"] = []
    for name, task in state["tasks"].items():
        if "closed" not in task:
            for key in task.get("checks", []):
                state["computes"][key]["consumers"].append(name)
    if not everything:
        closed = {key for key, task in state["tasks"].items() if "closed" in task}
        state["tasks"] = {key: task for key, task in state["tasks"].items() if key not in closed}
        cleaned = {job for job, status in state["jobs"].items() if status == "cleaned"}
        state["jobs"] = {job: status for job, status in state["jobs"].items() if job not in cleaned}
        state["cleaned"] = len(cleaned)
        if "events" in state:
            shown = current(state)
            state["omitted"] = len(state["events"]) - len(shown)
            state["events"] = shown
        state["computes"] = {k: c for k, c in state["computes"].items()
                             if c["consumers"] or c["job"] not in cleaned}
    del state["links"], state["keys"], state["targets"]
    if state["owner"]:
        state["yours"] = yours(state, client_id())
        skill = Path(__file__).resolve().parent.parent / "SKILL.md"
        state["role"] = (f"If you are owner {state['owner']}, you only manage: delegate the work, run one-off "
                         f"commands only in the background, and never block, wait or poll. If unsure, reread {skill}.")
    del state["conversations"]
    print(json.dumps(state))


def prepare(state, event, root):
    """Validate new work under the journal lock. Replay never depends on the live filesystem."""
    action, job, detail = event["action"], event["job"], event["detail"]
    tasks = event.get("tasks", [])
    if action == "batch" and not tasks:
        group = ready_batches(state).get(detail)
        require(group, "No ready group for this target")
        event.update(target=detail, tasks=group["tasks"])
    elif action in ("queue", "batch", "compute"):
        require(tasks, "Expected a task ID")
        if action == "batch":
            require(all(t in state["tasks"] for t in tasks), "Unknown batch task")
            require(not any(state["tasks"][t].get("group") for t in tasks), "Select grouped tasks by target")
    if action == "claim":
        require(job in state["jobs"], "Queue a linked job before claiming it")
        active = state["active"]
        reserve = 0
        if job not in state["keys"] and job not in state["targets"]:
            if ready_batches(state) or any(state["jobs"][j] == "queued" for j in (*state["keys"], *state["targets"])):
                reserve = 1
        require(len(active) + reserve < 10 and sum(active.values()) + reserve + event.get("grant", 0) < 25,
                "No worker capacity. Give ready integration and compute jobs priority.")
        if job in state["targets"]:
            target = state["targets"][job]
            require(not any(other != job and pending(state, other) and state["jobs"][other] != "queued"
                            and (name == target or "-" in (name, target))
                            for other, name in state["targets"].items()), "Target already integrating")
    if action == "done" and job in state["keys"]:
        try:
            event["stamp"] = artifacts.stamp(root, detail)
        except FileNotFoundError:
            raise SystemExit("Publish the artifact before accepting it")

    # Don't hash large artifacts under the lock. Workers verify bytes before use. Reject
    # replacement or removal since acceptance, including when reusing a completed check.
    keys = set()
    if action == "compute":
        keys.add(detail)
    if action == "complete":
        require(job in state["tasks"], "Expected an open task")
        keys.update(state["tasks"][job].get("checks", []))
    if action in ("claim", "done") and job in state["targets"]:
        for task in state["links"][job]:
            keys.update(state["tasks"][task].get("checks", []))
    for key in keys:
        check = state["computes"].get(key, {})
        if check.get("artifact"):
            try:
                current = artifacts.stamp(root, check["artifact"])
            except OSError:
                current = None
            require(current == check["stamp"], "Artifact missing or changed. Invalidate the computation.")


def main(args):
    if len(args) == 3 and args[0] == "key":
        print(artifacts.fingerprint(*args[1:]))
        return
    root = project_root()
    if len(args) == 2 and args[0] in ("publish", "verify"):
        git("check-ignore", "-q", "--", ".scratch/manager-artifacts/", cwd=root)
        print(artifacts.publish(root, args[1]) if args[0] == "publish" else artifacts.verify(root, args[1]))
        return
    everything = args == ["--all"]
    if everything:
        args = []
    only = args[1] if len(args) == 2 and args[0] == "--of" else None
    if only:
        args = []
    require(not args or len(args) == 6 or (len(args) > 6 and args[4] in ("queue", "batch", "compute"))
            or (len(args) == 7 and args[4] == "claim" and args[6] in ("0", "1", "2", "3")),
            "Usage: journal.py [--all | --of ID | OWNER SEQ EVENT ID ACTION DETAIL [TASK ...]]")
    stream = journal(bool(args), root)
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
            try:
                next_seq = int(seq) + 1
            except ValueError:
                raise SystemExit("Expected a journal sequence number")
            event = dict(owner=owner, seq=next_seq, id=key, job=job, action=action, detail=detail)
            if action == "claim" and tasks:
                event["grant"] = int(tasks.pop())
            if tasks:
                event["tasks"] = tasks
            if key in seen:
                original_tasks = [] if "target" in seen[key] else seen[key].get("tasks", [])
                require(original_tasks == tasks and seen[key].get("grant") == event.get("grant") and
                        all(seen[key][k] == v for k, v in event.items()), "Event ID collision")
                state["result"] = "duplicate"
            else:
                event["conversation"] = [i for i in (client_id(), thread_id()) if i]
                apply(state, event, owners, root)
                event["time"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
                stream.write((json.dumps(event) + "\n").encode())
                stream.flush()
                os.fsync(stream.fileno())
                state["result"] = "recorded"
            if action == "compute":
                state["compute_job"] = state["computes"][detail]["job"]
        else:
            state["events"] = list(seen.values())
    if only:
        require(only in state["jobs"] or only in state["tasks"], "Unknown job or task")
        print(json.dumps({"state": state["tasks"].get(only) or state["jobs"][only],
                          "events": [e for e in state["events"] if e["job"] == only]}))
        return
    show(state, everything)


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except BlockingIOError:
        sys.exit("Journal busy. Reconcile before retrying.")
    except (KeyError, TypeError, ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"Journal unavailable. Check Git, ignore rules, permissions or integrity ({type(error).__name__}).")
