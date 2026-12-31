"""What a manager gets with every message: what changed, what is open and the owner's rules."""

import pathlib
import time

import steps
import times

TOLD = pathlib.Path(__file__).with_name("manager.md")
SHORTENED = "Your chat was shortened. Where its summary disagrees with this, this is right."
ROUNDS = {1: "first", 2: "second", 3: "third"}


def clock(at):
    return time.strftime("%H:%M", time.localtime(at))


def day(at):
    return f"{int(time.strftime('%d', time.localtime(at)))} {time.strftime('%b', time.localtime(at))}"


def when(at, now):
    return clock(at) if day(at) == day(now) else f"{day(at)} {clock(at)}"


def _part(title, lines):
    return [title, *(f"- {line}" for line in lines)] if lines else []


def doing(engine, ticket, jobs, step):
    """What a ticket is doing, in a few words, and since when."""
    running = [job for job in jobs if not job["ended_at"]]
    if ticket["state"] == "stopped":
        return "stopped", None
    if running:
        job = running[-1]
        rounds = steps.failed_rounds(jobs)
        word = {"build": "building", "research": "researching", "review": "in review", "full tests": "testing",
                # A merge without a pull request is over before anyone can look
                "merge": "waits for its pull request to be merged",
                "fix": f"fixing, {ROUNDS.get(rounds, 'another')} round" if rounds else "fixing"}[job["kind"]]
        if job["kind"] == "merge" and engine.ready(ticket):
            word = "its pull request is ready to merge"
        return word, min(job["started_at"] for job in running)
    if ticket["id"] in engine.waiting:
        return engine.waiting[ticket["id"]], None
    if not jobs and ticket["waits_for"]:
        return "waits for " + ", ".join(f"#{number}" for number in ticket["waits_for"]), None
    return {"merge": "ready to merge"}.get(step.what, "about to start"), None


def open_tasks(engine, manager):
    """The manager's open tasks with their tickets and times, in the owner's order."""
    project = engine.store.get("projects", manager["project_id"])
    tasks = engine.store.all("SELECT * FROM tasks WHERE manager_id = ? AND state = 'open' ORDER BY id", manager["id"])
    # All of the project's, since a ticket can wait for another manager's
    tickets = engine.open_tickets("project_id", project["id"])
    left = times.tasks_left(tickets, engine.left(project, tickets), 16)
    found = []
    for task in tasks:
        rows = engine.store.all("SELECT * FROM tickets WHERE task_id = ? ORDER BY place, id", task["id"])
        mine = [ticket for ticket in tickets if ticket["task_id"] == task["id"]]
        waits_for = {ticket["id"]: ticket["waits_for"] for ticket in mine}
        shown = []
        for row in rows:
            row = row | {"waits_for": waits_for.get(row["id"], [])}
            jobs = engine.jobs(row["id"])
            word, since = doing(engine, row, jobs, steps.next_step(row, jobs, engine.notes(row["id"]))) \
                if row["state"] in ("open", "stopped") else (row["state"], None)
            shown.append(row | {"doing": word, "since": since, "thread": next(
                (job["thread_id"] for job in reversed(jobs) if job["thread_id"]), None)})
        slip = engine.store.one("SELECT text FROM events WHERE task_id = ? AND kind = 'history' AND text LIKE 'Time left:%' ORDER BY id DESC",
                                task["id"])
        found.append(task | {
            "tickets": shown, "seconds": left.get(task["id"]),
            # "Time left: 45 min, was 20 min: #214 is in its second round of fixes"
            "slip": slip["text"].partition(", ")[2] if slip and mine else "",
            "place": min((ticket["place"] for ticket in mine), default=0)})
    return sorted(found, key=lambda task: (task["place"], task["id"]))


def waits_for_owner(engine, manager, task):
    """Whether nothing of the task goes on until the owner has answered."""
    asked = engine.questions.get(manager["id"]) or engine.store.one(
        "SELECT 1 FROM events WHERE kind = 'question' AND ended_at IS NULL AND manager_id = ?", manager["id"])
    still = [ticket for ticket in task["tickets"] if ticket["state"] in ("open", "stopped")]
    if any("your yes" in ticket["doing"] for ticket in still):
        return True
    return bool(asked) and all(ticket["state"] == "stopped" for ticket in still)


def task_line(task, owner=False):
    tickets = [ticket for ticket in task["tickets"] if ticket["state"] != "cancelled"]
    if not tickets:
        return f"Task {task['id']} \"{task['title']}\": no tickets yet"
    left = [ticket for ticket in tickets if ticket["state"] != "done"]
    if not left:
        return f"Task {task['id']} \"{task['title']}\": all {len(tickets)} tickets are through. Check it against the owner's words, then finish_task"
    stopped = [f"#{ticket['id']}" for ticket in left if ticket["state"] == "stopped"]
    line = f"Task {task['id']} \"{task['title']}\": {len(left)} of {len(tickets)} left"
    if task["seconds"]:
        line += f", about {times.shown(task['seconds'])}" + (" after the owner's answer" if owner else "")
    if task["slip"]:
        line += f" ({task['slip']})"
    return line + (f". Stopped: {', '.join(stopped)}" if stopped else "")


def others(engine, manager, since):
    """What the project's other managers are changing, and what they merged."""
    project = engine.store.get("projects", manager["project_id"])
    repo, lines = engine.repo(project), []
    rows = engine.store.all("SELECT jobs.id, managers.name FROM jobs JOIN tickets ON tickets.id = ticket_id JOIN tasks ON tasks.id = task_id "
                            "JOIN managers ON managers.id = manager_id WHERE jobs.project_id = ? AND ended_at IS NULL AND manager_id != ? "
                            "AND jobs.kind IN ('build', 'fix') ORDER BY managers.name", project["id"], manager["id"])
    files = {}
    if rows:
        branch = engine.branch(project)
        for row in rows:
            files.setdefault(row["name"], set()).update(repo.being_changed(row["id"], branch))
    for name, changed in files.items():
        if changed:
            listed = sorted(changed)
            lines.append(f"{name} is changing {', '.join(listed[:8])}" + (f" and {len(listed) - 8} more" if len(listed) > 8 else ""))
    for event in engine.store.all("SELECT events.text, managers.name FROM events JOIN managers ON managers.id = manager_id "
                                  "WHERE events.project_id = ? AND manager_id != ? AND events.id > ? AND kind = 'history' "
                                  "AND text LIKE '#% merged' ORDER BY events.id", project["id"], manager["id"], since):
        lines.append(f"{event['name']}: {event['text']}")
    return lines[-15:]


def text(engine, manager, full=False, since=None):
    """The hand-over. full is the longer one, for a chat that was shortened or a new thread."""
    store, now = engine.store, engine.store.now()
    project = store.get("projects", manager["project_id"])
    since = manager["told"] if since is None else since
    acts = engine.acts(manager)
    number = acts[-1]["id"] if acts else engine.newest_event()
    parts = [f"[hq {number}, {clock(now)}, {project['name']}/{manager['name']}. Not from the owner]"]
    if full:
        parts += [*([SHORTENED] if manager["told"] else []), "", TOLD.read_text().strip(), ""]
    parts += _part("To deal with:", [act["text"] for act in acts])

    parts += _part("The owner's rules:", [f"{rule['text']} (rule {rule['id']}, {day(rule['at'])})" for rule in engine.rules(manager)])
    notes = store.all("SELECT * FROM events WHERE kind = 'note' AND ended_at IS NULL AND ticket_id IS NULL AND project_id = ? "
                      "AND (manager_id IS NULL AND id > ? OR ? AND (manager_id IS NULL OR manager_id = ?)) ORDER BY id",
                      project["id"], since, full, manager["id"])
    parts += _part("Notes:", [f"{note['text']} (note {note['id']}, {day(note['at'])})" for note in notes])

    events = store.all("SELECT * FROM events WHERE manager_id = ? AND id > ? AND kind = 'history' ORDER BY id", manager["id"], since)
    news = [f"{when(event['at'], now)} {event['text']}" for event in events]
    parts += _part("Since you were last told:", news[-20:])

    questions = store.all("SELECT * FROM events WHERE kind = 'question' AND ended_at IS NULL AND manager_id = ? ORDER BY id", manager["id"])
    tasks = open_tasks(engine, manager)
    lines = []
    for task in tasks:
        lines.append(task_line(task, waits_for_owner(engine, manager, task)))
        if full:
            words = store.all("SELECT * FROM events WHERE task_id = ? AND kind = 'owner' AND ticket_id IS NULL ORDER BY id", task["id"])
            lines += [f"  The owner, {when(word['at'], now)}: \"{word['text']}\"" for word in words]
            lines += [f"  #{ticket['id']} {ticket['title']}: {ticket['doing']}" for ticket in task["tickets"]]
    parts += _part("Open:", lines)
    parts += _part("Parked questions, for the owner to answer:",
                   [f"{question['text']} (question {question['id']}, {when(question['at'], now)})" for question in questions])
    parts += _part("Other managers:", others(engine, manager, since))
    if project["repair"]:
        parts.append(f"Only the repair in #{project['repair']} merges in this project for now.")
    if engine.problem:
        parts.append(f"hq has trouble: {engine.problem}")
    if full:
        said = [item for item in (engine.t3.thread(manager["thread_id"], limit=100) or {"items": []})["items"]
                if item["type"] == "user_message" and item["createdBy"] == "user"]
        parts += _part("The owner's last messages here:", [f"\"{item['text']}\"" for item in said[-3:]])
    return "\n".join(parts)
