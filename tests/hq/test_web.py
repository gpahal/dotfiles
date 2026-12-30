"""Who may reach the panel, the tools and the hand-over."""

import functools
import http.client
import json
import pathlib
import subprocess
import sys
import threading
import unittest

import web
from fakes import Case

HOOK = pathlib.Path(__file__).resolve().parents[2] / "ai_tools/skills/productivity/manager/scripts/role-hook.py"


class Web(Case):
    def setUp(self):
        super().setUp()
        self.ports = {}
        for name, handler in (("panel", web.Panel), ("tools", web.Mcp)):
            server = web.Server(("127.0.0.1", 0), functools.partial(handler, self.engine))
            threading.Thread(target=server.serve_forever, args=(0.01,), daemon=True).start()
            self.addCleanup(server.server_close)
            self.addCleanup(server.shutdown)
            self.ports[name] = server.server_address[1]

    def ask(self, server, path, body=None, **headers):
        connection = http.client.HTTPConnection("127.0.0.1", self.ports[server], timeout=5)
        self.addCleanup(connection.close)
        headers = {"Host": "127.0.0.1", "Content-Type": "application/json"} | {name.replace("_", "-"): value for name, value in headers.items()}
        connection.request("POST" if body is not None else "GET", path, json.dumps(body) if body is not None else None, headers)
        answer = connection.getresponse()
        return answer.status, answer.read().decode()

    def test_the_panel_shows_only_to_the_tailnet_and_changes_nothing(self):
        self.assertEqual(self.ask("panel", "/api/panel", Host="desktop.tail1.ts.net")[0], 200)
        self.assertEqual(self.ask("panel", "/api/panel", Host="evil.example")[0], 403)
        self.assertEqual(self.ask("panel", "/api/panel", Host="desktop.tail1.ts.net", Tailscale_Funnel_Request="?1")[0], 403)
        self.assertEqual(self.ask("panel", "/api/panel", {})[0], 405)
        self.assertEqual(self.ask("panel", "/mcp", {})[0], 405)

    def test_no_website_reaches_the_tools(self):
        call = {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "list_managers", "arguments": {}}}
        self.assertIn("robot/camera", self.ask("tools", "/mcp", call)[1])
        self.assertEqual(self.ask("tools", "/mcp", call, Origin="https://evil.example")[0], 403)
        self.assertEqual(self.ask("tools", "/mcp", call, Host="evil.example")[0], 403)
        self.assertEqual(self.ask("tools", "/mcp", call, Host="desktop.tail1.ts.net")[0], 403)
        self.assertEqual(self.ask("tools", "/mcp", call, Content_Type="text/plain")[0], 415)

    def test_the_hand_over_is_only_for_a_managers_thread(self):
        self.assertIn("robot/camera", self.ask("tools", "/hand-over", {"thread": "thread-camera"})[1])
        self.assertEqual(json.loads(self.ask("tools", "/hand-over", {"thread": "another"})[1]), {"text": ""})

    def hook(self, thread="thread-camera", port=None, **call):
        env = {"PATH": "/usr/bin", "T3CODE_THREAD_ID": thread, "HQ_HAND_OVER_URL": f"http://127.0.0.1:{port or self.ports['tools']}/hand-over"}
        done = subprocess.run([sys.executable, HOOK], input=json.dumps(call), env=env, capture_output=True, text=True, timeout=20)
        self.assertEqual((done.returncode, done.stderr), (0, ""))
        return done.stdout

    def test_the_hook_adds_it_to_the_owners_messages_and_never_gets_in_the_way(self):
        said = {"hook_event_name": "UserPromptSubmit", "prompt": "Hello"}
        self.assertIn("robot/camera", self.hook(**said))
        self.assertIn("You are the manager", self.hook(hook_event_name="SessionStart", source="compact"))
        for quiet in (self.hook(hook_event_name="SessionStart", source="startup"), self.hook("another", **said), self.hook("", **said), self.hook(agent_id="helper", **said),
                      self.hook(port=1, **said), self.hook(hook_event_name="UserPromptSubmit", prompt="[hq 12, 14:32, robot/camera. Not from the owner]")):
            self.assertEqual(quiet, "")


if __name__ == "__main__":
    unittest.main()
