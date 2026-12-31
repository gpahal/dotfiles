"""Backups and restores: what must never lose the records."""

import pathlib
import sqlite3
import tempfile
import unittest

import store as storage
from store import Refused


class Backups(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name)
        self.path = self.folder / "hq/hq.db"
        self.at = 1_800_000_000
        self.store = self.open()
        self.addCleanup(lambda: self.store.close())
        self.project = self.store.add("projects", name="robot", repo="x")

    def open(self):
        return storage.Store(self.path, clock=lambda: self.at)

    def back_up_later(self):
        self.at += 86400
        return self.store.back_up()

    def test_only_a_good_backup_replaces_an_older_one(self):
        backups = [self.back_up_later() for _ in range(3)]
        self.assertEqual(sorted(self.store.backups.iterdir()), backups[1:])

        def damaged(path):
            raise Refused("damaged")
        check, storage.check_backup = storage.check_backup, damaged
        self.addCleanup(setattr, storage, "check_backup", check)
        self.assertRaises(Refused, self.back_up_later)
        self.assertEqual(sorted(self.store.backups.iterdir()), backups[1:])

    def test_an_older_database_gets_the_new_columns_and_keeps_its_tickets(self):
        manager = self.store.add("managers", project_id=self.project, name="camera")
        task = self.store.add("tasks", manager_id=manager, title="It is done", state="open")
        ticket = self.store.add("tickets", task_id=task, title="Two", body="Why.", waits_for="[]", place=1, guess=5, state="open")
        tested = self.store.add("jobs", project_id=self.project, ticket_id=ticket, kind="full tests", code="c", result="{}", started_at=1, ended_at=2)
        self.store.close()
        old = sqlite3.connect(self.path)
        for column in ("stop", "start", "start_code"):
            old.execute(f"ALTER TABLE tickets DROP COLUMN {column}")
        old.execute("PRAGMA user_version = 1")
        old.commit()
        old.close()
        self.store = self.open()
        found = self.store.get("tickets", ticket)
        self.assertEqual((found["title"], found["stop"], found["start"]), ("Two", None, None))
        # It has what only the owner should read in its message
        self.assertIsNone(self.store.get("jobs", tested)["code"])

    def test_a_restore_keeps_what_it_replaces_and_never_reuses_a_number(self):
        self.store.event("note", "one", self.project)
        backup = self.store.back_up()
        later = self.store.event("note", "two", self.project)
        with self.assertRaisesRegex(Refused, "hq is running"):
            storage.restore(self.path, backup)
        self.store.close()
        aside = storage.restore(self.path, backup)
        self.store = self.open()
        self.assertEqual([row["text"] for row in self.store.all("SELECT text FROM events")], ["one"])
        self.assertGreater(self.store.event("note", "three", self.project), later)
        replaced = sqlite3.connect(aside / "hq.db")
        self.addCleanup(replaced.close)
        self.assertEqual(replaced.execute("SELECT count(*) FROM events").fetchone(), (2,))

    def test_a_restore_without_the_lost_database_leaves_a_gap(self):
        self.store.close()
        empty = self.folder / "empty/hq.db"
        fresh = storage.Store(empty, clock=lambda: self.at)
        backup = fresh.back_up()
        fresh.close()
        # What was lost had given numbers that this backup knows nothing of
        self.path.unlink()
        self.store = self.open()
        self.store.add("projects", name="begun anew", repo="y")
        self.store.close()
        storage.restore(self.path, backup)
        self.store = self.open()
        self.assertGreater(self.store.add("projects", name="robot", repo="x"), 1000)

    def test_restoring_something_else_changes_nothing(self):
        self.store.close()
        other = self.path.with_name("other.db")
        for content in (b"not a database", b""):
            other.write_bytes(content)
            self.assertRaises(Refused, storage.restore, self.path, other)
        self.assertRaises(Refused, storage.restore, self.path, self.path.with_name("missing.db"))
        self.store = self.open()
        self.assertEqual(len(self.store.all("SELECT * FROM projects")), 1)


if __name__ == "__main__":
    unittest.main()
