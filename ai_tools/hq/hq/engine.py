"""The loop. Every few seconds it looks at what ended, and takes the next step for each ticket.

A job's row is saved before the job starts, and every step can be repeated safely, so hq can be
killed at any moment. What a ticket does next is worked out from its jobs, in steps.py.
"""

import concurrent.futures
import datetime
import functools
import json
import logging
import pathlib
import re
import shutil
import subprocess
import threading
import time

import handover
import prompts
import pulls
import repo as repos
import steps
import t3 as t3_code
import times
from alerts import NotSent

ROUND = 5
MINUTE = 60
AGENTS = 16
PARKED_AFTER = 15 * MINUTE
SILENT = 10 * MINUTE
LONG_STEP = 20 * MINUTE
HUNG_CHECK = 60 * MINUTE
LONG_QUEUE = 15 * MINUTE
ASKED_AFTER = 5 * MINUTE
LOOK_EVERY = 15 * MINUTE
CHECK_EVERY = 2 * 3600
CHECK_TASKS = 20
UNHEARD = 10 * MINUTE
LEAST_DISK = 50 * 10**9
SIGN_IN_WARNING = 5 * 86400
SAVED_FOR = 30 * 86400
BACKUP_HOUR = 3
NOT_ANSWERED = "Not answered yet. Carry on without it."
NOBODY = "Nobody can answer here. Decide it yourself and say so, or stop and hand back why."
MESSAGE = re.compile(r"\[hq (\d+),")
GO_LIVE = "Ready to go live"
# How long a host may take to start a new commit's checks, and what is long for them to run
CHECKS_BEGIN = 2 * MINUTE
LONG_CHECKS = 2 * 3600


def once_a_day(now):
    return datetime.date.fromtimestamp(now).isoformat()


class Engine:
    def __init__(self, store, t3, models, ntfy, data, page=""):
        self.store, self.t3, self.models, self.ntfy = store, t3, models, ntfy
        self.data, self.page = pathlib.Path(data), page
        self.lock = threading.RLock()
        self.pool = concurrent.futures.ThreadPoolExecutor(8)
        self.problem = None
        self.checked_at = 0
        # What the last round saw. All of it is looked up again after a restart
        self.alive, self.questions, self.waiting, self.shown, self.sent = {}, {}, {}, {}, {}
        self._repos, self._t3_projects, self._asked, self._unsent, self._alerted = {}, {}, set(), [], set()
        # When each pull request was last looked at closely
        self._looked = {}
        # Merges whose pull request, one that was there before, got the branch's newest
        self._brought_up = set()
        # Merges whose pull request only waits for the owner, with what the host said of it then
        self._ready = {}
        # All that were ready when the host last knew, and when one last stopped being so. From then on everything is news again
        self._told, self._turned = set(), {}
        # Agents whose thread was put away, so one the owner takes out again stays
        self._archived = set()
        # Threads of deleted managers, archived once their last turn ends
        self.leaving = set()
        self._minute = self._failing_since = 0
        # Agents that only read and are being started, whose folder has to stay put already
        self._moving, self._opening = threading.Lock(), set()
        self._stop = threading.Event()
        self.wake = threading.Event()

    # Running

    def run(self):
        while not self._stop.is_set():
            self.wake.clear()
            self.try_round()
            self.wake.wait(ROUND)

    def try_round(self):
        try:
            # Not during a tool that stops agents or deletes a manager
            with self.lock:
                self.round()
            self.problem, self._failing_since = None, 0
        except (t3_code.Unreachable, t3_code.Failed, repos.Failed) as error:
            self._failed(str(error))
        except Exception as error:  # hq goes on, and shows it until a round works
            logging.exception("a round failed")
            self._failed(f"{type(error).__name__}: {error}")

    def _failed(self, why):
        now = self.store.now()
        if self.problem != why:
            logging.warning("%s", why)
        self.problem = why
        self._failing_since = self._failing_since or now
        if now - self._failing_since >= UNHEARD:
            self.alert(f"failing-{self._failing_since}", "hq can't go on", why)

    def stop(self):
        self._stop.set()
        self.wake.set()

    def round(self):
        errors = []
        for manager in self.store.all("SELECT * FROM managers WHERE thread_id IS NOT NULL"):
            self._try(errors, self.attend, manager)
        for project in self.store.all("SELECT * FROM projects"):
            self._try(errors, self.work_on, project)
        for thread in list(self.leaving):
            found = self.t3.thread(thread, limit=1)
            if not found or found["thread"]["status"] not in t3_code.ACTIVE:
                self.t3.organize(thread, "archive")
                self.leaving.discard(thread)
        now = self.store.now()
        if now - self._minute >= MINUTE:
            for project in self.store.all("SELECT * FROM projects"):
                self._try(errors, self.check, project)
            self._try(errors, self.check_machine)
            if not errors:
                # Until it works it is tried each round, so its trouble isn't taken for over in between
                self.checked_at = self._minute = now
        if errors:
            raise errors[0]

    @staticmethod
    def _try(errors, action, *given):
        """One project or manager in trouble doesn't hold up the others."""
        try:
            action(*given)
        except Exception as error:
            if not isinstance(error, (t3_code.Unreachable, t3_code.Failed, repos.Failed)):
                logging.exception("%s failed", action.__name__)
            errors.append(error)

    # Looking things up

    def repo(self, project):
        if project["id"] not in self._repos:
            self._repos[project["id"]] = repos.Repo(self.data / "projects" / str(project["id"]), project["repo"])
        return self._repos[project["id"]]

    @staticmethod
    def settings(project):
        return json.loads(project["settings"]) if project["settings"] else None

    def branch(self, project):
        """The development branch, or what the repo says until the owner has agreed to one."""
        settings = self.settings(project)
        return settings["branch"] if settings else self.repo(project).default_branch()

    def t3_project(self, project):
        if project["id"] not in self._t3_projects:
            self._t3_projects[project["id"]] = self.t3.project(self.repo(project).code, f"{project['name']} (agents)")
        return self._t3_projects[project["id"]]

    def jobs(self, ticket):
        return self.store.all("SELECT * FROM jobs WHERE ticket_id = ? ORDER BY id", ticket)

    # Where a ticket ends

    @staticmethod
    def requests(ticket, settings):
        """Whether the ticket goes through a pull request."""
        return ticket["stop"] in ("pull request", "merged pull request") or not ticket["stop"] and settings["merge"] == "pull request"

    @staticmethod
    def adds_to(ticket, settings):
        """Whether its work goes onto the branch it began from. Where merging deploys, only one tested commit may go live."""
        return bool(ticket["start"]) and not settings["deploys"]

    def request_branch(self, ticket, settings):
        return ticket["start"] if self.adds_to(ticket, settings) else f"hq/{ticket['id']}"

    def unwatch(self, project, ticket):
        """Leaves a pull request to the owner, for a manager that is turned off."""
        self.store.change("tickets", ticket["id"], state="stopped")
        why = "its manager was turned off, so hq stopped looking after its pull request"
        for job in self.jobs(ticket["id"]):
            if job["ended_at"]:
                continue
            if job["kind"] == "merge":
                self.end_merge(project, job, {"problem": why})
            elif job["thread_id"]:
                # One without a thread never starts now, and launch() removes it
                self.end(project, job, why)
        for other in self.open_tickets("project_id", project["id"]):
            if ticket["id"] in other["waits_for"]:
                self.act(f"#{other['id']} {other['title']} waits for #{ticket['id']}, whose manager was turned off before it merged. Change or cancel it",
                         {"id": other["manager_id"], "project_id": project["id"]}, other["task_id"], other["id"])

    def ready(self, ticket):
        """Whether its pull request only waits for the owner, as of the last look. After a restart, not before the next one."""
        jobs = self.jobs(ticket["id"])
        return ticket["stop"] != "merged pull request" and bool(jobs) and not jobs[-1]["ended_at"] and jobs[-1]["id"] in self._ready

    def wrote(self, project, ticket, jobs):
        """The companies whose code is in the ticket, so far as anybody can tell."""
        found = self.models.companies(jobs)
        if ticket["start_code"]:
            repo = self.repo(project)
            found |= self.models.named(repo.git("log", "--format=%an %(trailers:key=Co-Authored-By,valueonly)",
                                                f"refs/remotes/origin/{self.branch(project)}..{ticket['start_code']}"))
        return found

    def notes(self, ticket):
        return self.store.all("SELECT * FROM events WHERE ticket_id = ? AND kind = 'note' ORDER BY id", ticket)

    def rules(self, manager):
        """The owner's rules for this manager and its project, oldest first."""
        return self.store.all("SELECT * FROM events WHERE kind = 'rule' AND ended_at IS NULL AND project_id = ? "
                              "AND (manager_id IS NULL OR manager_id = ?) ORDER BY id", manager["project_id"], manager["id"])

    def manager_of(self, ticket):
        return self.store.one("SELECT managers.* FROM managers JOIN tasks ON tasks.manager_id = managers.id WHERE tasks.id = ?",
                              ticket["task_id"])

    def open_tickets(self, where, value):
        found = self.store.all("SELECT tickets.*, tasks.manager_id, managers.project_id FROM tickets "
                               "JOIN tasks ON tasks.id = tickets.task_id JOIN managers ON managers.id = tasks.manager_id "
                               f"WHERE tickets.state = 'open' AND {where} = ? ORDER BY place, tickets.id", value)
        return [ticket | {"waits_for": json.loads(ticket["waits_for"])} for ticket in found]

    def history(self, project):
        """Rebuilt each time from the jobs, so it is never wrong for long."""
        return times.History(self.store.all(
            "SELECT * FROM (SELECT jobs.*, tickets.guess FROM jobs JOIN tickets ON tickets.id = jobs.ticket_id "
            "WHERE project_id = ? AND result IS NOT NULL ORDER BY jobs.id DESC LIMIT 400) ORDER BY id", project))

    # Telling

    def act(self, text, manager, task=None, ticket=None):
        """Something the manager has to deal with."""
        self.store.event("act", text, manager["project_id"], manager["id"], task, ticket)

    def act_once(self, text, manager, since, ticket=None):
        if not self.store.one("SELECT 1 FROM events WHERE kind = 'act' AND manager_id = ? AND text = ? AND at >= ?",
                              manager["id"], text, since):
            self.act(text, manager, ticket=ticket)

    def note_history(self, ticket, text):
        self.store.event("history", text, ticket["project_id"], ticket["manager_id"], ticket["task_id"], ticket["id"])

    def alert(self, key, title, message, link=""):
        """Once per key, and tried again each minute until ntfy takes it."""
        if key not in self._alerted:
            self._alerted.add(key)
            self._unsent.append({"key": key, "title": title, "message": message, "link": link})
            self.send_alerts()

    def send_alerts(self):
        while self._unsent:
            try:
                self.ntfy.send(self._unsent[0])
            except NotSent as problem:
                logging.warning("alert %s not sent: %s", self._unsent[0]["key"], problem)
                return
            self._unsent.pop(0)

    # Managers' threads

    def attend(self, manager):
        """Tells the manager what it has to deal with, and parks a question that holds that up."""
        # hq's own messages are found by how they begin. A turn can write many of its own after one
        # Until T3 has answered, nothing starts or merges for it
        self.alive.pop(manager["id"], None)
        found = self.t3.thread(manager["thread_id"], limit=100, longest=200)
        now = self.store.now()
        self.alive[manager["id"]] = found is not None
        if found is None:
            self.questions.pop(manager["id"], None)
            if self.acts(manager) or self.store.one("SELECT 1 FROM tasks WHERE manager_id = ? AND state = 'open'", manager["id"]):
                self.alert(f"gone-{manager['id']}-{manager['thread_id']}", f"The {manager['name']} manager's thread is gone",
                           f"Its agents finish, and nothing new starts or merges. Type /manager {manager['name']} in a thread to go on.")
            return
        thread, runs = found["thread"], found["recentRuns"]
        busy = thread["status"] in t3_code.ACTIVE
        asked = self.t3.questions(manager["thread_id"]) if thread.get("pendingRequestCount") else []
        before = self.questions.get(manager["id"], {})
        self.questions[manager["id"]] = {question["request"] + question["id"]:
                                         before.get(question["request"] + question["id"], question | {"at": now})
                                         for question in asked}

        ours = self.sent.get(manager["id"], []) + [(int(match[1]), item["runId"]) for item in found["items"]
                if item["type"] == "user_message" and item["createdBy"] != "user" and (match := MESSAGE.search(item["text"]))]
        status = {run["runId"]: run["status"] for run in runs}
        newest = max(runs, key=lambda run: run["ordinal"]) if runs else None
        for number, run in ours:
            # Stopped by the owner counts too: they have seen it
            if status.get(run) in ("completed", "interrupted", "cancelled", "rolled_back"):
                self.store.run("UPDATE events SET ended_at = ? WHERE kind = 'act' AND ended_at IS NULL AND manager_id = ? AND id <= ?",
                               now, manager["id"], number)
        # Those the hook added to a message of the owner's, whose turn is over
        unseen = any(run not in status for _, run in self.sent.get(manager["id"], []))
        if not busy and newest and newest["status"] == "completed" and not unseen:
            self.store.run("UPDATE events SET ended_at = ? WHERE kind = 'act' AND ended_at IS NULL AND manager_id = ? AND id <= ?",
                           now, manager["id"], manager["told"])
        # A turn hq began, and the owner hasn't joined
        joined = {item["runId"] for item in found["items"] if item["type"] == "user_message" and item["createdBy"] == "user"}
        quiet = busy and not asked and newest["runId"] in {run for _, run in ours} - joined
        # Only hq snoozes a thread without an end
        if not quiet and thread["snoozed"] and (thread["snoozedUntil"] or "").startswith("9999"):
            self.t3.organize(manager["thread_id"], "unsnooze")

        acts = self.acts(manager)
        if busy:
            # What its turn already has is no reason to park the question
            new = [act for act in acts if act["id"] > manager["told"]]
            if asked and new and now - new[0]["at"] >= PARKED_AFTER:
                self.park(manager, asked)
            return
        failed = 0
        for run in sorted(runs, key=lambda run: -run["ordinal"]):
            if run["status"] != "failed":
                break
            failed += 1
        # hq's own message is sent once more. The owner's isn't, so they have to know
        if failed >= 2 or failed and (not acts or newest["runId"] in joined):
            self.alert(f"stuck-{manager['id']}-{newest['runId']}", f"The {manager['name']} manager can't go on",
                       "Its last turn failed. Write to it again, pick another model in its thread, or type "
                       f"/manager {manager['name']} in a new one.", self.t3.link(manager["thread_id"]))
        if failed >= 2 or not acts:
            return
        number = acts[-1]["id"]
        newest_event = self.newest_event()
        sent = self.t3.send(manager["thread_id"], handover.text(self, manager),
                            f"hq-{manager['id']}-{number}-{newest['ordinal'] if newest else 0}")
        self.sent[manager["id"]] = [(number, sent.get("runId"))]
        self.store.change("managers", manager["id"], told=newest_event)
        self.t3.organize(manager["thread_id"], "snooze")

    def acts(self, manager):
        """What the manager still has to deal with."""
        return self.store.all("SELECT * FROM events WHERE kind = 'act' AND ended_at IS NULL AND manager_id = ? ORDER BY id", manager["id"])

    def newest_event(self):
        return self.store.one("SELECT max(id) AS id FROM events")["id"] or 0

    def hand_over(self, manager, **options):
        """The hand-over for a turn that already began."""
        # Before it is put together, so what is added meanwhile comes next time
        newest = self.newest_event()
        said = handover.text(self, manager, **options)
        self.store.change("managers", manager["id"], told=newest)
        return said

    def park(self, manager, asked):
        # Saved first, and once, so that no question is lost between the two
        with self.store.write():
            for question in asked:
                options = "; ".join(option["label"] for option in question.get("options") or [])
                text = question["question"] + (f" ({options})" if options else "")
                if not self.store.one("SELECT 1 FROM events WHERE kind = 'question' AND ended_at IS NULL AND manager_id = ? AND text = ?",
                                      manager["id"], text):
                    self.store.event("question", text, manager["project_id"], manager["id"])
        self.t3.answer(manager["thread_id"], asked, NOT_ANSWERED)

    # Tickets

    def work_on(self, project):
        repo = self.repo(project)
        running = self.store.all("SELECT jobs.*, tickets.state FROM jobs LEFT JOIN tickets ON tickets.id = ticket_id "
                                 "WHERE project_id = ? AND ended_at IS NULL ORDER BY jobs.id", project["id"])
        if not running and not self.open_tickets("project_id", project["id"]):
            return
        repo.clone()
        errors = []
        threads = self.t3.threads(self.t3_project(project)) if any(job["thread_id"] for job in running) else {}
        for job in running:
            if job["state"] == "cancelled":
                self._try(errors, self.drop, project, job)
            elif job["kind"] == "merge":
                self._try(errors, self.go_on_merging, project, job)
            elif job["thread_id"]:
                self._try(errors, self.follow, project, job, threads.get(job["thread_id"]))

        fetched = False
        merges = []
        for ticket in self.open_tickets("project_id", project["id"]):
            step = steps.next_step(ticket, self.jobs(ticket["id"]), self.notes(ticket["id"]))
            if step.what in ("start", "merge") and not fetched:
                repo.fetch()
                fetched = True
            if step.what == "merge":
                merges.append((ticket, step))
            elif step.what != "wait":
                self.take(project, ticket, step)
        self._try(errors, self.merge_next, project, merges)

        ready = self.store.all("SELECT * FROM jobs WHERE project_id = ? AND ended_at IS NULL AND thread_id IS NULL "
                               "AND kind != 'merge' ORDER BY id", project["id"])
        errors += [done.exception() for done in [self.pool.submit(self.launch, project, job) for job in ready]
                   if done.exception()]
        if errors:
            raise errors[0]

    def may_act(self, manager_id):
        """Nothing starts or merges for a manager whose thread is gone. As of this round."""
        return self.alive.get(manager_id, False)

    def still_may_act(self, ticket):
        """The same as of now, for the moment before something starts or merges. A round can take minutes."""
        manager = self.manager_of(ticket)
        return ticket["state"] != "cancelled" and bool(manager["thread_id"]) and self.t3.thread(manager["thread_id"], limit=1) is not None

    def running(self, manager_id):
        return self.store.one("SELECT count(*) AS n FROM jobs JOIN tickets ON tickets.id = ticket_id JOIN tasks ON tasks.id = task_id "
                              "WHERE manager_id = ? AND ended_at IS NULL AND jobs.kind != 'merge'", manager_id)["n"]

    def take(self, project, ticket, step):
        if step.what == "stop":
            with self.store.write():
                self.store.change("tickets", ticket["id"], state="stopped")
                self.act(f"#{ticket['id']} {ticket['title']} stopped: {step.why}", {"id": ticket["manager_id"], "project_id": project["id"]},
                         ticket["task_id"], ticket["id"])
        elif step.what == "done":
            self.done(project, ticket)
        elif step.what == "start" and self.may_act(ticket["manager_id"]):
            self.start(project, ticket, step)

    def start(self, project, ticket, step):
        jobs = self.jobs(ticket["id"])
        self.waiting.pop(ticket["id"], None)
        if not jobs:
            before = self.store.all("SELECT id, state FROM tickets WHERE id IN (SELECT value FROM json_each(?))",
                                    json.dumps(ticket["waits_for"]))
            # One that was deleted is missing here, and its manager was told
            if len(before) < len(set(ticket["waits_for"])) or any(other["state"] != "done" for other in before):
                return
        running = self.running(ticket["manager_id"])
        work = [job for job in jobs if job["kind"] in steps.WORK]
        # A follow-up question goes to the agent that did the research
        same = work[-1]["model"] if step.kind == "research" and work and steps.result(work[-1]) else None
        avoid = list(step.avoid)
        wrote, needed = self.wrote(project, ticket, jobs), ticket["reviewers"]
        if step.kind == "review":
            # Two reviewers of one company would see the same, so each counts as a company that is taken
            begun = max((job["id"] for job in work), default=0)
            said = max((note["at"] for note in self.notes(ticket["id"])), default=0) if ticket["stop"] == "report" else 0
            wrote |= {self.models.company(job["model"]) for job in jobs if job["kind"] == "review" and job["id"] > begun
                      and job["started_at"] >= said and steps.result(job)}
        branch, picked = self.branch(project), []
        for _ in range(step.count):
            if running + len(picked) >= AGENTS:
                self.waiting[ticket["id"]] = "waits for a free agent"
                break
            model = same or self.models.pick(step.kind, self.t3.limits(), wrote, avoid, reviewers=needed)
            # The model that just failed is better than none, once waiting for another can't help
            if model is None and avoid and (step.kind != "review" or not self.models.pick(step.kind, {}, wrote, avoid)):
                model = self.models.pick(step.kind, self.t3.limits(), wrote, reviewers=needed)
            if model is None and not self.models.pick(step.kind, {}, wrote, reviewers=needed):
                # Before any of them starts, or one would work on a stopped ticket
                self.take(project, ticket, steps.Step("stop", why=f"{', '.join(sorted(filter(None, wrote)))} already wrote or reviewed it, so too few other "
                                                      "companies are left. Ask the owner, or replace it with a ticket that needs one reviewer"))
                return
            if model is None:
                self.waiting[ticket["id"]] = "waits for a free model"
                break
            picked.append(model)
            if step.kind == "review":
                wrote.add(self.models.company(model))
        for model in picked:
            # Research has nothing to go on from, and a follow-up is about the code as it is now
            begun = work[-1]["code"] if work and step.kind != "research" else None
            code = step.code or begun or ticket["start_code"] or self.repo(project).tip(branch)
            self.store.add("jobs", project_id=project["id"], ticket_id=ticket["id"], kind=step.kind, model=model, code=code,
                           started_at=self.store.now())

    def done(self, project, ticket):
        manager = {"id": ticket["manager_id"], "project_id": project["id"]}
        with self.store.write():
            self.store.change("tickets", ticket["id"], state="done")
            self.store.run("UPDATE projects SET repair = NULL WHERE repair = ?", ticket["id"])
            if ticket["reviewers"] == 0:
                self.act(f"Research #{ticket['id']} {ticket['title']} is back. read_ticket has the report", manager,
                         ticket["task_id"], ticket["id"])
                return
            if ticket["stop"] == "report":
                self.act(f"The review in #{ticket['id']} {ticket['title']} is back. read_ticket has what it found", manager,
                         ticket["task_id"], ticket["id"])
                return
            if ticket["stop"] == "reviewed":
                self.act(f"#{ticket['id']} {ticket['title']} is built and reviewed, and nothing is published, as asked. In the owner's checkout, "
                         f"`git fetch {self.repo(project).code} {self.reviewed(ticket['id'])}` gets it as FETCH_HEAD. go_further has it merged", manager,
                         ticket["task_id"], ticket["id"])
                return
            if self.store.get("tasks", ticket["task_id"])["state"] != "open":
                # The owner merged it after they were told that it is ready
                return
            left = self.store.one("SELECT count(*) AS n FROM tickets WHERE task_id = ? AND state IN ('open', 'stopped')",
                                  ticket["task_id"])["n"]
            if not left:
                self.act(f"The last ticket of task {ticket['task_id']} merged: #{ticket['id']} {ticket['title']}", manager,
                         ticket["task_id"], ticket["id"])

    # Agents

    def request(self, job):
        # The time too, so a number from a restored backup can't bring back another agent
        return f"hq-{job['id']}-{job['started_at']}"

    def launch(self, project, job):
        """Starts the job's agent, or finds the one that was started just before hq was killed."""
        repo = self.repo(project)
        # Nothing starts without it, so that is hq's trouble and not this job's
        home = self.t3_project(project)
        ticket = self.store.get("tickets", job["ticket_id"]) if job["ticket_id"] else None
        name = f"#{ticket['id']} {job['kind']}: {ticket['title']}" if ticket else f"{job['kind'].capitalize()} of {project['name']}"
        try:
            may_act = not ticket or self.may_act(self.manager_of(ticket)["id"]) and ticket["state"] != "cancelled"
            # Also for a cancelled ticket, so that an agent whose start got lost is stopped too
            thread = self.t3.launched(home, self.request(job))
            earlier = None
            if job["kind"] == "research" and thread is None:
                earlier = self.store.one("SELECT * FROM jobs WHERE ticket_id = ? AND id < ? AND result IS NOT NULL ORDER BY id DESC",
                                         ticket["id"], job["id"])
            if earlier and ticket["state"] == "cancelled":
                # The question may have got there. drop() then stops that agent
                thread = earlier["thread_id"]
            elif earlier and self.t3.thread(earlier["thread_id"], limit=1) and self.still_may_act(ticket):
                self.open_folder(project, job, ticket)
                self.t3.send(earlier["thread_id"], prompts.follow_up(self.notes(ticket["id"])[-1]["text"], job), self.request(job),
                             prompts.FORMS["research"])
                thread = earlier["thread_id"]
            if thread is None:
                # Whatever is in the folder is from a start that never got to T3
                repo.close_worktree(job["id"])
                if may_act and job["kind"] == "full tests" and ticket:
                    job = self.prepare(project, job, ticket)
                    if job is None:
                        return
                elif may_act:
                    self.open_folder(project, job, ticket)
                if ticket and not self.still_may_act(ticket):
                    # It never began, and must not hold up another manager's
                    repo.close_worktree(job["id"])
                    self.store.run("DELETE FROM jobs WHERE id = ?", job["id"])
                    return
                folder = self.folder(project, job)
                thread = self.t3.launch(home, name[:100], self.prompt(project, job, ticket),
                                        self.models.selection(job["model"]), None if folder == repo.code else folder,
                                        prompts.FORMS[job["kind"]], self.request(job))
            self.store.change("jobs", job["id"], thread_id=thread)
        except (t3_code.Failed, repos.Failed) as error:
            logging.warning("job %s couldn't start: %s", job["id"], error)
            self.store.event("history", f"{job['model']} couldn't start: {error}", project["id"],
                             self.manager_of(ticket)["id"] if ticket else None, ticket and ticket["task_id"], ticket and ticket["id"])
            self.store.change("jobs", job["id"], ended_at=self.store.now())
            return
        finally:
            self._opening.discard(job["id"])
        try:
            self.t3.organize(thread, "snooze")
        except t3_code.Failed as error:
            logging.warning("the thread of job %s stays in view: %s", job["id"], error)

    def prepare(self, project, job, ticket):
        """Makes the commit that would go live, for its tests. Returns the job, or None when there is none to test."""
        repo, branch = self.repo(project), self.branch(project)
        try:
            made, files = self.squash(project, job, ticket)
        except repos.Refused as error:
            self.store.change("jobs", job["id"], result=json.dumps({"failures": [], "problem": f"it couldn't be merged: {error}"}),
                              ended_at=self.store.now())
            return None
        if made:
            self.store.change("jobs", job["id"], code=made)
            return job | {"code": made}
        found = {"failures": [], "conflicts": files} if files else {"failures": [], "merged": repo.tip(branch)}
        self.store.change("jobs", job["id"], result=json.dumps(found), ended_at=self.store.now())
        return None

    def squash(self, project, job, ticket):
        """The commit to publish. Without what was rolled back since the review, which the reviewer took for merged code."""
        repo, branch = self.repo(project), self.branch(project)
        settings, onto = self.settings(project), None
        if self.requests(ticket, settings) and self.adds_to(ticket, settings):
            # Nothing that is there is overwritten
            onto = repo.there(ticket["start"]) or ticket["start_code"]
        self.not_rolled_back(project, ticket, onto)
        return repo.squash(job["id"], self.reviewed(ticket["id"]), branch, self.message(ticket), onto)

    def not_rolled_back(self, project, ticket, onto=None):
        """Refuses what was taken out of the branch since: what the reviewers took for merged, or squash() merged into onto."""
        repo, branch = self.repo(project), self.branch(project)
        # The newest reviews. A fix that only answered comments has none of its own, since they still count
        reviewed = [job for job in self.jobs(ticket["id"]) if job["kind"] == "review" and steps.result(job)][-ticket["reviewers"]:]
        taken = [repo.kept(job["id"]) for job in reviewed]
        if not all(taken):
            raise repos.Refused("nothing says any more which code its review took for merged, so it needs a new one")
        if onto:
            taken += repo.brought_in(onto, ticket["start_code"])
        if not all(repo.contains(branch, commit) for commit in taken):
            raise repos.Refused(f"{branch} was rolled back after the review, and this ticket's code still has what was taken out")

    def reviewed(self, ticket):
        """The commit that was reviewed last."""
        return next((job["code"] for job in reversed(self.jobs(ticket)) if job["kind"] == "review"), None)

    def conflicting(self, ticket, job):
        """Whether this fix is there to solve a merge conflict."""
        before = [other for other in self.jobs(ticket["id"]) if other["id"] < job["id"]]
        if job["kind"] != "fix":
            return False
        step = steps.next_step(ticket, before, self.notes(ticket["id"]))
        return step.why == "conflict"

    def folder(self, project, job):
        """Where the job's agent works. One that only reads never gets a worktree: a reviewer reads where the work was done,
        while that is still there, and all others share hq's own checkout."""
        repo = self.repo(project)
        if job["kind"] not in steps.READING:
            return repo.worktree(job["id"])
        if job["kind"] == "review":
            work = next((other for other in reversed(self.jobs(job["ticket_id"])) if other["id"] < job["id"] and other["kind"] in steps.WORK), None)
            if work and work["code"] == job["code"] and repo.worktree(work["id"]).exists():
                return repo.worktree(work["id"])
        return repo.code

    def open_folder(self, project, job, ticket):
        conflict = self.branch(project) if ticket and self.conflicting(ticket, job) else None
        repo = self.repo(project)
        if job["kind"] in steps.READING:
            folder = self.folder(project, job)
            with self._moving:
                # Before the jobs are read, since one that has begun meanwhile has its thread there
                opening = set(self._opening)
                # It moves only while nobody else reads in it. The agent is told to look which commit it is at
                if not any(self.folder(project, other) == folder for other in self.store.all(
                        "SELECT * FROM jobs WHERE project_id = ? AND ended_at IS NULL AND id != ?", project["id"], job["id"])
                        if other["kind"] in steps.READING and (other["thread_id"] or other["id"] in opening)):
                    repo.show(folder, job["code"])
                self._opening.add(job["id"])
        else:
            repo.open_worktree(job["id"], job["code"], conflict)
        if job["kind"] == "review":
            # What the reviewer takes as already there. squash() needs it later
            repo.keep(job["id"], repo.git("merge-base", job["code"], f"refs/remotes/origin/{self.branch(project)}"))

    def prompt(self, project, job, ticket):
        if job["kind"] == "look":
            return prompts.look(self.look_page(project))
        if not ticket:
            tickets = self.merged_since(project, job["kind"], before=job["id"])
            if job["kind"] == "full tests":
                return prompts.full_tests(tickets)
            last, repo = self.last_check(project, "audit", before=job["id"]), self.repo(project)
            # After another branch was agreed on, the last one says nothing about this one
            if last and repo.contains(self.branch(project), last["code"]):
                return prompts.audit(tickets, last["code"], job)
            # Pull requests can merge in another order than they were opened in
            before = [f"{ticket['code']}^" for ticket in tickets] or ["HEAD"]
            return prompts.audit(tickets, repo.git("merge-base", "--octopus", *before), job)
        manager = self.manager_of(ticket)
        rules = [rule["text"] for rule in self.rules(manager)]
        notes = [note["text"] for note in self.notes(ticket["id"])]
        jobs = [other for other in self.jobs(ticket["id"]) if other["id"] < job["id"]]
        branch = self.branch(project)
        repo = self.repo(project)
        if job["kind"] == "build":
            return prompts.build(ticket, rules, notes, bool(jobs))
        if job["kind"] == "fix":
            why = steps.next_step(ticket, jobs, self.notes(ticket["id"])).why
            files = repo.git("diff", "--name-only", "--diff-filter=U", folder=repo.worktree(job["id"])).splitlines()
            return prompts.fix(ticket, rules, notes, jobs, why, branch, files)
        if job["kind"] == "review":
            return prompts.review(ticket, rules, notes, [] if ticket["stop"] == "report" else jobs, repo.kept(job["id"]), job)
        if job["kind"] == "full tests":
            return prompts.full_tests([ticket | {"code": job["code"]}])
        return prompts.research(ticket, rules, notes, job)

    def follow(self, project, job, thread):
        """Finishes the job once its agent has ended."""
        if thread is None:
            self.finish(project, job, None, "its thread is gone")
            return
        if thread["status"] in t3_code.ACTIVE:
            return
        output = self.t3.output(job["thread_id"])
        if output is None and thread["status"] in ("completed", "idle"):
            # Work it left running in the background can still bring the result
            quiet = self.store.now() - t3_code.moment(thread["updatedAt"])
            if quiet < (SILENT if thread.get("pendingBackgroundTasks") else MINUTE):
                return
        self.finish(project, job, output, f"{job['model']} ended without handing anything back")

    def finish(self, project, job, output, why=""):
        """Saves what the agent left and handed back. Its folder and thread are cleared later, by tidy()."""
        repo = self.repo(project)
        form = prompts.FORMS[job["kind"]]["required"]
        if not isinstance(output, dict) or any(field not in output for field in form):
            output = None
        code = job["code"]
        ticket = self.store.get("tickets", job["ticket_id"]) if job["ticket_id"] else None
        # A conflict that is only half solved is no use to the next agent, which starts on it again. It is saved all the same
        half = not (output and output.get("result") == "done") and repo.merging(job["id"])
        if job["kind"] in ("build", "fix") and repo.worktree(job["id"]).exists():
            saved = repo.save(job["id"], f"#{ticket['id']} {ticket['title']}")
            code = code if half else saved
            if output and output["result"] == "done":
                repo.fetch()
                code, files = repo.bring_in(job["id"], self.branch(project))
                output = output | {"conflicts": files}
        if output and output.get("pictures"):
            output = output | {"pictures": self.keep_pictures(self.folder(project, job), job, output["pictures"])}
        with self.store.write():
            self.store.change("jobs", job["id"], code=code, due_at=None, ended_at=self.store.now(),
                              result=json.dumps(output) if output else None)
            if output is None and ticket:
                manager = self.manager_of(ticket)
                self.store.event("history", f"#{ticket['id']}: {why}", project["id"], manager["id"], ticket["task_id"], ticket["id"])
            if output and not ticket:
                self.pass_on(project, job, output)

    def keep_pictures(self, folder, job, names):
        kept = []
        target = self.data / "files" / str(job["ticket_id"])
        for name in names[:10]:
            source = folder / prompts.pictures(job) / pathlib.PurePath(str(name)).name
            if source.is_file() and not source.is_symlink():
                target.mkdir(mode=0o700, parents=True, exist_ok=True)
                # Two reviewers can both call one before.png
                saved = target / f"{job['id']}-{source.name}"
                shutil.copyfile(source, saved)
                kept.append(str(saved))
        return kept

    def end(self, project, job, why):
        """Stops a job's agent. What it left is saved."""
        if job["thread_id"]:
            self.t3.stop(job["thread_id"], why)
        self.finish(project, job, None, why)

    def cancel(self, project, manager, tickets, why):
        """Cancels open tickets, and tells every manager whose tickets waited for them.

        Only written down here. The next round stops the agents and closes the pull requests, and keeps trying until it has."""
        gone = {ticket["id"] for ticket in tickets}
        with self.store.write():
            for ticket in tickets:
                self.store.change("tickets", ticket["id"], state="cancelled")
                merges = [job for job in self.jobs(ticket["id"]) if job["kind"] == "merge"]
                if merges and merges[-1]["ended_at"] and self.requests(ticket, self.settings(project)):
                    # A stopped ticket's pull request is still there. drop() closes it
                    self.store.add("jobs", project_id=project["id"], ticket_id=ticket["id"], kind="merge", code=merges[-1]["code"],
                                   started_at=self.store.now())
                self.store.event("history", f"#{ticket['id']} {ticket['title']} cancelled: {why}", project["id"], manager["id"],
                                 ticket["task_id"], ticket["id"])
                self.store.run("UPDATE projects SET repair = NULL WHERE repair = ?", ticket["id"])
            for other in self.open_tickets("project_id", project["id"]):
                if gone.intersection(other["waits_for"]):
                    self.act(f"#{other['id']} {other['title']} waits for a ticket that was cancelled: "
                             f"{', '.join(f'#{number}' for number in sorted(gone.intersection(other['waits_for'])))}. Change or cancel it",
                             {"id": other["manager_id"], "project_id": project["id"]}, other["task_id"], other["id"])

    def drop(self, project, job):
        """Ends a job of a cancelled ticket, with its agent or its pull request."""
        if job["kind"] != "merge":
            # One without a thread is launch()'s, which finds its agent or removes the job
            if job["thread_id"]:
                self.end(project, job, "it was cancelled")
            return
        repo, ticket = self.repo(project), self.store.get("tickets", job["ticket_id"])
        settings = self.settings(project)
        if self.requests(ticket, settings):
            name = self.request_branch(ticket, settings)
            opened = self.gh(repo, "pr", "view", name, "--json", "state,mergeCommit")
            found = json.loads(opened) if opened else {"state": None}
            state, merged = found["state"], found["state"] == "MERGED"
            code = (found["mergeCommit"] or {}).get("oid") or job["code"] if merged else None
            # One that was there before the ticket stays the owner's
            theirs = name == ticket["start"]
            if state == "OPEN" and not theirs:
                self.gh(repo, "pr", "close", name)
            if not merged and not theirs and not repo.drop_ticket_branch(name, [other["code"] for other in self.jobs(ticket["id"]) if other["kind"] == "merge"]):
                self.tell_someone(project, self.manager_of(ticket)["id"], job["started_at"], f"The host didn't let hq delete the branch {name} of a "
                                  "cancelled ticket. Tell the owner to delete it", ticket["id"])
        else:
            repo.fetch()
            code, merged = job["code"], repo.contains(settings["branch"], job["code"])
        with self.store.write():
            self.store.change("jobs", job["id"], code=code if merged else job["code"], ended_at=self.store.now(),
                              result=json.dumps({"merged": code}) if merged else None)
            if merged:
                # Maybe without its last fixes, so it isn't done, and nothing goes on from it
                self.tell_someone(project, self.manager_of(ticket)["id"], job["started_at"], f"#{ticket['id']} {ticket['title']} had already merged when "
                                  "it was cancelled, so its change is in. Tell the owner, and add a ticket if it should come out again", ticket["id"])

    def delete(self, project, manager):
        """Everything of the manager's own goes. Rules and notes for the whole project stay. Returns what it still had to deal with."""
        tickets = self.store.all("SELECT tickets.* FROM tickets JOIN tasks ON tasks.id = task_id WHERE manager_id = ?", manager["id"])
        self.cancel(project, manager, [ticket for ticket in tickets if ticket["state"] in ("open", "stopped")], "its manager was deleted")
        # Nothing is deleted while an agent may still work on it. If one can't be stopped now, this can be called again
        for ticket in tickets:
            for job in self.jobs(ticket["id"]):
                if not job["ended_at"] and not job["thread_id"] and job["kind"] != "merge":
                    self.launch(project, job)
                    job = self.store.get("jobs", job["id"])
                if job and not job["ended_at"]:
                    self.drop(project, job)
        jobs = [job for ticket in tickets for job in self.jobs(ticket["id"])]
        for thread in {job["thread_id"] for job in jobs if job["thread_id"]}:
            self.t3.organize(thread, "archive")
        repo = self.repo(project)
        if repo.code.exists():
            repo.forget(job["id"] for job in jobs)
        for ticket in tickets:
            shutil.rmtree(self.data / "files" / str(ticket["id"]), ignore_errors=True)
        acts, gone = self.acts(manager), {ticket["id"] for ticket in tickets}
        with self.store.write():
            for other in self.store.all("SELECT * FROM tickets WHERE state IN ('open', 'stopped')"):
                waits = json.loads(other["waits_for"])
                if merged := gone.intersection(waits).intersection(ticket["id"] for ticket in tickets if ticket["state"] == "done"):
                    self.store.change("tickets", other["id"], waits_for=json.dumps([number for number in waits if number not in merged]))
            mine = "ticket_id IN (SELECT tickets.id FROM tickets JOIN tasks ON tasks.id = task_id WHERE manager_id = ?)"
            self.store.run(f"DELETE FROM jobs WHERE {mine}", manager["id"])
            self.store.run("DELETE FROM events WHERE manager_id = ?", manager["id"])
            # What a big check found about its work can be with another manager
            self.store.run(f"UPDATE events SET ticket_id = NULL, task_id = NULL WHERE {mine}", manager["id"])
            self.store.run("DELETE FROM tickets WHERE task_id IN (SELECT id FROM tasks WHERE manager_id = ?)", manager["id"])
            self.store.run("DELETE FROM tasks WHERE manager_id = ?", manager["id"])
            self.store.run("DELETE FROM managers WHERE id = ?", manager["id"])
        # The manager's own turn still runs
        self.leaving.add(manager["thread_id"])
        return acts

    # Merging

    def refuses_old_requests(self, repo, branch):
        """Whether the host takes only pull requests that are up to date with the branch."""
        for path, rule in ((f"repos/{{owner}}/{{repo}}/rules/branches/{branch}",
                            'any(.[]; .type == "required_status_checks" and .parameters.strict_required_status_checks_policy)'),
                           (f"repos/{{owner}}/{{repo}}/branches/{branch}/protection/required_status_checks", ".strict")):
            try:
                if (self.gh(repo, "api", path, "--jq", rule) or "").strip() == "true":
                    return True
            except t3_code.Unreachable:
                continue
        return False

    def message(self, ticket):
        # Not the summary, which can hold what only the owner should read
        told = [steps.result(job) or {} for job in reversed(self.jobs(ticket["id"])) if job["kind"] in ("build", "fix")]
        about = next((found["message"].strip() for found in told if found.get("message", "").strip() and found["result"] == "done"), None)
        return "\n\n".join(filter(None, (ticket["title"], about, f"hq ticket #{ticket['id']}")))

    def merge_next(self, project, merges):
        settings = self.settings(project)
        if not merges or not settings:
            return
        # One direct merge at a time
        pushing = any(not self.requests(self.store.get("tickets", job["ticket_id"]), settings) for job in self.store.all(
            "SELECT * FROM jobs WHERE project_id = ? AND kind = 'merge' AND ended_at IS NULL", project["id"]))
        for ticket, step in merges:
            requests = self.requests(ticket, settings)
            if pushing and not requests:
                continue
            if not self.may_act(ticket["manager_id"]):
                continue
            if project["repair"] not in (None, ticket["id"]):
                self.waiting[ticket["id"]] = f"waits for the repair in #{project['repair']}"
                continue
            self.waiting.pop(ticket["id"], None)
            code = self.tested(project, ticket, step.code, settings) if settings["deploys"] else step.code
            if code is None:
                continue
            job = self.store.add("jobs", project_id=project["id"], ticket_id=ticket["id"], kind="merge", code=code,
                                 started_at=self.store.now())
            self.go_on_merging(project, self.store.get("jobs", job))
            pushing = pushing or not requests

    def tested(self, project, ticket, code, settings):
        """Where merging deploys: the commit to push, once all tests passed on exactly it and the owner said yes."""
        repo, branch = self.repo(project), settings["branch"]
        jobs = self.jobs(ticket["id"])
        reviewed = max(job["id"] for job in jobs if job["kind"] == "review")
        tests = [job for job in jobs if job["kind"] == "full tests" and job["id"] > reviewed]
        passed = [job for job in tests if steps.result(job) and job["code"]]
        if passed and repo.git("rev-parse", f"{passed[-1]['code']}^") == repo.tip(branch):
            if self.said_yes(ticket):
                return passed[-1]["code"]
            self.waiting[ticket["id"]] = "waits for your yes to go live"
            self.act_once(f"{GO_LIVE}: {self.live_name(ticket)}. All tests pass. Use deploy to ask the owner",
                          {"id": ticket["manager_id"], "project_id": project["id"]}, 0, ticket["id"])
            return None
        others = self.store.one("SELECT 1 FROM jobs WHERE project_id = ? AND kind = 'full tests' AND ticket_id IS NOT NULL AND ended_at IS NULL",
                                project["id"])
        model = self.models.pick("full tests", self.t3.limits(), avoid=[job["model"] for job in tests if job not in passed])
        # One at a time, since the next merge would make the others' results old
        if self.running(ticket["manager_id"]) >= AGENTS:
            self.waiting[ticket["id"]] = "waits for a free agent"
        elif others or model is None:
            self.waiting[ticket["id"]] = "waits for the full tests"
        else:
            self.store.add("jobs", project_id=project["id"], ticket_id=ticket["id"], kind="full tests", model=model, code=code,
                           started_at=self.store.now())
        return None

    def live_name(self, ticket):
        """The ticket with the version that was reviewed, so a yes never counts for code that came after it."""
        reviewed = self.reviewed(ticket["id"])
        return f"#{ticket['id']} {ticket['title']} ({reviewed[:7] if reviewed else 'not reviewed'})"

    def said_yes(self, ticket):
        return any(self.live_name(ticket) in event["text"] for event in
                   self.store.all("SELECT text FROM events WHERE ticket_id = ? AND kind = 'owner' AND text LIKE 'Yes: %'", ticket["id"]))

    def end_merge(self, project, job, found):
        with self.store.write():
            self.store.change("jobs", job["id"], result=json.dumps(found), ended_at=self.store.now())
            if "merged" in found:
                ticket = self.store.get("tickets", job["ticket_id"]) | {"manager_id": self.manager_of(self.store.get("tickets", job["ticket_id"]))["id"]}
                self.store.event("history", f"#{ticket['id']} {ticket['title']} merged", project["id"], ticket["manager_id"], ticket["task_id"], ticket["id"])
                self.done(project, ticket)

    def go_on_merging(self, project, job):
        """Safe to repeat after a crash, or when nobody knows whether a push arrived: it looks at what is there first."""
        settings, repo = self.settings(project), self.repo(project)
        ticket = self.store.get("tickets", job["ticket_id"])
        branch = settings["branch"]
        try:
            if self.requests(ticket, settings):
                self.go_on_with_request(project, job, ticket, settings)
                return
            repo.fetch()
            if repo.contains(branch, job["code"]):
                self.end_merge(project, job, {"merged": job["code"]})
            elif settings["deploys"]:
                self.end_merge(project, job, {"merged": job["code"]} if self.was_tested(job) and self.may_push(project, ticket) and repo.push(job["code"], branch)
                               else {"moved": True})
            else:
                made, files = self.squash(project, job, ticket)
                if made is None:
                    self.end_merge(project, job, {"conflicts": files} if files else {"merged": repo.tip(branch)})
                    return
                self.store.change("jobs", job["id"], code=made)
                if not self.may_push(project, ticket):
                    self.end_merge(project, job, {"moved": True})
                # Not when the branch moved meanwhile. The next round then starts from the newest
                elif repo.push(made, branch):
                    self.end_merge(project, job, {"merged": made})
        except repos.Refused as error:
            self.end_merge(project, job, {"problem": f"it couldn't be merged: {error}"})

    def was_tested(self, job):
        """Whether the full tests still stand for what this merge would put live."""
        return any(other["kind"] == "full tests" and other["code"] == job["code"] and steps.result(other) for other in self.jobs(job["ticket_id"]))

    def may_push(self, project, ticket):
        """Asked last, since what comes before a push can take minutes."""
        return project["repair"] in (None, ticket["id"]) and self.still_may_act(ticket)

    def go_on_with_request(self, project, job, ticket, settings):
        """Opens the ticket's pull request, gets it ready, and waits until the host says it is merged or closed."""
        repo, name = self.repo(project), self.request_branch(ticket, settings)
        manager = self.manager_of(ticket)
        was_ready = self._ready.pop(job["id"], None)
        opened = self.gh(repo, "pr", "view", name, "--json", "number,url,state,mergeable,mergeStateStatus,isDraft,"
                         "reviewDecision,headRefOid,baseRefName,mergeCommit,commits,statusCheckRollup,autoMergeRequest")
        found = json.loads(opened) if opened else {"state": "none", "headRefOid": None}
        state, head = found["state"], found["headRefOid"]
        says = [found.get(field) for field in ("mergeable", "mergeStateStatus", "isDraft", "reviewDecision", "statusCheckRollup")]
        ours = [other["code"] for other in self.jobs(ticket["id"]) if other["kind"] == "merge"] + [ticket["start_code"]]
        if opened:
            self.act_once(f"The pull request of #{ticket['id']} {ticket['title']} is there: {found['url']}. Give the owner the link", manager, 0, ticket["id"])
        if state == "MERGED" and job["code"] not in [commit["oid"] for commit in found["commits"]]:
            self.end_merge(project, job, {"problem": f"the pull request was merged without this ticket's newest code: {found['url']}. "
                                                     "Compare the two, and add a new ticket for what is missing"})
        elif state == "MERGED":
            self.end_merge(project, job, {"merged": (found["mergeCommit"] or {}).get("oid") or job["code"], "waited": True})
        elif state == "OPEN" and head not in ours:
            self.act_once(f"Someone else pushed to the pull request of #{ticket['id']} {ticket['title']}, so hq leaves it to them: {found['url']}. "
                          "The ticket is done once it is merged. Tell the owner", manager, job["started_at"], ticket["id"])
        elif state == "OPEN" and found["baseRefName"] != settings["branch"]:
            self.end_merge(project, job, {"problem": f"the pull request goes to {found['baseRefName']}, not to {settings['branch']}: {found['url']}"})
        elif state == "CLOSED" and (head == job["code"] or self.adds_to(ticket, settings)):
            self.end_merge(project, job, {"problem": f"the pull request was closed without merging: {found['url']}"})
        elif settings["deploys"] and not self.was_tested(job):
            # Also when it is there already, as an older hq left it
            self.end_merge(project, job, {"moved": True})
        elif head != job["code"] or self.adds_to(ticket, settings) and job["id"] not in self._brought_up:
            # This job's code isn't there yet. An older request of this ticket may be, open or closed
            if self.may_push(project, ticket):
                self.open_request(project, job, ticket, settings, name, found, ours)
        elif found["mergeable"] == "CONFLICTING":
            self.end_merge(project, job, {"conflicts": ["see git status"], "waited": True})
        elif settings["deploys"] and self.went_on(repo, job["code"], settings["branch"]):
            self.end_merge(project, job, {"moved": True, "waited": True})
        elif was_ready == says and self.store.now() - self._looked.get(job["id"], 0) < MINUTE:
            self._ready[job["id"]] = says
        elif was_ready or job["id"] in self._told and found["mergeable"] != "UNKNOWN" or self.store.now() - self._looked.get(job["id"], 0) >= MINUTE:
            self._looked[job["id"]] = self.store.now()
            if self.look_after(project, job, ticket, settings, name, found):
                self._ready[job["id"]] = says
                self._told.add(job["id"])
            elif job["id"] in self._told and found["mergeable"] != "UNKNOWN":
                # The host works that out again each time the branch moves, which is no news
                self._told.discard(job["id"])
                self._turned[job["id"]] = self.store.now()

    @staticmethod
    def went_on(repo, code, branch):
        repo.fetch()
        return repo.git("rev-parse", f"{code}^") != repo.tip(branch)

    def look_after(self, project, job, ticket, settings, name, found):
        """Sends what fails or was said back to an agent. Then the pull request is ready, which returns True, and merges
        if the owner said so."""
        repo, manager, now = self.repo(project), self.manager_of(ticket), self.store.now()
        since = max(job["started_at"], self._turned.get(job["id"], 0))
        repo.fetch()
        if not self.adds_to(ticket, settings):
            if not repo.contains(settings["branch"], repo.git("rev-parse", f"{job['code']}^")):
                # The branch was rolled back, so merging this would bring back what was taken out
                self.end_merge(project, job, {"moved": True, "waited": True})
                return
        else:
            self.not_rolled_back(project, ticket, job["code"])
        written = self.gh(repo, "api", "graphql", "-f", f"query={pulls.QUERY}", "-F", "owner={owner}", "-F", "repo={repo}", "-F", f"number={found['number']}")
        if not self.answer_comments(project, ticket, name, written):
            # It mustn't pass for ready, or merge
            self.end_merge(project, job, {"problem": f"the comments on its pull request got no answer: {found['url']}. Send it on, and an agent writes one"})
            return
        about = f"#{ticket['id']} {ticket['title']}: {found['url']}"
        running, failed, unclear = pulls.checks(found.get("statusCheckRollup"))
        pushed = max(job["started_at"], int(repo.git("log", "-1", "--format=%ct", job["code"])))
        # The first check can pass before the host lists the others
        if running or now - pushed < CHECKS_BEGIN:
            if now - pushed >= LONG_CHECKS:
                self.act_once(f"The checks of a pull request still run after 2 hours, {about}. See what holds them up", manager, since, ticket["id"])
            return
        seen = [number for other in self.jobs(ticket["id"]) if other["kind"] == "merge" for number in (steps.result(other) or {}).get("seen", [])]
        asks, strangers = pulls.said(written, seen)
        if failed or asks:
            text = "\n\n".join((["Failed checks:\n" + "\n".join(f"- {check}" for check in failed)] if failed else []) + [text for _, text in asks])
            self.end_merge(project, job, {"feedback": text, "checks": bool(failed), "seen": [number for numbers, _ in asks for number in numbers], "waited": True})
            return
        state = found.get("mergeStateStatus")
        if found["reviewDecision"] == "CHANGES_REQUESTED" and not seen:
            self.end_merge(project, job, {"problem": f"changes were requested on the pull request: {found['url']}"})
        elif state == "BEHIND":
            self.end_merge(project, job, {"moved": True, "waited": True})
        elif found["mergeable"] != "MERGEABLE":
            return  # the host is still working it out
        elif pulls.too_many(written):
            self.act_once(f"The pull request of #{ticket['id']} has more comments than hq reads: {found['url']}. Tell the owner to look through them, and "
                          "to merge it by hand", manager, since, ticket["id"])
        elif unclear:
            # Says nothing about the work, so no agent can fix it
            self.act_once(f"Checks of a pull request neither passed nor failed, {about}: {', '.join(unclear)}. They have to pass before it is ready. "
                          "Tell the owner", manager, since, ticket["id"])
        elif found["reviewDecision"] == "CHANGES_REQUESTED" or found.get("isDraft"):
            why = "is a draft" if found.get("isDraft") else "waits for the reviewer who asked for changes, which are answered"
            self.act_once(f"The pull request of #{ticket['id']} {why}: {found['url']}. Tell the owner", manager, since, ticket["id"])
        elif ticket["stop"] == "merged pull request":
            if state == "BLOCKED":
                self.act_once(f"The pull request of #{ticket['id']} can't merge yet: {found['url']}. The host still wants something, such as an approval. "
                              "hq merges it once that is there. Tell the owner", manager, since, ticket["id"])
            elif self.may_push(project, ticket):
                try:
                    # Only this commit, and only as far as the branch's protection allows
                    self.gh(repo, "pr", "merge", name, "--squash", "--match-head-commit", job["code"])
                except t3_code.Unreachable as error:
                    self.act_once(f"The host didn't merge the pull request of {about}. {error}", manager, since, ticket["id"])
        else:
            left = " The host still wants something before it merges, such as an approval." if state == "BLOCKED" else ""
            left += f" {strangers} comments by people outside the project were left alone." if strangers else ""
            self.act_once(f"The pull request of #{ticket['id']} is ready: {found['url']}. No check fails and every comment is answered.{left} "
                          "Tell the owner. If all else of the task is done, finish it", manager, since, ticket["id"])
            return True

    def open_request(self, project, job, ticket, settings, name, found, ours):
        repo, made = self.repo(project), job["code"]
        if not settings["deploys"]:
            repo.fetch()
            made, files = self.squash(project, job, ticket)
            if made is None:
                self.end_merge(project, job, {"conflicts": files} if files else {"merged": repo.tip(settings["branch"])})
                return
            self.store.change("jobs", job["id"], code=made)
        there = repo.there(name)
        # Only the comments needed an answer, so the reviews and checks there still count
        kept = not settings["deploys"] or self.was_tested(job | {"code": there})
        same = found["state"] == "OPEN" and there in ours and kept and (there == made or not self.adds_to(ticket, settings) and
                                                               not self.went_on(repo, there, settings["branch"]) and repo.git("rev-parse", f"{there}^{{tree}}") == repo.git("rev-parse", f"{made}^{{tree}}"))
        if same:
            made = there
            self.store.change("jobs", job["id"], code=made)
        if not self.may_push(project, ticket):
            return
        if found.get("autoMergeRequest"):
            # hq says when it is ready
            self.gh(repo, "pr", "merge", name, "--disable-auto")
        # On a branch of the owner's, nothing may ever be overwritten
        push = repo.push if self.adds_to(ticket, settings) else functools.partial(repo.push_ticket_branch, there=there)
        if there and there not in [*ours, made] or not same and not push(made, name):
            self.end_merge(project, job, {"problem": f"someone else pushed to its branch {name}"})
            return
        self._brought_up.add(job["id"])
        # The next round finds it, and gives the manager the link
        if found["state"] != "OPEN":
            title, _, body = self.message(ticket).partition("\n\n")
            self.gh(repo, "pr", "create", "--head", name, "--base", settings["branch"], "--title", title, "--body", body)

    def answer_comments(self, project, ticket, name, written):
        """Posts the answer to the comments that asked for something, once the work is there. Only what was written for
        them. False when nobody wrote one."""
        jobs = self.jobs(ticket["id"])
        asked = steps.asked_last(jobs)
        if not asked:
            return True
        answered = f"Answered the comments on the pull request (merge {asked['id']})"
        if self.store.one("SELECT 1 FROM events WHERE kind = 'history' AND ticket_id = ? AND text = ?", ticket["id"], answered):
            return True
        # Killed right after it was posted, hq has no record of it
        if not pulls.posted(written, asked["id"]):
            reply = steps.reply(jobs, asked)
            if not reply:
                return False
            self.gh(self.repo(project), "pr", "comment", name, "--body", f"{reply}\n\n{pulls.mark(asked['id'])}")
        self.store.event("history", answered, project["id"], self.manager_of(ticket)["id"], ticket["task_id"], ticket["id"])
        return True

    @staticmethod
    def gh(repo, *words):
        try:
            done = subprocess.run(["gh", *words], cwd=repo.code, capture_output=True, text=True, timeout=60, stdin=subprocess.DEVNULL)
        except (OSError, subprocess.TimeoutExpired) as error:
            raise t3_code.Unreachable(f"gh {words[0]} {words[1]}: {error}") from None
        if done.returncode == 0:
            return done.stdout
        if "no pull requests found" in done.stderr:
            return None
        raise t3_code.Unreachable(f"gh {words[0]} {words[1]}: {done.stderr.strip()[-300:]}")

    # The checker

    def check(self, project):
        """Each minute: agents that hang or go wrong, times, the look every 15 minutes, and the big check."""
        running = self.store.all("SELECT * FROM jobs WHERE project_id = ? AND ended_at IS NULL AND thread_id IS NOT NULL", project["id"])
        for job in running:
            self.check_agent(project, job)
        self.update_times(project)
        self.start_look(project, [job for job in running if job["ticket_id"]])
        self.start_big_check(project)
        self.tidy(project)

    def check_agent(self, project, job):
        found = self.t3.thread(job["thread_id"], "activity", 20)
        if found is None or found["thread"]["status"] not in t3_code.ACTIVE:
            return
        now, items = self.store.now(), found["items"]
        ticket = self.store.get("tickets", job["ticket_id"]) if job["ticket_id"] else None
        manager = self.manager_of(ticket) if ticket else None
        for item in items:
            said = times.said_seconds(item["text"] or "") if item["type"] == "assistant_message" else None
            if said:
                self.store.change("jobs", job["id"], due_at=t3_code.moment(item["updatedAt"]) + said)
                job["due_at"] = now
        if ticket and not job["due_at"] and now - job["started_at"] >= ASKED_AFTER and job["id"] not in self._asked:
            self._asked.add(job["id"])
            try:
                self.t3.call("t3_thread_send", threadId=job["thread_id"], mode="steer", clientRequestId=f"hq-time-{job['id']}",
                             message="How long do you still need? Write one line, `TIME LEFT: <minutes> min`, and carry on.")
            except t3_code.Failed:
                pass  # not every model can be spoken to while it works
        if found["thread"].get("pendingRequestCount"):
            asked = self.t3.questions(job["thread_id"])
            if asked:
                self.t3.answer(job["thread_id"], asked, NOBODY)
            elif manager:
                self.act_once(f"#{ticket['id']}'s agent waits for a permission that nobody can give there", manager,
                              job["started_at"], ticket["id"])
            else:
                # Then another model tries, and after that a manager hears of it
                self.end(project, job, f"{job['model']} waited for a permission that nobody can give")
            return
        # A command, a helper of its own or a tool. T3 updates one whenever it says something
        going = [item for item in items if item["status"] == "running" and item["type"] not in ("assistant_message", "reasoning")]
        active = max([t3_code.moment(item["updatedAt"]) for item in items] + [job["started_at"]])
        if not going and now - active >= SILENT:
            self.end(project, job, f"{job['model']} did nothing for {SILENT // MINUTE} minutes")
            return
        for item in going:
            if manager and now - t3_code.moment(item["updatedAt"]) >= LONG_STEP:
                step = " ".join((item["title"] or item["text"] or item["type"].replace("_", " ")).split())[:120]
                self.act_once(f"#{ticket['id']}'s agent runs something that has said nothing for {LONG_STEP // MINUTE} minutes: {step}",
                              manager, job["started_at"], ticket["id"])
            elif not manager and now - t3_code.moment(item["updatedAt"]) >= HUNG_CHECK:
                self.end(project, job, f"{job['model']} ran something that said nothing for {HUNG_CHECK // MINUTE} minutes")
                return

    def check_machine(self):
        now = self.store.now()
        self.send_alerts()
        managers = self.store.all("SELECT DISTINCT managers.* FROM managers JOIN tasks ON tasks.manager_id = managers.id "
                                  "JOIN tickets ON tickets.task_id = tasks.id WHERE tickets.state = 'open' AND thread_id IS NOT NULL")
        if shutil.disk_usage(self.data).free < LEAST_DISK:
            for manager in managers:
                self.act_once("The desktop's disk has under 50 GB left", manager, now - 86400)
            self.alert(f"disk-{once_a_day(now)}", "The desktop's disk is nearly full", "Under 50 GB are left.")
        if self.long_queue():
            for manager in managers:
                self.act_once("Commands wait over 15 minutes in heavy's queue. Start less at once", manager, now - 2 * 3600)
        ends = self.t3.signed_in_until()
        if ends - now < SIGN_IN_WARNING:
            self.alert(f"sign-in-{once_a_day(now)}", "hq's sign-in to T3 Code ends soon", "Run hq sign-in on the desktop.")
        if datetime.datetime.fromtimestamp(now).hour >= BACKUP_HOUR and \
                once_a_day(self.store.newest_backup()) != once_a_day(now) and f"backup-{once_a_day(now)}" not in self._alerted:
            try:
                self.store.back_up()
                for project in self.store.all("SELECT * FROM projects"):
                    self.forget_old(project)
            except Exception as error:
                logging.exception("the nightly backup failed")
                self.alert(f"backup-{once_a_day(now)}", "hq's backup failed", f"{error}. The older ones are untouched.")

    @staticmethod
    def long_queue():
        try:
            lines = subprocess.run(["heavy", "status"], capture_output=True, text=True, timeout=10).stdout.splitlines()
        except (OSError, subprocess.TimeoutExpired):
            return False
        waits = [re.search(r"\s(\d+)s\s", line) for line in lines if line.startswith("waiting")]
        return any(wait and int(wait[1]) >= LONG_QUEUE for wait in waits)

    # Times

    def left(self, project, tickets):
        """Seconds left for each of these open tickets."""
        history = self.history(project["id"])
        deploys = bool((self.settings(project) or {}).get("deploys"))
        found = {}
        for ticket in tickets:
            jobs = self.jobs(ticket["id"])
            step = steps.next_step(ticket, jobs, self.notes(ticket["id"]))
            found[ticket["id"]] = times.ticket_left(ticket, jobs, step, history, self.store.now(), deploys)
        return found

    def update_times(self, project):
        """Says so when a task's time grew, with the reason."""
        tickets = self.open_tickets("project_id", project["id"])
        for task, now in times.tasks_left(tickets, self.left(project, tickets), AGENTS).items():
            mine = [ticket for ticket in tickets if ticket["task_id"] == task]
            before = self.shown.get(task)
            if before is None or now < before:
                self.shown[task] = now
            elif times.slipped(before, now):
                self.shown[task] = now
                self.store.event("history", f"Time left: {times.shown(now)}, was {times.shown(before)}: {self.reason(mine)}",
                                 project["id"], mine[0]["manager_id"], task)

    def reason(self, tickets):
        """The likeliest cause of a slip, in a few words."""
        for ticket in tickets:
            jobs = self.jobs(ticket["id"])
            rounds = steps.failed_rounds(jobs)
            if ticket["id"] in self.waiting:
                return f"#{ticket['id']} {self.waiting[ticket['id']]}"
            if rounds:
                return f"#{ticket['id']} is in its {('first', 'second', 'third')[min(rounds, 3) - 1]} round of fixes"
            if jobs and not steps.result(jobs[-1]) and jobs[-1]["ended_at"]:
                return f"#{ticket['id']} had to start again"
        return "it takes longer than expected"

    # Looks and big checks

    def start_look(self, project, running):
        last = self.store.one("SELECT * FROM jobs WHERE project_id = ? AND kind = 'look' ORDER BY id DESC", project["id"])
        now = self.store.now()
        if not running or min(job["started_at"] for job in running) > now - LOOK_EVERY or \
                last and (not last["ended_at"] or now - last["started_at"] < LOOK_EVERY):
            return
        self.start_check(project, "look")

    def start_check(self, project, kind, turn=0, avoid=()):
        model = self.models.pick(kind, self.t3.limits(), avoid=avoid, turn=turn)
        if model:
            self.store.add("jobs", project_id=project["id"], kind=kind, model=model, code=self.repo(project).tip(self.branch(project)),
                           started_at=self.store.now())

    def look_page(self, project):
        """One page about everything running."""
        parts = []
        for job in self.store.all("SELECT jobs.*, tickets.title, tickets.body FROM jobs JOIN tickets ON tickets.id = ticket_id "
                                  "WHERE jobs.project_id = ? AND ended_at IS NULL AND thread_id IS NOT NULL", project["id"]):
            found = self.t3.thread(job["thread_id"], "activity", 12, 300) or {"items": []}
            actions = [f"  - {item['type'].replace('_', ' ')}: {' '.join((item['title'] or item['text'] or '').split())[:240]}"
                       for item in found["items"] if item["type"] != "user_message"]
            minutes = (self.store.now() - job["started_at"]) // MINUTE
            parts.append(f"Ticket #{job['ticket_id']}: {job['title']}\n{job['body'][:600]}\n{job['kind']} by {job['model']} for {minutes} min, "
                         f"rounds of fixes so far: {steps.failed_rounds(self.jobs(job['ticket_id']))}\nIts latest actions:\n" + "\n".join(actions))
        return "\n\n".join(parts) or "Nothing runs any more."

    def last_check(self, project, kind, before=None):
        """The last check of everything of this kind that brought a result."""
        return self.store.one("SELECT * FROM jobs WHERE project_id = ? AND kind = ? AND ticket_id IS NULL AND result IS NOT NULL "
                              "AND (? IS NULL OR id < ?) ORDER BY id DESC", project["id"], kind, before, before)

    def merged_since(self, project, kind, before=None):
        """The tickets merged since that check, which it can't have seen."""
        last = self.last_check(project, kind, before)
        return self.store.all("SELECT tickets.*, json_extract(result, '$.merged') AS code, jobs.ended_at, tasks.manager_id FROM jobs JOIN tickets ON tickets.id = ticket_id "
                              "JOIN tasks ON tasks.id = task_id WHERE jobs.project_id = ? AND kind = 'merge' AND ended_at >= ? "
                              "AND json_extract(result, '$.merged') IS NOT NULL ORDER BY jobs.id",
                              project["id"], last["started_at"] if last else 0)

    def unchecked(self, project):
        """The merged tickets that the full tests or the audit still have to cover."""
        found = {ticket["id"]: ticket for kind in ("full tests", "audit") for ticket in self.merged_since(project, kind)}
        return [found[number] for number in sorted(found)]

    def start_big_check(self, project):
        """Full tests and an audit, side by side, after 2 hours or 20 finished tasks."""
        now, due = self.store.now(), []
        for kind in ("full tests", "audit"):
            jobs = self.store.all("SELECT * FROM jobs WHERE project_id = ? AND kind = ? AND ticket_id IS NULL ORDER BY id DESC LIMIT 50",
                                  project["id"], kind)
            finished = next((job for job in jobs if job["result"]), None)
            failed = jobs[:jobs.index(finished)] if finished else jobs
            since = finished["started_at"] if finished else 0
            merged = self.merged_since(project, kind)
            if not merged or jobs and not jobs[0]["ended_at"]:
                continue
            if len(failed) % 2:
                # At once with another model
                due.append((kind, [failed[0]["model"]]))
                continue
            if failed:
                self.tell_someone(project, merged[-1]["manager_id"], failed[0]["started_at"],
                                  f"The {kind} of everything ended twice without a result. Another try comes in 2 hours")
            tasks = self.store.one("SELECT count(DISTINCT task_id) AS n FROM events WHERE project_id = ? AND kind = 'history' "
                                   "AND text LIKE 'Done:%' AND at >= ?", project["id"], since)["n"]
            if now - (jobs[0]["started_at"] if jobs else min(ticket["ended_at"] for ticket in merged)) >= CHECK_EVERY or tasks >= CHECK_TASKS and not failed:
                due.append((kind, ()))
        if due:
            self.repo(project).fetch()
        for kind, avoid in due:
            turn = self.store.one("SELECT count(*) AS n FROM jobs WHERE project_id = ? AND kind = 'audit' AND result IS NOT NULL",
                                  project["id"])["n"]
            self.start_check(project, kind, turn=turn if kind == "audit" else 0, avoid=avoid)

    def pass_on(self, project, job, found):
        """Gives what a look or a big check found to the managers it concerns."""
        kinds = {"look": ("problems", lambda item: f"The checker says about #{item['ticket']}: {item['what']}"),
                 "full tests": ("failures", lambda item: f"The full tests fail: {item['what']}. Cause: {item['cause']}. Repair this first"),
                 "audit": ("findings", lambda item: f"The audit found: {item['what']}. Better: {item['better']}")}
        field, say = kinds[job["kind"]]
        merged = self.merged_since(project, job["kind"], before=job["id"]) if job["kind"] != "look" else []
        for item in found[field]:
            ticket = self.store.one("SELECT tickets.*, manager_id FROM tickets JOIN tasks ON tasks.id = task_id JOIN managers "
                                    "ON managers.id = manager_id WHERE tickets.id = ? AND project_id = ?", item["ticket"], project["id"])
            if ticket is None and job["kind"] == "look":
                continue
            self.tell_someone(project, ticket["manager_id"] if ticket else merged[-1]["manager_id"] if merged else None, job["started_at"],
                              say(item), ticket and ticket["id"])
        if job["kind"] == "full tests" and found["minutes"] > 10 and merged:
            self.tell_someone(project, merged[-1]["manager_id"], self.store.now() - 7 * 86400,
                              f"The full tests take over 10 minutes ({found['command']}). Suggest to the owner how to speed them up")

    def tell_someone(self, project, manager_id, since, text, ticket=None):
        """Tells this manager, another one of the project's if it is off, or else the owner."""
        on = self.store.all("SELECT * FROM managers WHERE project_id = ? AND thread_id IS NOT NULL ORDER BY id = ? DESC, id", project["id"], manager_id)
        if on:
            self.act_once(text, on[0], since, ticket)
        else:
            self.alert(f"nobody-{project['id']}-{since}-{text}", f"{project['name']} has no manager for this", f"{text}. Type /manager <name> in a thread of it.")

    # Cleaning up

    def tidy(self, project):
        """Clears the folders and threads of jobs that ended. A research agent stays until its task closes."""
        repo = self.repo(project)
        if not repo.code.exists():
            return
        for thread in set(self.t3.threads(self.t3_project(project))) - self._archived:
            jobs = self.store.all("SELECT * FROM jobs WHERE thread_id = ?", thread)
            if jobs and all(job["ended_at"] and not self.kept(job) for job in jobs):
                self.t3.organize(thread, "archive")
                self._archived.add(thread)
        work = repo.folder / "work"
        if not work.is_dir():
            return
        for folder in work.iterdir():
            job = self.store.get("jobs", int(folder.name)) if folder.name.isdigit() else None
            # Without a job, it is newer than a restored backup: somebody's work, which only the owner may delete
            if not job or not job["ended_at"] or self.read_soon(job):
                continue
            repo.close_worktree(folder.name)

    def kept(self, job):
        return job["kind"] == "research" and self.store.one(
            "SELECT 1 FROM tickets JOIN tasks ON tasks.id = task_id WHERE tickets.id = ? AND tasks.state = 'open'", job["ticket_id"])

    def read_soon(self, job):
        """Whether reviewers still read, or will, in the folder where this was built."""
        if job["kind"] not in ("build", "fix"):
            return False
        # Whatever became of the ticket, one that can't be stopped still needs it
        if any(other["id"] > job["id"] and other["kind"] == "review" and not other["ended_at"] for other in self.jobs(job["ticket_id"])):
            return True
        if self.store.get("tickets", job["ticket_id"])["state"] != "open":
            return False
        return not any(other["id"] > job["id"] and other["kind"] != "review" for other in self.jobs(job["ticket_id"]))

    def forget_old(self, project):
        """Saved code goes 30 days after its task closed. Nothing happens to a closed task's jobs later."""
        repo = self.repo(project)
        if not repo.code.exists():
            return
        old = {str(job["id"]) for job in self.store.all(
            "SELECT jobs.id FROM jobs JOIN tickets ON tickets.id = ticket_id JOIN tasks ON tasks.id = task_id WHERE project_id = ? "
            # The last thing said about a task is that it was finished or cancelled
            # One whose pull request waits for the owner is still open in a finished task
            "AND tasks.state != 'open' AND tickets.state NOT IN ('open', 'stopped') AND (SELECT max(at) FROM events WHERE task_id = tasks.id) < ?", project["id"], self.store.now() - SAVED_FOR)}
        saved = repo.git("for-each-ref", "--format=%(refname:lstrip=2)", repos.SAVED).splitlines()
        repo.forget(old.intersection(saved))
