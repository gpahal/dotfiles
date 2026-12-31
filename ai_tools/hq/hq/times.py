"""How long things still take. Only guesses, corrected by how long such work really took."""

import re
import statistics

import steps

# How long a step takes until this project has finished some, in seconds
USUAL = {"build": 1200, "fix": 600, "research": 1200, "review": 480, "merge": 30, "full tests": 600}
ENOUGH = 5
LATEST = 40
SAID = re.compile(r"TIME LEFT:\s*(?:about\s*)?(\d+(?:\.\d+)?)\s*(h|m)", re.IGNORECASE)


def said_seconds(text):
    """The newest figure an agent wrote in its thread, or None."""
    found = SAID.findall(text)
    return int(float(found[-1][0]) * (3600 if found[-1][1].lower() == "h" else 60)) if found else None


class History:
    """From one project's finished jobs, newest last, each with its ticket's guess."""

    def __init__(self, jobs):
        self.lengths = {}
        off = []
        rounds = {}
        for job in jobs:
            found = steps.result(job)
            if found is None or found.get("waited"):
                continue
            took = job["ended_at"] - job["started_at"]
            self.lengths.setdefault(job["kind"], []).append(took)
            if job["kind"] in ("build", "research") and job["guess"]:
                off.append(took / (job["guess"] * 60))
            if job["kind"] == "review":
                rounds.setdefault(job["ticket_id"], set())
                if found.get("bugs"):
                    rounds[job["ticket_id"]].add(job["code"])
        self.off = min(4, max(0.25, statistics.median(off[-LATEST:]))) if len(off) >= ENOUGH else 1
        self.rounds = statistics.mean(map(len, rounds.values())) if len(rounds) >= ENOUGH else 0.5

    def usual(self, kind):
        lengths = self.lengths.get(kind, [])[-LATEST:]
        return statistics.median(lengths) if len(lengths) >= ENOUGH else USUAL.get(kind, 600)


def ticket_left(ticket, jobs, step, history, now, deploys=False):
    """Seconds until the ticket is merged or, for research, answered."""
    running = [job for job in jobs if not job["ended_at"]]
    review = history.usual("review") + history.usual("merge") + (history.usual("full tests") if deploys else 0)
    # Each round that is still likely: a fix, and its review
    again = history.usual("fix") + history.usual("review")
    build = ticket["guess"] * 60 * history.off
    if running:
        job = max(running, key=lambda job: job["id"])
        if job["due_at"]:
            left = job["due_at"] - now
        else:
            left = job["started_at"] + (build if job["kind"] in ("build", "research") else history.usual(job["kind"])) - now
        # One that is over its time still needs a while: a tenth of what it took, and 2 minutes
        left = max(left, 120, (now - job["started_at"]) / 10)
        kind = job["kind"]
    elif step.what in ("done", "stop"):
        return 0
    else:
        kind = step.kind or "merge"
        left = build if kind in ("build", "research") else history.usual(kind)
    if kind == "research":
        return left
    if kind == "build":
        return left + review + history.rounds * again
    if kind == "fix":
        return left + review
    if kind == "review":
        return left + history.usual("merge") + history.rounds / 2 * again
    return left


def tasks_left(tickets, left, places):
    """Seconds until each task's last open ticket is through, as {task: seconds}.

    left is each open ticket's own time by ID, and places how many can run at once. A ticket that waits
    for others starts after them, whichever task they are in.
    """
    ends = {}

    def end(ticket, seen=()):
        if ticket["id"] not in left:
            return 0
        if ticket["id"] not in ends:
            before = [end(by_id[number], (*seen, ticket["id"])) for number in ticket["waits_for"]
                      if number in by_id and number not in seen]
            ends[ticket["id"]] = max(before, default=0) + left[ticket["id"]]
        return ends[ticket["id"]]

    by_id = {ticket["id"]: ticket for ticket in tickets}
    found = {}
    for task in {ticket["task_id"] for ticket in tickets}:
        mine = [ticket for ticket in tickets if ticket["task_id"] == task]
        found[task] = max(max(map(end, mine)), sum(left[ticket["id"]] for ticket in mine) / places)
    return found


def shown(seconds):
    """Rounded, since these are guesses: '45 min', '2 h 15 min', '5 hours'."""
    minutes = seconds / 60
    if minutes < 60:
        rounded = max(5, round(minutes / 5) * 5)
        if rounded < 60:
            return f"{rounded} min"
    if minutes < 180:
        quarters = max(4, round(minutes / 15))
        hours, rest = quarters // 4, quarters % 4 * 15
        return f"{hours} h {rest} min" if rest else f"{hours} hour{'s' if hours > 1 else ''}"
    return f"{round(minutes / 60)} hours"


def slipped(old, new):
    """Whether a time grew enough to tell the owner why."""
    return new >= old * 1.5 and new - old >= 600
