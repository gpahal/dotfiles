"""T3 Code, through its endpoint for agents: every thread runs there.

hq signs in once, with the owner's approval (`hq sign-in`), and that lasts 30 days. Failed means T3
refused, and Unreachable that it didn't answer, so the caller can simply try again later.
"""

import base64
import datetime
import hashlib
import json
import os
import pathlib
import secrets
import subprocess
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

URL = "http://127.0.0.1:3773"
# What Auto threads may do. hq can then start and write to those, but not to one with full access
ACCESS = "auto"
SCOPES = ("orchestration:read", "orchestration:operate")
ACTIVE = ("preparing", "queued", "starting", "running", "waiting")
LIMITS_FOR = 300
# No proxy from the environment, which would see the sign-in
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))


class Failed(Exception):
    def __init__(self, message, code=""):
        super().__init__(message)
        self.code = code


class Unreachable(Exception):
    pass


def _post(url, data, form=False, headers=None, timeout=60):
    body = urllib.parse.urlencode(data).encode() if form else json.dumps(data).encode()
    kind = "application/x-www-form-urlencoded" if form else "application/json"
    request = urllib.request.Request(url, body, {"Content-Type": kind} | (headers or {}))
    return OPENER.open(request, timeout=timeout)


def moment(text):
    """T3's times as Unix seconds."""
    return int(datetime.datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp()) if text else 0


class T3:
    def __init__(self, sign_in_file, url=URL, base_dir=None):
        self.url = url.rstrip("/")
        self.file = pathlib.Path(sign_in_file)
        # Only for trying hq with a T3 server of its own
        self.base_dir = base_dir
        self._lock = threading.Lock()
        self._session = None
        self._number = 0
        self._limits = (0, [])
        self._environment = None

    # Signing in

    def _command(self, *words, timeout=30):
        where = ["--base-dir", str(self.base_dir)] if self.base_dir else []
        try:
            return subprocess.run(["t3", *words, *where], capture_output=True, text=True, timeout=timeout, check=True).stdout
        except (OSError, subprocess.SubprocessError) as error:
            raise Unreachable(f"t3 {' '.join(words[:2])} failed: {error}") from None

    def sign_in(self):
        """Approves hq as the owner, who runs this. The code never leaves this machine."""
        back = "http://127.0.0.1/hq"
        proof = secrets.token_urlsafe(48)
        state = secrets.token_urlsafe(12)
        try:
            client = json.load(_post(f"{self.url}/oauth/mcp/register", {
                "client_name": "hq", "redirect_uris": [back], "token_endpoint_auth_method": "none"}))["client_id"]
            scopes = [word for scope in SCOPES for word in ("--scope", scope)]
            pairing = json.loads(self._command("auth", "pairing", "create", "--ttl", "5m", "--label", "hq", "--json", *scopes))
            code = next(pairing[key] for key in ("credential", "code", "token") if pairing.get(key))
            challenge = base64.urlsafe_b64encode(hashlib.sha256(proof.encode()).digest()).rstrip(b"=").decode()
            answer = json.load(_post(f"{self.url}/oauth/mcp/decision", {
                "authorization": {"response_type": "code", "client_id": client, "redirect_uri": back, "state": state,
                                  "code_challenge": challenge, "code_challenge_method": "S256",
                                  "resource": f"{self.url}/mcp"},
                "decision": {"_tag": "pairing-code", "access": ACCESS, "code": code}}))
            query = urllib.parse.parse_qs(urllib.parse.urlparse(answer["redirectTo"]).query)
            if query.get("state") != [state] or "code" not in query:
                raise Failed("T3 Code didn't approve the sign-in.")
            token = json.load(_post(f"{self.url}/oauth/mcp/token", {
                "grant_type": "authorization_code", "code": query["code"][0], "redirect_uri": back, "client_id": client,
                "code_verifier": proof, "resource": f"{self.url}/mcp"}, form=True))
        except (OSError, StopIteration, KeyError, ValueError) as error:
            raise Failed(f"T3 Code didn't approve the sign-in: {error}") from None
        self.file.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        partial = self.file.with_name("sign-in.new")
        partial.unlink(missing_ok=True)
        with os.fdopen(os.open(partial, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600), "w") as out:
            json.dump({"token": token["access_token"], "ends_at": int(time.time() + token["expires_in"])}, out)
        partial.replace(self.file)

    def _saved(self):
        try:
            return json.loads(self.file.read_text())
        except (OSError, ValueError):
            raise Unreachable("hq isn't signed in to T3 Code. Run hq sign-in on the desktop.") from None

    def signed_in_until(self):
        try:
            return self._saved()["ends_at"]
        except Unreachable:
            return 0

    # Calling

    def _rpc(self, method, params, answer=True):
        with self._lock:
            self._number += 1
            number, session = self._number, self._session
        body = {"jsonrpc": "2.0", "method": method, "params": params} | ({"id": number} if answer else {})
        headers = {"Accept": "application/json, text/event-stream", "Authorization": f"Bearer {self._saved()['token']}"}
        if session:
            headers["Mcp-Session-Id"] = session
        with _post(f"{self.url}/mcp", body, headers=headers) as response:
            text = response.read().decode()
            if response.headers.get("Mcp-Session-Id"):
                self._session = response.headers["Mcp-Session-Id"]
        if not answer:
            return None
        lines = [line[5:] for line in text.splitlines() if line.startswith("data:")] or [text]
        for line in lines:
            found = json.loads(line)
            if found.get("id") == number:
                return found
        raise Unreachable("T3 Code sent no answer.")

    def _connect(self):
        self._session = None
        self._rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                 "clientInfo": {"name": "hq", "version": "1"}})
        self._rpc("notifications/initialized", {}, answer=False)

    def call(self, tool, **given):
        for attempt in (1, 2):
            try:
                if not self._session:
                    self._connect()
                found = self._rpc("tools/call", {"name": tool, "arguments": given})
                break
            except urllib.error.HTTPError as error:
                error.close()
                if error.code == 401:
                    raise Unreachable("T3 Code no longer takes hq's sign-in. Run hq sign-in on the desktop.") from None
                # T3 Code was restarted and forgot the session
                self._session = None
                if attempt == 2:
                    raise Unreachable(f"T3 Code answered {error.code}.") from None
            except (OSError, ValueError) as error:
                raise Unreachable(f"T3 Code doesn't answer: {error}") from None
        if "result" not in found:
            raise Failed(str(found.get("error", {}).get("message", found)))
        result = found["result"]
        content = result.get("structuredContent")
        if content is None:
            content = "\n".join(part.get("text", "") for part in result.get("content", []))
            try:
                content = json.loads(content)
            except ValueError:
                pass
        if result.get("isError"):
            about = content if isinstance(content, dict) else {"message": str(content)}
            raise Failed(str(about.get("message", about)), str(about.get("code", "")))
        return content

    # Threads

    def launch(self, project, title, message, model, folder, schema, request):
        """Starts a thread, or finds the one the same request started before. Without a folder it works in the project's own checkout."""
        return self.call("t3_thread_launch", projectId=project, title=title, message=message, modelSelection=model,
                         runtimeMode="auto", workspaceStrategy={"type": "existing_worktree", "worktreePath": str(folder)} if folder else {"type": "root"},
                         outputSchema=schema, clientRequestId=request)["threadId"]

    def launched(self, project, request):
        """The thread an earlier launch with this request started, or None."""
        found = self.call("t3_thread_list", projectId=project, clientRequestId=request)["threads"]
        return found[0]["threadId"] if found else None

    def send(self, thread, message, request, schema=None):
        extra = {"outputSchema": schema} if schema else {}
        return self.call("t3_thread_send", threadId=thread, message=message, mode="queue", clientRequestId=request, **extra)

    def thread(self, thread, view="messages", limit=20, longest=4000):
        """A thread's state, its newest runs and items, or None once it is archived or deleted."""
        try:
            found = self.call("t3_thread_read", threadId=thread, view=view, limit=limit, runLimit=20, maxCharsPerItem=longest)
        except Failed as failed:
            if failed.code == "thread_not_found":
                return None
            raise
        return None if found["thread"].get("archived") else found

    def threads(self, project):
        """The project's threads by ID, archived ones left out."""
        found, cursor = {}, 0
        while cursor is not None:
            page = self.call("t3_thread_list", projectId=project, limit=100, cursor=cursor)
            found |= {thread["threadId"]: thread for thread in page["threads"]}
            cursor = page.get("nextCursor")
        return found

    def output(self, thread):
        """What the thread handed back as data, or None."""
        return self.call("t3_thread_wait", threadId=thread, timeoutMs=1000, untilOutput=True).get("output")

    def organize(self, thread, action):
        """pin, unpin, snooze, unsnooze or archive. One that is gone needs none of these."""
        if self.thread(thread, limit=1):
            self.call("t3_thread_organize", threadId=thread, action=action)

    def rename(self, thread, title):
        self.call("t3_thread_update", threadId=thread, action="rename", title=title)

    def stop(self, thread, why):
        """Returns once the thread has stopped, so that nothing writes in its folder any more."""
        for _ in range(20):
            found = self.thread(thread, limit=1)
            if not found or found["thread"]["status"] not in ACTIVE:
                return
            try:
                self.call("t3_thread_interrupt", threadId=thread, stop=True, reason=why)
            except Failed:
                pass  # it ended just now, or the next look says it didn't
            time.sleep(0.5)
        raise Unreachable("an agent doesn't stop")

    def questions(self, thread):
        """The open questions, each as {id, question, options}, with the request each belongs to."""
        found = []
        for request in self.call("t3_pending_request", action="list", threadId=thread).get("requestIds", []):
            asked = self.call("t3_pending_request", action="read", threadId=thread, requestId=request)
            found += [question | {"request": request} for question in asked["questions"]]
        return found

    def answer(self, thread, questions, text):
        """Answers every question of the requests these belong to with the same text."""
        for request in dict.fromkeys(question["request"] for question in questions):
            answers = {question["id"]: text for question in questions if question["request"] == request}
            self.call("t3_pending_request", action="respond", threadId=thread, requestId=request, answers=answers)

    def answers(self, thread):
        """What was answered in the thread, as (question, answer), oldest first."""
        found = []
        for item in sorted((self.thread(thread, "activity", 100, 20000) or {"items": []})["items"], key=lambda item: item["updatedAt"]):
            if item["type"] != "user_input_request" or item["status"] != "completed":
                continue
            try:
                asked = json.loads(item["text"])
                found += [(question["question"], asked["answers"].get(question["id"])) for question in asked["questions"]]
            except (ValueError, KeyError, TypeError, AttributeError):
                continue
        return found

    # Projects and the machine

    def project(self, folder, title):
        """The T3 project for the folder, which is added if it isn't there yet."""
        found = self._find_project(folder)
        if not found:
            # Only full access may add one through the endpoint. The command runs as the owner
            self._command("project", "add", str(folder), "--title", title)
            found = self._find_project(folder)
        if not found:
            raise Failed(f"T3 Code didn't add a project for {folder}.")
        return found

    def _find_project(self, folder):
        cursor = 0
        while cursor is not None:
            page = self.call("t3_project_list", limit=100, cursor=cursor)
            for project in page["projects"]:
                if project["workspaceRoot"] == str(folder):
                    return project["id"]
            cursor = page.get("nextCursor")
        return None

    def link(self, thread):
        """Opens the thread in T3 Code."""
        if self._environment is None:
            self._environment = self.call("t3_environment_read")["environmentId"]
        return f"https://app.t3.codes/threads/{self._environment}/{urllib.parse.quote(thread, safe='')}"

    def limits(self):
        """How much each provider has left, as {instance: percent}. One that doesn't say isn't in it."""
        checked, found = self._limits
        if time.time() - checked > LIMITS_FOR:
            found = {}
            try:
                for account in json.loads(self._command("usage", "limits"))["accounts"]:
                    # A model's own window, such as seven_day_fable, says nothing about the others
                    left = [window["remainingPercent"] for window in (account.get("limits") or {}).get("windows", [])
                            if window.get("remainingPercent") is not None and not window["id"].startswith("seven_day_")]
                    if left:
                        found[account["id"].partition(":")[2]] = min(left)
            except (Unreachable, ValueError, KeyError, TypeError):
                pass  # models then take turns
            self._limits = (time.time(), found)
        return found
