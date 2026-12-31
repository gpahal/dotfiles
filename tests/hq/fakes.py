"""What the hq tests share: T3 Code played by a few lines, real Git repos, and a clock the test moves."""

import datetime
import os
import pathlib
import subprocess
import tempfile
import unittest

import engine as engines
import models
import store as storage
import t3 as t3_code
import tools

START = datetime.datetime(2027, 1, 4, 10, 0).timestamp()
DONE = {"result": "done", "summary": "Did it.", "message": "It does it.", "tested": "All of it.", "not_tested": "", "reply": ""}
FINE = {"bugs": [], "testing": "Good.", "pictures": []}
BUG = {"bugs": [{"what": "It breaks.", "shown": "Run it."}], "testing": "Thin.", "pictures": []}
REPORT = {"result": "done", "summary": "Yes.", "report": "Long.", "unsure": ""}


class Killed(BaseException):
    """hq was killed right here."""


class T3:
    """Threads as hq sees them. The test plays the agents and the owner."""

    def __init__(self, clock):
        self.clock, self.all, self.requests, self.down = clock, {}, {}, False
        self.lose_answers = False

    def _time(self, at=None):
        return datetime.datetime.fromtimestamp(at or self.clock(), datetime.timezone.utc).isoformat()

    def new(self, thread, **more):
        self.all[thread] = {"threadId": thread, "status": "completed", "archived": False, "runtimeMode": "auto", "snoozed": False, "snoozedUntil": None,
                            "updatedAt": self._time(), "pendingRequestCount": 0, "title": "", "messages": [], "items": [], "runs": [],
                            "output": None, "asked": [], "answered": [], **more}
        return self.all[thread]

    def _run(self, thread, text, by):
        found = self.all[thread]
        run = {"runId": f"{thread}:{len(found['runs']) + 1}", "ordinal": len(found["runs"]) + 1, "status": "running"}
        found["runs"].append(run)
        found["messages"].append({"type": "user_message", "createdBy": by, "text": text, "runId": run["runId"], "updatedAt": self._time()})
        found.update(status="running", output=None, updatedAt=self._time())
        return run

    def says(self, thread, text):
        """The owner writes."""
        return self._run(thread, text, "user")

    def ends(self, thread, output=None, status="completed"):
        found = self.all[thread]
        found["runs"][-1]["status"] = status
        found.update(status=status, output=output, updatedAt=self._time())

    # What hq calls

    def launch(self, project, title, message, model, folder, schema, request):
        if self.down:
            raise t3_code.Unreachable("down")
        if request not in self.requests:
            self.requests[request] = thread = f"agent-{len(self.requests) + 1}"
            self.new(thread, title=title, folder=folder and pathlib.Path(folder), model=model, project=project)
            self._run(thread, message, "agent")
        if self.lose_answers:
            raise Killed
        return self.requests[request]

    def launched(self, project, request):
        found = self.requests.get(request)
        # As T3 does, only what launch() started
        return found if isinstance(found, str) else None

    def send(self, thread, message, request, schema=None):
        if request not in self.requests:
            self.requests[request] = self._run(thread, message, "agent")
        return self.requests[request]

    def thread(self, thread, view="messages", limit=20, longest=4000):
        found = self.all.get(thread)
        if self.down:
            raise t3_code.Unreachable("down")
        if not found or found["archived"]:
            return None
        items = found["messages"] if view == "messages" else found["items"]
        return {"thread": found, "recentRuns": found["runs"][-20:], "items": items[-limit:]}

    def threads(self, project):
        return {name: found for name, found in self.all.items() if not found["archived"]}

    def output(self, thread):
        return self.all[thread]["output"]

    def organize(self, thread, action):
        if thread not in self.all:
            return
        if action == "archive":
            self.all[thread]["archived"] = True
        elif action in ("snooze", "unsnooze"):
            self.all[thread].update(snoozed=action == "snooze", snoozedUntil="9999-12-31T00:00:00Z" if action == "snooze" else None)

    def rename(self, thread, title):
        self.all[thread]["title"] = title

    def stop(self, thread, why):
        if self.all[thread]["status"] == "running":
            self.ends(thread, status="interrupted")

    def questions(self, thread):
        return self.all[thread]["asked"]

    def ask(self, thread, question):
        self.all[thread].update(pendingRequestCount=1, asked=[{"request": "r1", "id": question, "question": question,
                                                              "options": [{"label": "Yes"}, {"label": "No"}]}])

    def answer(self, thread, questions, text):
        self.all[thread]["answered"] += [(question["question"], text) for question in questions]
        self.all[thread].update(pendingRequestCount=0, asked=[])

    def answers(self, thread):
        return self.all[thread]["answered"]

    def project(self, folder, title):
        return "project"

    def link(self, thread):
        return f"https://t3/{thread}"

    def limits(self):
        return {}

    def signed_in_until(self):
        return self.clock() + 30 * 86400

    def call(self, tool, **given):
        return {}


class Phone:
    def __init__(self):
        self.sent = []

    def send(self, alert):
        self.sent.append(alert)


def git(folder, *words):
    return subprocess.run(["git", *words], cwd=folder, check=True, capture_output=True, text=True).stdout.strip()


class Case(unittest.TestCase):
    """A project called robot with one manager, camera."""

    def setUp(self):
        # In memory where there is one, since each new database waits for the disk, seconds long while others write to it
        folder = tempfile.TemporaryDirectory(dir="/dev/shm" if os.access("/dev/shm", os.W_OK) else None)
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name)
        self.at = START
        self.remote = self.folder / "robot.git"
        git(self.folder, "init", "--quiet", "--bare", "-b", "main", str(self.remote))
        self.mine = self.folder / "robot"
        git(self.folder, "clone", "--quiet", str(self.remote), str(self.mine))
        (self.mine / "code").write_text("one\ntwo\nthree\n")
        git(self.mine, "checkout", "-B", "main")
        git(self.mine, "add", "code")
        git(self.mine, "commit", "--quiet", "-m", "Start")
        git(self.mine, "push", "--quiet", "-u", "origin", "main")
        self.t3, self.phone = T3(lambda: self.at), Phone()
        self.start()
        self.camera = self.new_manager("camera")

    def start(self):
        """A new hq on the same data, as after it was killed."""
        if hasattr(self, "store"):
            self.store.close()
        self.store = storage.Store(self.folder / "hq/hq.db", clock=lambda: self.at)
        if not hasattr(self, "closing"):
            self.closing = True
            self.addCleanup(lambda: self.store.close())
        self.engine = engines.Engine(self.store, self.t3, models.Models(), self.phone, self.folder / "hq")
        # The machine's own disk, queue and clock aren't tested here
        self.engine.check_machine = lambda: None
        self.tools = tools.Tools(self.engine)

    def new_manager(self, name, deploys=False):
        self.t3.new(f"thread-{name}")
        self.use("start_manager", name=name, thread_id=f"thread-{name}", folder=str(self.mine))
        self.settings(deploys)
        return f"robot/{name}"

    def settings(self, deploys=False):
        self.store.run("UPDATE projects SET settings = ?", '{"branch": "main", "merge": "direct", "deploys": %s}' % str(deploys).lower())

    def use(self, tool, **given):
        return self.tools.use(tool, given)

    def says_yes(self, tool, **given):
        question = self.use(tool, **given).partition("\n\n")[2]
        self.t3.all["thread-camera"]["answered"].append((question, "Yes"))
        return self.use(tool, **given)

    def tickets(self, *tickets, manager=None):
        """A task with these tickets, given as (title, extra fields). Returns their numbers."""
        manager = manager or self.camera
        task = int(self.use("add_task", manager=manager, words="Do it.", title="It is done").split()[1].strip("."))
        self.use("add_tickets", manager=manager, task=task,
                 tickets=[{"title": title, "body": "Why and how.", "guess": 20} | more for title, more in tickets])
        self.task = task
        return [row["id"] for row in self.store.all("SELECT id FROM tickets WHERE task_id = ? ORDER BY id", task)]

    def rounds(self, count=3, minutes=0.1):
        for _ in range(count):
            self.at += minutes * 60
            self.engine.round()

    def job(self, ticket, kind=None):
        """The ticket's newest job, which should be of this kind and running."""
        job = self.store.all("SELECT * FROM jobs WHERE ticket_id = ? ORDER BY id", ticket)[-1]
        if kind:
            self.assertEqual((job["kind"], job["ended_at"]), (kind, None))
        return job

    def hand_back(self, job, output, **files):
        """The job's agent writes these files, and ends."""
        for name, text in files.items():
            (self.t3.all[job["thread_id"]]["folder"] / name).write_text(text)
        self.t3.ends(job["thread_id"], output)
        self.rounds()

    def built(self, ticket, **files):
        self.hand_back(self.job(ticket, "build"), DONE, **files)

    def merged(self):
        """The remote's branch: its file, and the titles of what was merged, oldest first."""
        return git(self.remote, "show", "main:code"), git(self.remote, "log", "--reverse", "--format=%s", "main").splitlines()[1:]

    def state(self, ticket):
        return self.store.get("tickets", ticket)["state"]

    def acts(self, manager="camera"):
        return [row["text"] for row in self.store.all(
            "SELECT text FROM events JOIN managers ON managers.id = manager_id WHERE kind = 'act' AND name = ? ORDER BY events.id", manager)]
