"""The tools a manager works with. Each refuses in words the manager can act on.

They only write down what the manager decided. The engine then does it, within seconds.
"""

import contextlib
import json
import re

import engine as engines
import handover
import repo as repos
import t3 as t3_code
import times
from store import Refused

NAME = re.compile(r"[a-z0-9][a-z0-9-]{0,29}")
TEXT = {"type": "string"}
NUMBER = {"type": "integer"}
YES_NO = {"type": "boolean"}


def about(kind, text):
    return kind | {"description": text}


MANAGER = about(TEXT, "You, as in the hand-over: project/name, such as robot/camera")
WORDS = about(TEXT, "The owner's exact words")
TOOLS = {}


def tool(description, optional=(), reads=False, **fields):
    """reads: it changes nothing, or takes the lock itself. Any other waits until the loop's round is over."""
    def add(function):
        function.reads = reads
        TOOLS[function.__name__] = (function, {
            "name": function.__name__, "description": description,
            "inputSchema": {"type": "object", "properties": fields, "additionalProperties": False,
                            "required": [name for name in fields if name not in optional]}})
        return function
    return add


def text_of(value, what, longest=20000):
    value = str(value or "").strip()
    if not value:
        raise Refused(f"{what} is empty.")
    if len(value) > longest:
        raise Refused(f"{what} is over {longest} characters.")
    return value


def plain(value):
    """For comparing quotes: spaces, case and curly quotes don't matter."""
    return " ".join(value.replace("’", "'").replace("‘", "'").replace("“", '"').replace("”", '"').split()).casefold()


def as_text(answer):
    return answer if isinstance(answer, str) else ", ".join(map(str, answer or []))


class Tools:
    def __init__(self, engine):
        self.engine, self.store, self.t3 = engine, engine.store, engine.t3

    def use(self, name, given):
        if name not in TOOLS:
            raise Refused(f"There is no tool {name}.")
        function, described = TOOLS[name]
        schema = described["inputSchema"]
        for field in given:
            if field not in schema["properties"]:
                raise Refused(f"{name} has no field {field}. It has {', '.join(schema['properties'])}.")
        for field in schema["required"]:
            if given.get(field) is None:
                raise Refused(f"{field} is missing.")
        kinds = {"string": str, "integer": int, "boolean": bool, "array": list}
        for field, value in given.items():
            if value is not None and not isinstance(value, kinds[schema["properties"][field]["type"]]):
                raise Refused(f"{field} should be of type {schema['properties'][field]['type']}.")
        with contextlib.nullcontext() if function.reads else self.engine.lock:
            said = function(self, **given)
        self.engine.wake.set()
        return said

    # Finding things

    def manager(self, name, on=True):
        project, _, short = name.partition("/")
        found = self.store.one("SELECT managers.* FROM managers JOIN projects ON projects.id = project_id "
                               "WHERE projects.name = ? AND managers.name = ?", project, short)
        if not found:
            known = [f"{row['project']}/{row['name']}" for row in self.managers()]
            raise Refused(f"There is no manager {name}. There are: {', '.join(known) or 'none yet'}.")
        if on and not found["thread_id"]:
            raise Refused(f"{name} is off. /manager {short} turns it on again.")
        return found

    def managers(self):
        return self.store.all("SELECT managers.*, projects.name AS project FROM managers JOIN projects ON projects.id = project_id "
                              "ORDER BY projects.name, managers.name")

    def task(self, manager, number, state="open"):
        found = self.store.one("SELECT * FROM tasks WHERE id = ? AND manager_id = ?", number, manager["id"])
        if not found:
            raise Refused(f"{manager['name']} has no task {number}.")
        if state and found["state"] != state:
            raise Refused(f"Task {number} is {found['state']}.")
        return found

    def ticket(self, manager, number):
        found = self.store.one("SELECT tickets.*, tasks.state AS task_state FROM tickets JOIN tasks ON tasks.id = task_id "
                               "WHERE tickets.id = ? AND manager_id = ?", number, manager["id"])
        if not found:
            raise Refused(f"{manager['name']} has no ticket #{number}.")
        return found

    def project(self, manager):
        return self.store.get("projects", manager["project_id"])

    def owner_said(self, manager, words):
        """The owner's words count only as they wrote them, in one message or answer in this manager's thread."""
        # Without the additions it must stand there in one piece, or they could turn its meaning around
        wanted = plain(re.sub(r"\[[^\]]*\]", " ", words)).strip(" .,\"'")
        found = self.t3.thread(manager["thread_id"], limit=100, longest=20000) or {"items": []}
        said = [item["text"] for item in found["items"] if item["type"] == "user_message" and item["createdBy"] == "user"]
        said += [as_text(answer) for _, answer in self.t3.answers(manager["thread_id"]) if answer and answer != engines.NOT_ANSWERED]
        if not wanted or not any(wanted in plain(words) for words in said):
            raise Refused("The owner didn't write that here. Quote their exact words, with anything you add in [brackets].")

    def answered(self, manager, question):
        """Whether the owner chose Yes for exactly this question. The newest answer counts, and a yes with anything more doesn't."""
        said = [as_text(answer) for asked, answer in self.t3.answers(manager["thread_id"]) if plain(asked) == plain(question)]
        return bool(said) and plain(said[-1]).removesuffix("(recommended)").strip(" .!") == "yes"

    @staticmethod
    def ask(question):
        return (f"Ask the owner with your question tool, with exactly this question and two options labelled exactly \"Yes\" and \"No\". What each does "
                f"goes in its description. If they say Yes, call this again. No other answer counts.\n\n{question}")

    # The manager itself

    @tool("Become a manager, or move one to this thread. For /manager <name>.",
          name=about(TEXT, "Lowercase letters, digits and dashes, such as camera"),
          thread_id=about(TEXT, "This thread's ID: what `echo $T3CODE_THREAD_ID` prints"),
          folder=about(TEXT, "The absolute path of the folder you are in"))
    def start_manager(self, name, thread_id, folder):
        if not NAME.fullmatch(name):
            raise Refused("A manager's name has up to 30 lowercase letters, digits and dashes.")
        found = self.t3.thread(thread_id, limit=1)
        if not found:
            raise Refused(f"T3 Code has no thread {thread_id}. Give what `echo $T3CODE_THREAD_ID` prints.")
        if found["thread"]["runtimeMode"] == "full-access":
            raise Refused("hq can't write to a thread with full access. Ask the owner to set this thread's access to Auto, below the message box, "
                          f"and to type /manager {name} again.")
        try:
            title, url = repos.owner_repo(folder)
        except repos.Refused as error:
            raise Refused(f"This repo can't be used as it is: {error}") from None
        except (repos.Failed, OSError):
            raise Refused(f"{folder} isn't in a Git repo.") from None
        if not url:
            raise Refused("This repo has no remote called origin. hq fetches from it and merges to it, so it needs one.")
        with self.store.write():
            other = self.store.one("SELECT managers.*, projects.name AS project FROM managers JOIN projects ON projects.id = project_id "
                                   "WHERE thread_id = ?", thread_id)
            if other and other["name"] != name:
                raise Refused(f"This thread is already the manager {other['project']}/{other['name']}. Start {name} in a thread of its own.")
            project = self.store.one("SELECT * FROM projects WHERE repo = ?", url)
            if not project:
                taken = {row["name"] for row in self.store.all("SELECT name FROM projects")}
                title = next(option for option in [title, *(f"{title}-{number}" for number in range(2, 100))] if option not in taken)
                project = {"id": self.store.add("projects", name=title, repo=url), "settings": None}
            manager = self.store.one("SELECT * FROM managers WHERE project_id = ? AND name = ?", project["id"], name)
            new = manager is None
            old = manager
            moved = bool(manager and manager["thread_id"] and manager["thread_id"] != thread_id)
            number = manager["id"] if manager else self.store.add("managers", project_id=project["id"], name=name)
            self.store.change("managers", number, thread_id=thread_id)
        manager = self.store.get("managers", number)
        self.engine.alive[number] = True
        if moved:
            self.leave(old)
        self.t3.rename(thread_id, f"Manager: {name}")
        self.t3.organize(thread_id, "pin")
        said = self.engine.hand_over(manager, full=True, since=0 if new else None)
        project = self.project(manager)
        lines = [f"You are now the manager {project['name']}/{name}" + (", moved here from its old thread." if moved else ".")]
        if self.engine.page:
            lines.append(f"Open the panel beside the chat, 460 by 700 and dark: {self.engine.page}/#{project['name']}/{name}")
        if not project["settings"]:
            lines.append("This project isn't set up yet. Work out its settings from the repo, and call set_project before the first ticket that builds.")
        return "\n".join(lines) + "\n\n" + said

    @tool("The hand-over that comes with each message. Call it when a message came without one, and with full after your chat was shortened.",
          ("full",), reads=True, manager=MANAGER, full=about(YES_NO, "The longer one, with everything open"))
    def hand_over(self, manager, full=False):
        return self.engine.hand_over(self.manager(manager), full=bool(full))

    @tool("Everything that happened in the last hours, for /catch-up.", reads=True, manager=MANAGER, hours=NUMBER)
    def catch_up(self, manager, hours):
        manager = self.manager(manager)
        since = self.store.now() - max(1, min(hours, 24 * 14)) * 3600
        events = self.store.all("SELECT * FROM events WHERE manager_id = ? AND at >= ? AND kind != 'owner' ORDER BY id", manager["id"], since)
        now = self.store.now()
        lines = [f"- {handover.when(event['at'], now)} {event['text']}" for event in events[-150:]]
        return handover.text(self.engine, manager, since=0 if not events else events[0]["id"]) + "\n\nEverything since then:\n" + "\n".join(lines)

    def leave(self, manager):
        """Marks a thread that no longer is a manager, if it is still there."""
        try:
            self.t3.rename(manager["thread_id"], f"{manager['name']} (was a manager)")
            self.t3.organize(manager["thread_id"], "unpin")
        except t3_code.Failed:
            pass

    @tool("Turn this manager off, for /manager off. Rules, notes and history stay. Refused while work is open.", manager=MANAGER)
    def turn_off(self, manager):
        found = self.manager(manager)
        still = self.store.all("SELECT id, title FROM tasks WHERE manager_id = ? AND state = 'open'", found["id"])
        if still:
            raise Refused("These are still open: " + "; ".join(f"task {task['id']} {task['title']}" for task in still) +
                          ". Ask the owner whether to finish or cancel them. If they are to be finished, turn off once they are.")
        acts, project = self.engine.acts(found), self.project(found)
        # Those of finished tasks, which only waited for the owner
        watched = [ticket for ticket in self.engine.open_tickets("project_id", project["id"]) if ticket["manager_id"] == found["id"]]
        # First what can fail, so that nothing is off by half
        self.leave(found)
        for ticket in watched:
            self.engine.unwatch(project, ticket)
        with self.store.write():
            self.store.change("managers", found["id"], thread_id=None)
            self.store.run("UPDATE events SET ended_at = ? WHERE kind = 'act' AND ended_at IS NULL AND manager_id = ?", self.store.now(), found["id"])
        left = (" hq no longer looks after these pull requests, so failed checks and comments on them reach nobody. Tell the owner: " +
                "; ".join(f"#{ticket['id']} {ticket['title']}" for ticket in watched) + ".") if watched else ""
        return "It is off. You are no longer a manager. Close the panel." + left + self.last_things(acts)

    @staticmethod
    def last_things(acts):
        return ("\nTell the owner these last things, since no manager deals with them now:\n" +
                "\n".join(f"- {act['text']}" for act in acts)) if acts else ""

    @tool("Delete this manager with everything of its own, for /manager delete. The first call gives the question for the owner.", manager=MANAGER)
    def delete_manager(self, manager):
        found = self.manager(manager)
        project = self.project(found)
        mine = "SELECT id FROM tasks WHERE manager_id = ?"
        counts = {what: self.store.one(f"SELECT count(*) AS n FROM {table} WHERE {where}", found["id"])["n"] for what, table, where in (
            ("tasks", "tasks", "manager_id = ?"), ("tickets", "tickets", f"task_id IN ({mine})"),
            ("agents at work", "jobs", f"ended_at IS NULL AND ticket_id IN (SELECT id FROM tickets WHERE task_id IN ({mine}))"),
            ("rules", "events", "ended_at IS NULL AND kind = 'rule' AND manager_id = ?"))}
        question = f"Delete the {found['name']} manager of {project['name']} (number {found['id']}) for good?"
        if not self.answered(found, question):
            mine = [f"#{ticket['id']}" for ticket in self.engine.unchecked(project) if ticket["manager_id"] == found["id"]]
            unchecked = f" The full tests or the audit haven't covered {', '.join(mine)} yet, and don't start for them any more." if mine else ""
            listed = ", ".join(f"{number} {what}" for what, number in counts.items())
            return (self.ask(question) + f"\n\nTell them first what goes: {listed}, with its notes, pictures, and all code that isn't merged. "
                    f"Merged code and rules for the whole project stay.{unchecked} The nightly backups hold the rest for up to two days.")
        acts = self.engine.delete(project, found)
        return "It is deleted. You are no longer a manager. Close the panel, and tell the owner that archived threads stay in Settings, Archive, until they delete them." + self.last_things(acts)

    @tool("Say how this project works. Take it from the Delivery section of its AGENTS.md. What that doesn't say, work out from the repo, or ask. "
          "The first call gives the question for the owner.", reads=True, manager=MANAGER,
          branch=about(TEXT, "The development branch, which agents start from and merge to"),
          merge=about(TEXT, "'direct', or 'pull request' if a person or the host has to merge"),
          deploys=about(YES_NO, "Whether merging to that branch puts it live"))
    def set_project(self, manager, branch, merge, deploys):
        found = self.manager(manager)
        project = self.project(found)
        if merge not in ("direct", "pull request"):
            raise Refused("merge is 'direct' or 'pull request'.")
        repo = self.engine.repo(project)
        repo.clone()
        repo.fetch()
        if not repo.has_branch(branch):
            raise Refused(f"origin has no branch {branch}.")
        if merge == "pull request" and deploys and not self.engine.refuses_old_requests(repo, branch):
            raise Refused(f"Merging to {branch} goes live, so the host must refuse a pull request that isn't up to date with it, and it doesn't. "
                          "On GitHub: branch protection, 'Require branches to be up to date before merging'. Ask the owner to turn it on.")
        way = "each finished ticket is merged directly" if merge == "direct" else "each finished ticket gets a pull request"
        live = "merging puts it live, so all tests run and you are asked first" if deploys else "merging doesn't put anything live"
        with self.engine.lock:
            begun = self.store.all("SELECT DISTINCT tickets.id FROM tickets JOIN jobs ON jobs.ticket_id = tickets.id WHERE project_id = ? "
                                   "AND reviewers > 0 AND (state IN ('open', 'stopped') OR ended_at IS NULL) ORDER BY tickets.id", project["id"])
            if begun:
                raise Refused("Work that began under the old settings has to be merged or cancelled first: " +
                              ", ".join(f"#{ticket['id']}" for ticket in begun) + ".")
            old = self.engine.settings(self.project(found))
            left = self.engine.unchecked(project) if old and old["branch"] != branch else []
            if left:
                raise Refused(f"The full tests and the audit haven't covered what was merged to {old['branch']} yet: "
                              f"{', '.join(f'#{ticket['id']}' for ticket in left)}. They start at most 2 hours after a merge. Call this again after them.")
            # Names the settings it replaces, so an old yes never counts again
            last = self.store.one("SELECT * FROM events WHERE project_id = ? AND kind = 'history' AND text LIKE 'Settings agreed:%' ORDER BY id DESC",
                                  project["id"])
            question = f"For {project['name']}: work goes to the branch {branch}, {way}, and {live}. Is that right?"
            if last:
                question += f" This replaces settings {last['id']}, from {handover.day(last['at'])} {handover.clock(last['at'])}."
            if not self.answered(found, question):
                return self.ask(question)
            with self.store.write():
                self.store.change("projects", project["id"], settings=json.dumps({"branch": branch, "merge": merge, "deploys": deploys}))
                self.store.event("history", f"Settings agreed: {branch}, {merge}, {'goes live' if deploys else 'does not go live'}", project["id"])
        return ("Saved. If the root AGENTS.md doesn't say this yet, make adding it your first ticket: a section called Delivery with the development "
                "branch, whether changes reach it by direct merge or pull request, and whether merging deploys.")

    # Requests and rules

    @tool("Write down a new request, before anything else. One task for each thing the owner wants.", manager=MANAGER, words=WORDS,
          title=about(TEXT, "3 to 8 words: what will be true when it is done"))
    def add_task(self, manager, words, title):
        found = self.manager(manager)
        words, title = text_of(words, "words"), text_of(title, "title", 120)
        with self.store.write():
            task = self.store.add("tasks", manager_id=found["id"], title=title, state="open")
            self.store.event("owner", words, found["project_id"], found["id"], task)
        return f"Task {task}."

    @tool("Write down what the owner said later about a task: a change of mind, or an answer.", ("question",), manager=MANAGER, task=NUMBER,
          words=WORDS, question=about(NUMBER, "The parked question this answers"))
    def add_words(self, manager, task, words, question=None):
        found = self.manager(manager)
        self.task(found, task)
        with self.store.write():
            self.store.event("owner", text_of(words, "words"), found["project_id"], found["id"], task)
            if question is not None:
                self.close(found, question, ("question",))
        return "Saved. Now change the tickets it touches: replace the ones that began, and edit the others."

    @tool("Save a rule the owner gave, or a note for later.", ("everyone",), manager=MANAGER,
          kind=about(TEXT, "'rule' for the owner's own words, 'note' for yours"),
          text=about(TEXT, "A rule: their exact words, with anything you add in [brackets]"),
          everyone=about(YES_NO, "For the whole project's managers. A rule only if the owner said so"))
    def remember(self, manager, kind, text, everyone=False):
        found = self.manager(manager)
        text = text_of(text, "text", 2000)
        if kind not in ("rule", "note"):
            raise Refused("kind is 'rule' or 'note'.")
        if kind == "rule":
            self.owner_said(found, text)
            # Behind the quote, where they can't turn its meaning around
            added = [part.strip() for part in re.findall(r"\[([^\]]*)\]", text) if part.strip()]
            text = " ".join(re.sub(r"\[[^\]]*\]", " ", text).split()) + (f" [The manager adds: {'; '.join(added)}]" if added else "")
        number = self.store.event(kind, text, found["project_id"], None if everyone else found["id"])
        return f"Saved as {kind} {number}." + (f" Tell the owner: \"Saved as a rule: {text}\"" if kind == "rule" else "")

    def close(self, manager, number, kinds):
        found = self.store.one("SELECT * FROM events WHERE id = ? AND project_id = ? AND (manager_id IS NULL OR manager_id = ?) AND ended_at IS NULL",
                               number, manager["project_id"], manager["id"])
        if not found or found["kind"] not in kinds or found["ticket_id"]:
            raise Refused(f"There is no open {' or '.join(kinds)} {number}.")
        self.store.change("events", number, ended_at=self.store.now())
        return found

    @tool("Drop a rule, a note, or a parked question that no longer matters. Drop a rule only when the owner says so.", manager=MANAGER,
          number=NUMBER)
    def forget(self, manager, number):
        dropped = self.close(self.manager(manager), number, ("rule", "note", "question"))
        return f"Dropped {dropped['kind']} {number}: {dropped['text']}"

    @tool("Finish a task once you checked the result against the owner's words, line by line. Then tell the owner.", manager=MANAGER, task=NUMBER)
    def finish_task(self, manager, task):
        found = self.manager(manager)
        row = self.task(found, task)
        # A pull request that only waits for the owner is as far as this goes. hq still watches it
        still = [ticket for ticket in self.store.all("SELECT * FROM tickets WHERE task_id = ? AND state IN ('open', 'stopped')", task)
                 if ticket["state"] == "stopped" or not self.engine.ready(ticket)]
        if still:
            raise Refused("These tickets are still open: " + ", ".join(f"#{ticket['id']}" for ticket in still) + ". Cancel the ones not needed.")
        with self.store.write():
            self.close_task(task, "done")
            self.store.event("history", f"Done: {row['title']}", found["project_id"], found["id"], task)
        # So this turn reaches the owner's phone, even if hq began it
        self.t3.organize(found["thread_id"], "unsnooze")
        return "Done. Tell the owner what changed, how it was checked and what is still open." + self.pictures(task)

    def close_task(self, task, state):
        self.store.change("tasks", task, state=state)
        # The manager has dealt with these, so they don't wake it again
        self.store.run("UPDATE events SET ended_at = ? WHERE kind = 'act' AND ended_at IS NULL AND task_id = ?", self.store.now(), task)

    def pictures(self, task):
        kept = [picture for job in self.store.all("SELECT result FROM jobs JOIN tickets ON tickets.id = ticket_id WHERE task_id = ? AND kind = 'review' "
                                                  "AND result IS NOT NULL ORDER BY jobs.id", task)
                for picture in json.loads(job["result"]).get("pictures", [])]
        return ("\nShow these pictures, before and after, as Markdown images: " + ", ".join(dict.fromkeys(kept))) if kept else ""

    # Tickets

    @tool("Add tickets to a task. Agents start on them at once, unless they wait for another.", manager=MANAGER, task=NUMBER,
          tickets={"type": "array", "items": {"type": "object", "additionalProperties": False, "required": ["title", "body", "guess"], "properties": {
              "title": about(TEXT, "3 to 8 words: what will be true when it is done"),
              "body": about(TEXT, "Why, what you found and where, what to do, the files, the cases that must work, what to leave alone"),
              "guess": about(NUMBER, "Your honest guess in minutes"),
              "waits_for": about({"type": "array", "items": {"type": ["integer", "string"]}},
                                 "Tickets that must be merged first: their numbers, or the title of one in this same call"),
              "research": about(YES_NO, "Only finds something out, and hands back a report"),
              "reviewers": about(NUMBER, "1, or 2 of different companies when it is critical (sign-in, permissions, secrets, money, deleting or migrating "
                                         "data, concurrency, a public interface, deployment) or big (over about 500 changed lines or several parts)"),
              "start": about(TEXT, "Go on from work that is there: the number of a pull request, or a branch on origin"),
              "stop": about(TEXT, "Leave out to end the way the project's settings say. Else 'report': only review what start names. 'reviewed': build and "
                                  "review, publish nothing. 'pull request': open one and get it ready")}}})
    def add_tickets(self, manager, task, tickets):
        found = self.manager(manager)
        self.task(found, task)
        if not tickets:
            raise Refused("There are no tickets.")
        if any(not ticket.get("research") for ticket in tickets) and not self.project(found)["settings"]:
            raise Refused("This project isn't set up yet. Call set_project first.")
        # Asked before anything is saved, since these look at the host
        begun = [self.begin_at(found, ticket) for ticket in tickets]
        branches = [start["branch"] for start in begun if start.get("branch") and start["stop"] != "report"]
        if len(branches) > len(set(branches)):
            raise Refused("Two tickets would work on the same branch. Join them.")
        waiting = [start["question"] for start in begun if start.get("question")]
        if waiting:
            return self.ask(waiting[0])
        made, rows = {}, []
        with self.store.write():
            for ticket, start in zip(tickets, begun):
                unknown = set(ticket) - {"title", "body", "guess", "waits_for", "research", "reviewers", "start", "stop"}
                if unknown:
                    raise Refused(f"A ticket has no field {', '.join(unknown)}.")
                title = text_of(ticket.get("title"), "title", 120)
                if title in made:
                    raise Refused(f"Two tickets are called {title}.")
                guess = ticket.get("guess")
                if not isinstance(guess, (int, float)) or not 1 <= guess <= 600:
                    raise Refused("guess is a number of minutes, up to 600.")
                reviewers = 0 if ticket.get("research") else ticket.get("reviewers") or 1
                if reviewers not in (0, 1, 2):
                    raise Refused("reviewers is 1 or 2.")
                for one in ticket.get("waits_for") or []:
                    self.before(found, one, made)
                made[title] = start["stop"]
                rows.append({"title": title, "body": text_of(ticket.get("body"), "body", 50000), "guess": round(guess), "reviewers": reviewers,
                             "stop": start["stop"], "start": start["branch"], "start_code": start["code"]})
        # Only once nothing can be refused any more, since this changes something on the host
        for start in begun:
            if start.get("hold"):
                self.engine.gh(self.engine.repo(self.project(found)), "pr", "merge", start["hold"], "--disable-auto")
        numbers = {}
        with self.store.write():
            place = self.store.one("SELECT max(place) AS place FROM tickets")["place"] or 0
            for row, ticket in zip(rows, tickets):
                place += 1
                before = [numbers[one] if one in numbers else self.before(found, one, {}) for one in ticket.get("waits_for") or []]
                numbers[row["title"]] = self.store.add("tickets", task_id=task, waits_for=json.dumps(before), place=place, state="open", **row)
        return "Added " + ", ".join(f"#{number} {title}" for title, number in numbers.items()) + "." + "".join(start.get("say", "") for start in begun)

    def begin_at(self, manager, ticket):
        """Where a ticket starts and stops, as {branch, code, stop}, or with a question that the owner has to answer first."""
        start, stop = str(ticket.get("start") or "").strip().lstrip("#"), ticket.get("stop") or None
        if stop not in (None, "report", "reviewed", "pull request"):
            raise Refused("stop is 'report', 'reviewed' or 'pull request'. Leave it out for the usual way.")
        if ticket.get("research") and (start or stop):
            raise Refused("Research has no start or stop.")
        if stop == "report" and not start:
            raise Refused("A review that only reports needs start: what to review.")
        project = self.project(manager)
        repo, settings = self.engine.repo(project), self.engine.settings(project)

        def checked(stop):
            if stop == "pull request" and settings["merge"] == "direct" and settings["deploys"] and \
                    not self.engine.refuses_old_requests(repo, settings["branch"]):
                raise Refused(f"Merging to {settings['branch']} goes live, and the host takes pull requests that aren't up to date with it. "
                              "Leave stop out, and give the name of a branch without a pull request as start, or none.")

        checked(stop)
        if not start:
            return {"branch": None, "code": None, "stop": stop}
        repo.clone()
        # A branch can have a pull request too, and the same holds for that one
        seen = json.loads(self.engine.gh(repo, "pr", "view", start, "--json", "number,headRefName,baseRefName,isCrossRepository,state,autoMergeRequest")
                          or "{}")
        branch, opened = start, seen if seen.get("state") == "OPEN" else None
        if start.isdigit() and not opened:
            raise Refused(f"There is no open pull request {start}.")
        if opened:
            start = str(opened["number"])
            if opened["isCrossRepository"]:
                raise Refused(f"Pull request {start} comes from a fork, so hq runs none of its code. Tell the owner to review it by hand.")
            if opened["baseRefName"] != settings["branch"]:
                raise Refused(f"Pull request {start} goes to {opened['baseRefName']}, not to {settings['branch']}.")
            branch = opened["headRefName"]
        repo.fetch()
        if not repo.has_branch(branch) or branch == settings["branch"]:
            raise Refused(f"origin has no branch {branch} to start from.")
        taken = self.store.one("SELECT tickets.id FROM tickets JOIN tasks ON tasks.id = task_id JOIN managers ON managers.id = manager_id "
                               "WHERE project_id = ? AND start = ? AND tickets.state IN ('open', 'stopped') AND coalesce(stop, '') != 'report'",
                               project["id"], branch)
        if taken and stop != "report":
            raise Refused(f"#{taken['id']} already works on {branch}.")
        code = repo.tip(branch)
        # By commit, since the branches can move in between
        others = self.strangers(repo, repo.tip(settings["branch"]), code)
        question = (f"Agents will run the code on {branch}, up to {code[:12]}. It has commits by {', '.join(others)}. Do you trust all of it?" if others else "")
        if question and not self.answered(manager, question):
            return {"question": question}
        # The name of a pull request that is over can't be used for another
        found = {"branch": None if seen and not opened and stop != "report" else branch, "code": code, "stop": stop}
        if opened and stop not in ("report", "reviewed"):
            checked("pull request")
            if opened["autoMergeRequest"]:
                found["hold"] = start
                found["say"] = f" Auto-merge of pull request {start} is off now, so it can't merge halfway. Tell the owner."
            if settings["deploys"]:
                found["say"] = found.get("say", "") + f" Since merging goes live, the work gets a pull request of its own. {start} can be closed after it."
            found["stop"] = stop or "pull request"
        return found

    def strangers(self, repo, base, head):
        """Who besides the owner wrote what the commit head has and base hasn't, by their accounts on the host."""
        try:
            owner = (self.engine.gh(repo, "api", "user", "--jq", ".login") or "").strip()
            found = json.loads(self.engine.gh(repo, "api", f"repos/{{owner}}/{{repo}}/compare/{base}...{head}", "--jq", "{total: .total_commits, by: [.commits[].author.login]}"))
        except t3_code.Unreachable:
            return ["people hq can't look up"]
        others = sorted({login or "someone without an account" for login in found["by"]} - {owner})
        return others + (["others in its older commits"] if found["total"] > len(found["by"]) else [])

    @tool("Take a ticket further than it was to go, when the owner says so: get one that stops at 'reviewed' in, or have hq merge a pull request. "
          "The first call gives the question for the owner.", manager=MANAGER, ticket=NUMBER)
    def go_further(self, manager, ticket):
        found = self.manager(manager)
        row = self.ticket(found, ticket)
        project = self.project(found)
        settings = self.engine.settings(project)
        kept = row["stop"] == "reviewed" and row["state"] == "done"
        if not kept and (row["state"] != "open" or not row["reviewers"] or row["stop"] in ("report", "reviewed") or
                         not self.engine.requests(row, settings)):
            raise Refused(f"#{ticket} has no open pull request to merge, and isn't one that stopped at 'reviewed'.")
        name, branch = f"#{ticket} {row['title']} of {project['name']}", settings["branch"]
        question = f"Merge the pull request of {name} into {branch} once it is ready?"
        if kept:
            question = f"Merge {name} into {branch} now?" if settings["merge"] == "direct" else f"Open a pull request for {name} now?"
        if not self.answered(found, question):
            return self.ask(question)
        with self.store.write():
            self.store.event("owner", f"Yes: {question}", found["project_id"], found["id"], row["task_id"], ticket)
            self.store.change("tasks", row["task_id"], state="open")
            self.store.change("tickets", ticket, stop=None if kept else "merged pull request", state="open")
        return "It goes on now." if kept else "hq merges it once it is ready, as far as the branch's protection allows."

    def before(self, manager, wanted, made):
        """A ticket another waits for. It can be another manager's, in the same project. made: the stops of those added with it, by title."""
        if wanted in made:
            if made[wanted] == "reviewed":
                raise Refused(f"{wanted} doesn't get merged, so nothing can build on it.")
            return None
        number = str(wanted).lstrip("#")
        row = number.isdigit() and self.store.one(
            "SELECT tickets.state, stop FROM tickets JOIN tasks ON tasks.id = task_id JOIN managers ON managers.id = manager_id "
            "WHERE tickets.id = ? AND project_id = ?", int(number), manager["project_id"])
        if not row:
            raise Refused(f"There is no ticket {wanted} to wait for. Name one that comes earlier in this call, or its number.")
        if row["state"] == "cancelled":
            raise Refused(f"#{number} was cancelled, so nothing can wait for it.")
        if row["stop"] == "reviewed":
            raise Refused(f"#{number} doesn't get merged, so nothing can build on it. Use go_further first, if the owner wants it merged.")
        return int(number)

    @tool("Read a ticket with all its jobs, results and pictures.", reads=True, manager=MANAGER, ticket=NUMBER)
    def read_ticket(self, manager, ticket):
        row = self.ticket(self.manager(manager), ticket)
        now = self.store.now()
        lines = [f"#{ticket} {row['title']} ({row['state']}, task {row['task_id']}, guess {row['guess']} min, waits for {row['waits_for']}" +
                 (f", starts from {row['start']}" if row["start"] else "") + (f", stops at: {row['stop']}" if row["stop"] else "") + ")", "", row["body"]]
        for note in self.engine.notes(ticket):
            lines += ["", f"You added, {handover.when(note['at'], now)}: {note['text']}"]
        for job in self.engine.jobs(ticket):
            took = times.shown((job["ended_at"] or now) - job["started_at"])
            lines += ["", f"{job['kind']} by {job['model'] or 'hq'}, {handover.when(job['started_at'], now)}, {took}" +
                      (", still going" if not job["ended_at"] else "") + (f", code {job['code'][:12]}" if job["code"] else "")]
            if job["result"]:
                lines += [f"  {key}: {value if isinstance(value, str) else json.dumps(value, ensure_ascii=False)}"
                          for key, value in json.loads(job["result"]).items()]
            elif job["ended_at"]:
                lines.append("  It ended without handing anything back.")
            if job["thread_id"]:
                lines.append(f"  Thread: {self.t3.link(job['thread_id'])}")
        return "\n".join(lines)

    @tool("Change a ticket that hasn't started. One that has started is cancelled and replaced instead.", ("title", "body", "guess", "waits_for"),
          manager=MANAGER, ticket=NUMBER, title=TEXT, body=TEXT, guess=NUMBER, waits_for={"type": "array", "items": NUMBER})
    def edit_ticket(self, manager, ticket, title=None, body=None, guess=None, waits_for=None):
        found = self.manager(manager)
        row = self.ticket(found, ticket)
        with self.store.write():
            if row["state"] != "open" or self.engine.jobs(ticket):
                raise Refused(f"#{ticket} has started or is closed. Cancel it and add a new one.")
            changes = {name: value for name, value in (("title", title), ("body", body), ("guess", guess)) if value}
            if waits_for is not None:
                numbers = [self.before(found, number, {}) for number in waits_for]
                if self.waits_in_circle(ticket, numbers):
                    raise Refused("These tickets would wait for each other forever.")
                changes["waits_for"] = json.dumps(numbers)
            if changes:
                self.store.change("tickets", ticket, **changes)
        return "Changed."

    def waits_in_circle(self, ticket, numbers):
        seen, left = set(), list(numbers)
        while left:
            number = left.pop()
            if number == ticket:
                return True
            if number not in seen:
                seen.add(number)
                left += json.loads(self.store.get("tickets", number)["waits_for"])
        return False

    @tool("Move a task to the front, for 'do this first'. Work that already runs goes on.", manager=MANAGER, task=NUMBER)
    def do_first(self, manager, task):
        self.task(self.manager(manager), task)
        first = self.store.one("SELECT min(place) AS place FROM tickets")["place"] or 0
        count = self.store.one("SELECT count(*) AS n FROM tickets WHERE task_id = ?", task)["n"]
        self.store.run("UPDATE tickets SET place = place - (SELECT min(place) FROM tickets WHERE task_id = ?) + ? WHERE task_id = ?",
                       task, first - 1000 - count, task)
        return "It goes first from now on."

    @tool("Send a stopped ticket on, or ask a research agent a follow-up question.", manager=MANAGER, ticket=NUMBER,
          message=about(TEXT, "What the next agent should know or do differently"))
    def go_on(self, manager, ticket, message):
        found = self.manager(manager)
        row = self.ticket(found, ticket)
        if row["task_state"] == "cancelled" or row["task_state"] != "open" and row["state"] != "stopped":
            raise Refused(f"Task {row['task_id']} is closed. Add a new one.")
        if not (row["state"] == "stopped" or row["state"] == "done" and row["reviewers"] == 0):
            raise Refused(f"#{ticket} is {row['state']}. Only a stopped ticket, or a finished research, can be sent on.")
        with self.store.write():
            self.store.event("note", text_of(message, "message"), found["project_id"], found["id"], row["task_id"], ticket)
            # Something came up on a pull request after its task was finished
            self.store.change("tasks", row["task_id"], state="open")
            self.store.change("tickets", ticket, state="open")
        return "It goes on."

    @tool("Stop the agent that works on a ticket now. hq then starts another one on what it left.", manager=MANAGER, ticket=NUMBER,
          why=about(TEXT, "In a few words"))
    def replace_agent(self, manager, ticket, why):
        found = self.manager(manager)
        self.ticket(found, ticket)
        running = [job for job in self.engine.jobs(ticket) if not job["ended_at"] and job["thread_id"]]
        if not running:
            raise Refused(f"No agent works on #{ticket} now.")
        for job in running:
            self.engine.end(self.project(found), job, f"the manager stopped it: {text_of(why, 'why', 300)}")
        return "Stopped. Another one starts."

    @tool("Cancel tickets, or a whole task with all of its tickets. Their agents stop. What is merged stays.", ("task", "tickets"), manager=MANAGER,
          task=NUMBER, tickets={"type": "array", "items": NUMBER}, why=about(TEXT, "In a few words"))
    def cancel(self, manager, why, task=None, tickets=None):
        found = self.manager(manager)
        why = text_of(why, "why", 500)
        if (task is None) == (not tickets):
            raise Refused("Give a task, or tickets.")
        if task is not None:
            self.task(found, task)
            tickets = [row["id"] for row in self.store.all("SELECT id FROM tickets WHERE task_id = ?", task)]
        rows = [self.ticket(found, number) for number in tickets]
        merged = [f"#{row['id']} {row['title']}" for row in rows if row["state"] == "done" and row["reviewers"] and row["stop"] not in ("report", "reviewed")]
        with self.store.write():
            self.engine.cancel(self.project(found), found, [row for row in rows if row["state"] in ("open", "stopped")], why)
            if task is not None:
                self.close_task(task, "cancelled")
                self.store.event("history", f"Task {task} cancelled: {why}", found["project_id"], found["id"], task)
        return "Cancelled. Agents still at work on it stop within seconds." + (f" Already merged, and it stays: {', '.join(merged)}." if merged else "")

    # Merging

    @tool("Ask for, and then use, the owner's yes to put tickets live. The first call gives the question.", manager=MANAGER,
          tickets={"type": "array", "items": NUMBER})
    def deploy(self, manager, tickets):
        found = self.manager(manager)
        rows = [self.ticket(found, number) for number in sorted(set(tickets))]
        if not rows:
            raise Refused("Name the tickets.")
        for row in rows:
            if row["state"] != "open" or not self.store.one(
                    "SELECT 1 FROM events WHERE kind = 'act' AND ticket_id = ? AND instr(text, ?) = 1",
                    row["id"], f"{engines.GO_LIVE}: {self.engine.live_name(row)}."):
                raise Refused(f"#{row['id']} isn't ready to go live.")
        question = "Put this live? " + "; ".join(self.engine.live_name(row) for row in rows)
        if not self.answered(found, question):
            return self.ask(question)
        with self.store.write():
            for row in rows:
                self.store.event("owner", f"Yes: {question}", found["project_id"], found["id"], row["task_id"], row["id"])
        return "They go live now, one after the other. If others were merged meanwhile, all tests run again first."

    @tool("Let only one ticket merge in this project until it is merged, while the development branch is broken. 0 ends that.", manager=MANAGER,
          ticket=about(NUMBER, "The ticket with the repair, or 0"))
    def repair(self, manager, ticket):
        found = self.manager(manager)
        if ticket and self.ticket(found, ticket)["state"] not in ("open", "stopped"):
            raise Refused(f"#{ticket} is closed.")
        self.store.change("projects", found["project_id"], repair=ticket or None)
        return f"Only #{ticket} merges until it is in." if ticket else "Everything merges again."

    # From other threads

    @tool("Give a manager a request from another thread, when the owner says so there, such as 'give this to the camera manager'.",
          manager=about(TEXT, "project/name. list_managers shows them"), thread_id=about(TEXT, "Your thread's ID: what `echo $T3CODE_THREAD_ID` prints"))
    def give_to_manager(self, manager, thread_id):
        found = self.manager(manager)
        there = self.t3.thread(thread_id, limit=100, longest=8000)
        said = [item["text"] for item in (there or {"items": []})["items"] if item["type"] == "user_message" and item["createdBy"] == "user"]
        if not said:
            raise Refused(f"The owner wrote nothing in thread {thread_id}.")
        quoted = "\n".join(f"\"{words}\"" for words in said[-3:])
        self.engine.act(f"The owner gives you a request from another thread, {self.t3.link(thread_id)}. Their last messages there:\n{quoted}\n"
                        "Read that thread for the rest", found)
        return f"{manager} has it. Tell the owner."

    @tool("All managers, with what they are doing.", reads=True)
    def list_managers(self):
        lines = []
        for row in self.managers():
            count = self.store.one("SELECT count(*) AS n FROM tasks WHERE manager_id = ? AND state = 'open'", row["id"])["n"]
            lines.append(f"{row['project']}/{row['name']}: " + ("off" if not row["thread_id"] else f"{count} open"))
        return "\n".join(lines) or "There are no managers yet. The owner starts one with /manager <name>."
