"""The hq command: the service itself, signing in to T3 Code, and putting a backup in place."""

import argparse
import functools
import logging
import os
import pathlib
import signal
import sys
import threading

import alerts
import engine
import models
import store as storage
import t3
import web

# Not the XDG folders: the service doesn't see the shell's
DATA = pathlib.Path.home() / ".local/share/hq"
PORT = 3774
TOOLS_PORT = 3775


def t3_of(options):
    return t3.T3(options.data / "sign-in", options.t3_url, options.t3_base_dir)


def serve(options):
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    running = engine.Engine(storage.Store(options.data / "hq.db"), t3_of(options), models.Models(options.models), alerts.Ntfy(),
                            options.data, options.url.rstrip("/"))
    for port, handler in ((options.port, web.Panel), (options.tools_port, web.Mcp)):
        server = web.Server(("127.0.0.1", port), functools.partial(handler, running))
        threading.Thread(target=server.serve_forever, daemon=True).start()

    def stop(*_):
        # Everything is already saved, and every step can be repeated
        logging.info("stopping")
        os._exit(0)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    logging.info("the panel is at %s", options.url)
    running.run()


def sign_in(options):
    options.data.mkdir(mode=0o700, parents=True, exist_ok=True)
    try:
        t3_of(options).sign_in()
    except (t3.Failed, t3.Unreachable) as error:
        raise storage.Refused(str(error)) from None
    print("hq is signed in to T3 Code for 30 days.")


def restore(options):
    aside = storage.restore(options.data / "hq.db", options.backup)
    print(f"Restored {options.backup} in {options.data}. Start hq with systemctl --user start hq.")
    print("Work that agents did since then stays in the folders under projects/*/work there, but hq no longer knows it.")
    if aside:
        print(f"What it replaced is in {aside}. Delete it once you don't need it.")


def stopped(_):
    """For systemd, once hq keeps failing to start."""
    alerts.Ntfy().send({"key": "stopped", "title": "hq stopped",
                        "message": "Nothing new starts or merges. journalctl --user -u hq says why. Start it with systemctl --user restart hq."})


def main():
    parser = argparse.ArgumentParser(prog="hq", description="Runs the agents of your managers.")
    parser.add_argument("--data", type=pathlib.Path, default=DATA, help=argparse.SUPPRESS)
    # To try hq with a T3 Code server of its own
    parser.add_argument("--t3-url", default=t3.URL, help=argparse.SUPPRESS)
    parser.add_argument("--t3-base-dir", type=pathlib.Path, help=argparse.SUPPRESS)
    commands = parser.add_subparsers(dest="command", required=True)
    service = commands.add_parser("serve", help="run the service, as systemd does")
    service.add_argument("--url", default=f"http://127.0.0.1:{PORT}", help="the panel's address")
    service.add_argument("--port", type=int, default=PORT, help=argparse.SUPPRESS)
    service.add_argument("--tools-port", type=int, default=TOOLS_PORT, help=argparse.SUPPRESS)
    service.add_argument("--models", type=pathlib.Path, help=argparse.SUPPRESS)
    service.set_defaults(run=serve)
    commands.add_parser("sign-in", help="sign in to T3 Code, which lasts 30 days").set_defaults(run=sign_in)
    putting_back = commands.add_parser("restore", help="put a backup in place")
    putting_back.add_argument("backup", type=pathlib.Path)
    putting_back.set_defaults(run=restore)
    commands.add_parser("stopped").set_defaults(run=stopped)
    options = parser.parse_args()
    try:
        options.run(options)
    except (storage.Refused, alerts.NotSent) as refused:
        sys.exit(str(refused))


if __name__ == "__main__":
    main()
