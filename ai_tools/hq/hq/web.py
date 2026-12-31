"""The panel on one port, and the managers' tools (MCP) and hand-over on another.

Both listen on loopback only. `tailscale serve` gives the panel to the tailnet. It only shows
things, so it needs no password. The tools need none either, since only this desktop reaches them.
These guards stop mistakes and other websites, not a program running as the owner.
"""

import datetime
import http.server
import json
import logging
import pathlib
import urllib.parse

import handover
import repo as repos
import t3 as t3_code
import times
from store import Refused
from tools import TOOLS, Tools

PAGE = pathlib.Path(__file__).resolve().parent.parent / "page"
FILES = {"/": ("index.html", "text/html; charset=utf-8"), "/style.css": ("style.css", "text/css; charset=utf-8"),
         "/app.js": ("app.js", "text/javascript; charset=utf-8")}
LARGEST_BODY = 2_000_000
PROTOCOLS = ("2025-06-18", "2025-03-26", "2024-11-05")


class Problem(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True


class Handler(http.server.BaseHTTPRequestHandler):
    """What the panel and the tools share. Each request is answered by route()."""

    protocol_version = "HTTP/1.1"
    server_version = "hq"
    sys_version = ""
    # Ends idle connections
    timeout = 60

    def __init__(self, engine, *args):
        self.engine = engine
        super().__init__(*args)

    def log_message(self, *args):
        pass

    def answer(self):
        # Unread bytes of a refused body would be taken for the next request
        if self.command == "POST":
            self.close_connection = True
        try:
            self.check_host()
            body = self.read_body() if self.command == "POST" else None
            address = urllib.parse.urlsplit(self.path)
            query = {name: values[0] for name, values in urllib.parse.parse_qs(address.query).items()}
            self.route(address.path, query, body)
        except Problem as problem:
            self.reply({"error": str(problem)}, problem.status)
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            self.close_connection = True
        except Exception:
            logging.exception("%s %s failed", self.command, self.path)
            self.reply({"error": "hq failed. journalctl --user -u hq says why."}, 500)

    do_GET = do_POST = answer

    def allowed_host(self, name):
        return name in ("127.0.0.1", "localhost")

    def check_host(self):
        # Else another website could give its own name this machine's address, and read the panel
        name = urllib.parse.urlsplit(f"//{self.headers.get('Host') or ''}").hostname or ""
        if not self.allowed_host(name):
            raise Problem(403, "This address isn't hq's.")

    def read_body(self):
        if self.headers.get_content_type() != "application/json":
            raise Problem(415, "Send JSON.")
        # Browsers name the site a change comes from. Nothing here is for a website
        if self.headers.get("Origin") is not None:
            raise Problem(403, "This came from a website.")
        try:
            length = int(self.headers["Content-Length"])
        except (TypeError, ValueError):
            raise Problem(411, "The length is missing.") from None
        if not 0 <= length <= LARGEST_BODY:
            raise Problem(413, "That is too long.")
        try:
            return json.loads(self.rfile.read(length))
        except ValueError:
            raise Problem(400, "That isn't JSON.") from None

    def reply(self, content, status=200):
        self.send(json.dumps(content).encode(), "application/json", status)

    def send(self, content, kind, status=200):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(content)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; "
                         "base-uri 'none'; form-action 'none'")
        if self.close_connection:
            self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(content)


class Panel(Handler):
    def allowed_host(self, name):
        return super().allowed_host(name) or name.endswith(".ts.net")

    def route(self, path, query, body):
        if self.headers.get("Tailscale-Funnel-Request"):
            raise Problem(403, "The panel is only for the tailnet.")
        if body is not None:
            raise Problem(405, "The panel is only for looking.")
        if path in FILES:
            name, kind = FILES[path]
            self.send((PAGE / name).read_bytes(), kind)
        elif path == "/api/panel":
            self.reply(panel(self.engine, query.get("manager", "")))
        else:
            raise Problem(404, "There is nothing here.")


def left_text(engine, manager, task):
    """The one time of a task."""
    still = [ticket for ticket in task["tickets"] if ticket["state"] in ("open", "stopped")]
    if handover.waits_for_owner(engine, manager, task):
        return f"{times.shown(task['seconds'])} after your answer" if task["seconds"] else "after your answer"
    if not task["tickets"]:
        return "planning"
    if not still:
        return "about to finish"
    if all(ticket["state"] == "stopped" for ticket in still):
        return "with the manager"
    return f"{times.shown(task['seconds'])} left"


def needs_you(engine, manager):
    """The questions the owner hasn't answered: those open in the chat, then the parked ones."""
    now = engine.store.now()
    asked = [{"text": question["question"], "minutes": (now - question["at"]) // 60}
             for question in engine.questions.get(manager["id"], {}).values()]
    parked = engine.store.all("SELECT * FROM events WHERE kind = 'question' AND ended_at IS NULL AND manager_id = ? ORDER BY id", manager["id"])
    return asked + [{"text": question["text"], "minutes": (now - question["at"]) // 60} for question in parked]


def panel(engine, wanted):
    """Everything the page shows: all managers in a line each, and the wanted one in full."""
    store, now = engine.store, engine.store.now()
    midnight = int(datetime.datetime.fromtimestamp(now).replace(hour=0, minute=0, second=0).timestamp())
    projects, shown = {}, None
    for manager in store.all("SELECT managers.*, projects.name AS project FROM managers JOIN projects ON projects.id = project_id "
                             "WHERE thread_id IS NOT NULL ORDER BY projects.name, managers.name"):
        tasks = handover.open_tasks(engine, manager)
        asked = needs_you(engine, manager)
        gone = engine.alive.get(manager["id"]) is False
        running = sum(ticket["since"] is not None for task in tasks for ticket in task["tickets"])
        seconds = max((task["seconds"] or 0 for task in tasks), default=0)
        projects.setdefault(manager["project"], []).append({
            "name": manager["name"], "key": f"{manager['project']}/{manager['name']}", "gone": gone,
            "needs": asked[0]["text"] if asked else "", "tasks": len(tasks), "running": running,
            "left": times.shown(seconds) if seconds and not asked else ""})
        if f"{manager['project']}/{manager['name']}" == wanted:
            finished = store.all("SELECT * FROM events WHERE manager_id = ? AND kind = 'history' AND text LIKE 'Done:%' AND at >= ? ORDER BY id DESC",
                                 manager["id"], midnight)
            repair = store.get("projects", manager["project_id"])["repair"]
            shown = {
                "name": manager["name"], "project": manager["project"], "gone": gone, "needs": asked,
                "repair": repair and f"Only the repair in #{repair} merges for now",
                "done": [{"title": event["text"].partition(": ")[2], "at": handover.clock(event["at"])} for event in finished],
                "tasks": [{"title": task["title"], "left": left_text(engine, manager, task), "slip": task["slip"], "tickets": [{
                    "id": ticket["id"], "title": ticket["title"], "state": ticket["state"], "doing": ticket["doing"],
                    "minutes": (now - ticket["since"]) // 60 if ticket["since"] else None,
                    "link": engine.t3.link(ticket["thread"]) if ticket["thread"] else ""}
                    for ticket in task["tickets"] if ticket["state"] != "cancelled"]} for task in tasks]}
    return {"projects": projects, "manager": shown, "problem": engine.problem,
            "checked": (now - engine.checked_at) // 60 if engine.checked_at else None}


class Mcp(Handler):
    """The managers' tools, and /hand-over for the hook that adds it to the owner's messages."""

    def route(self, path, query, body):
        if path == "/hand-over" and body is not None:
            self.reply({"text": self.hand_over(body)})
        elif path != "/mcp":
            raise Problem(404, "There is nothing here.")
        elif body is None:
            raise Problem(405, "hq sends nothing on its own.")
        elif not isinstance(body, dict) or "id" not in body:
            self.send(b"", "application/json", 202)
        else:
            self.reply({"jsonrpc": "2.0", "id": body["id"]} | self.call(str(body.get("method")), body.get("params") or {}))

    def hand_over(self, given):
        """For a manager's thread. Empty for any other, since the hook runs in all of them."""
        manager = self.engine.store.one("SELECT * FROM managers WHERE thread_id = ?", str(given.get("thread") or ""))
        if not manager:
            return ""
        return self.engine.hand_over(manager, full=bool(given.get("full")))

    def call(self, method, params):
        if method == "initialize":
            asked = params.get("protocolVersion")
            return {"result": {"protocolVersion": asked if asked in PROTOCOLS else PROTOCOLS[0], "capabilities": {"tools": {}},
                               "serverInfo": {"name": "hq", "version": "1"},
                               "instructions": "The owner's managers. Only for a thread that is a manager, or that gives one a request."}}
        if method == "tools/list":
            return {"result": {"tools": [described for _, described in TOOLS.values()]}}
        if method == "ping":
            return {"result": {}}
        if method != "tools/call":
            return {"error": {"code": -32601, "message": f"There is no method {method}."}}
        try:
            said, wrong = Tools(self.engine).use(str(params.get("name")), params.get("arguments") or {}), False
        except Refused as refused:
            said, wrong = str(refused), True
        except (t3_code.Unreachable, t3_code.Failed, repos.Failed) as error:
            said, wrong = f"That didn't work: {error}. Call hand_over to see how things stand before you repeat it", True
        return {"result": {"content": [{"type": "text", "text": said}], "isError": wrong}}
