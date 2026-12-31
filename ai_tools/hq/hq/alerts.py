"""Alerts through this machine's ntfy server, on the topic that already shows on the phone.

Only for what a manager can't say itself. Its questions and results come from T3 Code.
"""

import json
import pathlib
import urllib.error
import urllib.request

# The files the ubuntu step's alerts use. The token must never leave this machine.
URL_FILE = "/etc/dotfiles/ntfy-url"
TOKEN_FILE = "/etc/dotfiles/ntfy-token"
SERVER = "http://127.0.0.1:2586"


class NotSent(Exception):
    pass


class Ntfy:
    def __init__(self, url_file=URL_FILE, token_file=TOKEN_FILE, server=SERVER):
        self.url_file, self.token_file, self.server = pathlib.Path(url_file), pathlib.Path(token_file), server
        # No proxy from the environment, which would see the token
        self.opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    def send(self, alert):
        try:
            url = self.url_file.read_text().split("\n")[0].strip()
            token = self.token_file.read_text().split("\n")[0].strip()
        except OSError as error:
            raise NotSent(f"can't read {error.filename}; run just alerts") from None
        server, _, topic = url.rpartition("/")
        if server != self.server or not topic or not token:
            raise NotSent(f"{self.url_file} doesn't name a topic on {self.server}; run just alerts")
        body = {"topic": topic, "title": alert["title"], "message": alert["message"], "priority": 4,
                # ntfy replaces the notification of the last alert with the same ID
                "sequence_id": f"hq-{alert['key']}"[:64]}
        if alert.get("link"):
            body["click"] = alert["link"]
        request = urllib.request.Request(server + "/", json.dumps(body).encode(),
                                         {"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
        try:
            with self.opener.open(request, timeout=10):
                pass
        except (OSError, urllib.error.URLError) as error:
            raise NotSent(f"ntfy didn't accept it: {error}") from None
