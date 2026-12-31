"""What a ticket does next, worked out from its jobs. Nothing here is stored or has side effects."""

import json

WORK = ("build", "fix", "research")
# These change nothing, so they get no worktree
READING = ("research", "review", "look", "audit")
ROUNDS = 3
# How often a step is tried when its agent ends without handing anything back
TRIES = 2


def result(job):
    return json.loads(job["result"]) if job["result"] else None


class Step:
    """what: 'wait', 'start', 'merge', 'done' or 'stop'."""

    def __init__(self, what, kind=None, why="", count=1, avoid=(), code=None):
        self.what, self.kind, self.why, self.count = what, kind, why, count
        self.avoid, self.code = tuple(avoid), code

    def __repr__(self):
        return f"Step({self.what!r}, {self.kind!r}, {self.why!r}, count={self.count}, code={self.code!r})"


def failed_rounds(jobs, since=0):
    """How often work was handed back and a review found bugs in it. Two reviewers of the same are one round."""
    found, work = set(), None
    for job in jobs:
        if job["kind"] in WORK:
            work = job["id"]
        elif job["kind"] == "review" and job["started_at"] >= since and (result(job) or {}).get("bugs"):
            found.add(work)
    return len(found)


def next_step(ticket, jobs, notes, since=None, asked=0):
    """jobs and notes are the ticket's own, oldest first. A note is what the manager said when it sent
    a stopped ticket, or a finished research, on again. For its own use: since is when rounds began to
    count, and asked how many of a pull request's are no longer in jobs."""
    if any(not job["ended_at"] for job in jobs):
        return Step("wait")
    research = ticket["reviewers"] == 0
    said = notes[-1]["at"] if notes else 0
    since = said if since is None else since
    if ticket.get("stop") == "report":
        reviews = [job for job in jobs if job["kind"] == "review" and job["started_at"] >= said]
        return review(ticket, reviews, ticket["start_code"]) or Step("done")
    work = [job for job in jobs if job["kind"] in WORK]
    if not work:
        return Step("start", "research" if research else "build")
    last = work[-1]
    if notes and said >= last["ended_at"]:
        begun = any(result(job) for job in work)
        return Step("start", "research" if research else "fix" if begun else "build", why=notes[-1]["text"])

    found = result(last)
    if found is None:
        unfinished = []
        for job in reversed(work):
            if result(job) is not None or job["started_at"] < said:
                break
            unfinished.append(job)
        if len(unfinished) >= TRIES:
            how = "ended without handing anything back" if any(job["thread_id"] for job in unfinished) else "couldn't start"
            return Step("stop", why=f"{TRIES} agents in a row {how}")
        return Step("start", last["kind"], avoid=[job["model"] for job in unfinished], why=last_reason(jobs, last))
    if found.get("result") == "cannot":
        return Step("stop", why=found["summary"])
    if research:
        return Step("done")
    if found.get("conflicts"):
        return Step("start", "fix", why="conflict")

    code, cause = last["code"], last_reason(jobs, last)
    if cause == "request" and any(job["code"] == code for job in jobs[:jobs.index(last)] if job["kind"] == "review"):
        request = next(job for job in reversed(jobs[:jobs.index(last)]) if (result(job) or {}).get("feedback"))
        if result(request)["checks"]:
            return Step("stop", why=f"checks of the pull request fail, and the agent changed nothing: {found['summary']}")
        # Only the comments needed an answer, so the review still counts
        return next_step(ticket, jobs[:jobs.index(request)] + jobs[jobs.index(last) + 1:],
                         [note for note in notes if note["at"] <= request["started_at"]], since, asked + (request["started_at"] >= since))
    if cause == "bugs" and any(job["code"] == code and result(job) and result(job)["bugs"]
                               for job in jobs if job["kind"] == "review" and job["id"] < last["id"]):
        # The manager decides who is right. What it says then goes to the next reviewer too
        return Step("stop", why=f"the agent changed nothing, since it thinks the review is wrong: {found['summary']}")
    after = jobs[jobs.index(last) + 1:]
    reviews = [job for job in after if job["kind"] == "review" and job["code"] == code]
    finished = [job for job in reviews if result(job) is not None]
    if any(result(job)["bugs"] for job in finished):
        if failed_rounds(jobs, since) >= ROUNDS:
            return Step("stop", why=f"the review still found bugs after {ROUNDS} rounds")
        return Step("start", "fix", why="bugs")
    missing = review(ticket, reviews, code)
    if missing:
        return missing
    if ticket.get("stop") == "reviewed":
        return Step("done")

    since_review = [job for job in after if job["kind"] in ("merge", "full tests")]
    if not since_review:
        return Step("merge", code=code)
    last, found = since_review[-1], result(since_review[-1])
    if found and "merged" in found:
        return Step("done")
    if found and found.get("conflicts"):
        return Step("start", "fix", why="conflict")
    if found and found.get("feedback"):
        asked += sum(job["kind"] == "merge" and job["started_at"] >= since and bool((result(job) or {}).get("feedback")) for job in jobs)
        if asked >= ROUNDS:
            return Step("stop", why=f"its pull request still isn't ready after {ROUNDS} rounds. The newest: {found['feedback']}")
        return Step("start", "fix", why="request")
    if found and "problem" in found:
        return Step("stop", why=found["problem"])
    if found and found.get("failures"):
        # Told apart from a review's bugs, but one more round all the same
        broken = sum(job["kind"] == "full tests" and job["started_at"] >= since and bool((result(job) or {}).get("failures"))
                     for job in jobs)
        if broken >= ROUNDS:
            return Step("stop", why=f"the full tests still fail after {ROUNDS} rounds")
        return Step("start", "fix", why="tests")
    if last["kind"] == "full tests" and found is None:
        tries = sum(job["kind"] == "full tests" and result(job) is None for job in since_review)
        if tries >= TRIES:
            return Step("stop", why="the full tests didn't finish twice")
    return Step("merge", code=code)


def review(ticket, reviews, code):
    """The step that gets this code the reviews it still needs, or None."""
    finished = [job for job in reviews if result(job) is not None]
    unfinished = [job["model"] for job in reviews if result(job) is None]
    missing = ticket["reviewers"] - len(finished)
    if missing <= 0:
        return None
    if len(unfinished) >= TRIES * ticket["reviewers"]:
        return Step("stop", why="the reviewers keep ending without a result")
    return Step("start", "review", count=missing, code=code, avoid=unfinished)


def reply(jobs, asked):
    """What was written last for the comments that this merge brought back, or None."""
    told = [result(job) or {} for job in reversed(jobs) if job["id"] > asked["id"] and job["kind"] == "fix"]
    return next((found["reply"].strip() for found in told if found.get("reply", "").strip() and found["result"] == "done"), None)


def asked_last(jobs):
    """The merge that last brought back comments, or None."""
    return next((job for job in reversed(jobs) if job["kind"] == "merge" and (result(job) or {}).get("seen")), None)


def unanswered(jobs):
    """The merge that last brought back comments, if no agent wrote an answer since."""
    asked = asked_last(jobs)
    return asked if asked and not reply(jobs, asked) else None


def last_reason(jobs, last):
    """Why the interrupted job was running, for the agent that takes over."""
    if last["kind"] != "fix":
        return ""
    before = jobs[:jobs.index(last)]
    for job in reversed(before):
        found = result(job) or {}
        if job["kind"] == "review" and found.get("bugs"):
            return "bugs"
        if job["kind"] == "full tests" and found.get("failures"):
            return "tests"
        if found.get("conflicts"):
            return "conflict"
        if found.get("feedback"):
            return "request"
        if job["kind"] in WORK and found:
            break
    return ""
