"""hq's database, and the only file that opens it. schema.sql says what is in it.

Whatever a caller got wrong comes back as Refused, whose message is for the manager or the owner.
"""

import contextlib
import datetime
import fcntl
import os
import pathlib
import shutil
import sqlite3
import threading
import time

SCHEMA = pathlib.Path(__file__).with_name("schema.sql")
VERSION = 2
# What brings an older database to each version
CHANGES = {
    2: """ALTER TABLE tickets ADD COLUMN stop TEXT CHECK (stop IN ('report', 'reviewed', 'pull request', 'merged pull request'));
          ALTER TABLE tickets ADD COLUMN start TEXT;
          ALTER TABLE tickets ADD COLUMN start_code TEXT;
          -- What version 1 made to go live has the agent's own words in it, so it is made and tested again
          UPDATE jobs SET code = NULL WHERE kind = 'full tests' AND ticket_id IN (SELECT id FROM tickets WHERE state IN ('open', 'stopped'));""",
}
BACKUPS_KEPT = 2


class Refused(Exception):
    pass


def take_folder(folder):
    """Locks the data folder, so a second hq, or a restore beside a running one, can't start."""
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    lock = os.open(folder / "lock", os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        os.close(lock)
        raise Refused(f"hq is running on {folder}. Stop it first: systemctl --user stop hq") from None
    return lock


def check_backup(path):
    """Opens the file afresh, so it reads what reached the disk, and returns how many events it has."""
    try:
        copy = sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro", uri=True)
        try:
            found = copy.execute("PRAGMA integrity_check").fetchone()[0]
            if found != "ok":
                raise Refused(f"{path} is damaged: {found}")
            return copy.execute("SELECT count(*) FROM events").fetchone()[0]
        finally:
            copy.close()
    except sqlite3.Error as error:
        raise Refused(f"{path} isn't one of hq's backups: {error}") from None


def restore(path, backup):
    """Puts a backup in place of the database, which moves aside. Returns the folder it moved to, if any."""
    path, backup = pathlib.Path(path), pathlib.Path(backup)
    lock = take_folder(path.parent)
    try:
        check_backup(backup)
        partial = path.with_name("restoring")
        shutil.copyfile(backup, partial)
        partial.chmod(0o600)
        _skip_used_numbers(partial, path)
        # With its helper files, since SQLite would write an old one's changes into the restored copy
        old = [file for file in (path, *(path.with_name(path.name + end) for end in ("-wal", "-shm"))) if file.exists()]
        aside = None
        if old:
            aside = path.with_name(f"replaced-{time.strftime('%Y%m%d-%H%M%S')}")
            aside.mkdir(mode=0o700)
            for file in reversed(old):
                file.rename(aside / file.name)
        partial.rename(path)
        return aside
    finally:
        os.close(lock)


def _skip_used_numbers(copy, replaced):
    """Numbers given since the backup are still the names of folders, branches and threads."""
    known = []
    for path in (copy, replaced):
        try:
            old = sqlite3.connect(f"{path.resolve().as_uri()}?mode=ro", uri=True)
            known.append(dict(old.execute("SELECT name, seq FROM sqlite_sequence")))
            old.close()
        except sqlite3.Error:
            pass  # gone or damaged
    restored = sqlite3.connect(copy, isolation_level=None)
    for table in ("projects", "managers", "tasks", "tickets", "jobs", "events"):
        # The replaced one may have begun anew after the real one was lost, so its numbers prove little.
        # The gap is more than the days since a backup bring
        newest = max(numbers.get(table, 0) for numbers in known) + 10000
        restored.execute("DELETE FROM sqlite_sequence WHERE name = ?", (table,))
        restored.execute("INSERT INTO sqlite_sequence (name, seq) VALUES (?, ?)", (table, newest))
    restored.close()


class Store:
    def __init__(self, path, clock=time.time):
        self.path = pathlib.Path(path)
        self._clock = clock
        self._lock = threading.RLock()
        self._folder_lock = take_folder(self.path.parent)
        # Only the owner reads the file, and SQLite gives its helper files the same mode
        os.close(os.open(self.path, os.O_CREAT | os.O_RDWR, 0o600))
        self._db = sqlite3.connect(self.path, isolation_level=None, check_same_thread=False, timeout=10)
        self._db.row_factory = sqlite3.Row
        for pragma in ("journal_mode = WAL", "synchronous = FULL", "foreign_keys = ON"):
            self._db.execute(f"PRAGMA {pragma}")
        version = self._db.execute("PRAGMA user_version").fetchone()[0]
        if version > VERSION:
            raise RuntimeError(f"{self.path} is from a newer hq. Run bash setup.sh hq from the newest dotfiles.")
        if version == 0:
            self._db.executescript(f"BEGIN IMMEDIATE; {SCHEMA.read_text()}; PRAGMA user_version = {VERSION}; COMMIT;")
        else:
            for newer in range(version + 1, VERSION + 1):
                self._db.executescript(f"BEGIN IMMEDIATE; {CHANGES[newer]} PRAGMA user_version = {newer}; COMMIT;")

    def close(self):
        with self._lock:
            self._db.close()
            os.close(self._folder_lock)

    def now(self):
        return int(self._clock())

    @contextlib.contextmanager
    def write(self):
        """Everything inside is saved together, or not at all. Can be nested."""
        with self._lock:
            if self._db.in_transaction:
                yield
                return
            self._db.execute("BEGIN IMMEDIATE")
            try:
                yield
                self._db.execute("COMMIT")
            except BaseException:
                if self._db.in_transaction:
                    self._db.execute("ROLLBACK")
                raise

    def all(self, sql, *values):
        with self._lock:
            return [dict(row) for row in self._db.execute(sql, values)]

    def one(self, sql, *values):
        rows = self.all(sql, *values)
        return rows[0] if rows else None

    def run(self, sql, *values):
        with self.write():
            return self._db.execute(sql, values).rowcount

    def add(self, table, **values):
        """Table and column names come from hq's code, never from outside."""
        with self.write():
            return self._db.execute(f"INSERT INTO {table} ({', '.join(values)}) VALUES ({', '.join('?' * len(values))})",
                                    tuple(values.values())).lastrowid

    def change(self, table, row, **values):
        self.run(f"UPDATE {table} SET {', '.join(f'{name} = ?' for name in values)} WHERE id = ?", *values.values(), row)

    def get(self, table, row):
        return self.one(f"SELECT * FROM {table} WHERE id = ?", row)

    def event(self, kind, text, project, manager=None, task=None, ticket=None):
        return self.add("events", at=self.now(), kind=kind, text=text, project_id=project, manager_id=manager,
                        task_id=task, ticket_id=ticket)

    @property
    def backups(self):
        return self.path.parent / "backups"

    def back_up(self):
        """Saves a checked copy, and only then drops all but the newest two. Returns its path."""
        self.backups.mkdir(mode=0o700, exist_ok=True)
        # In UTC, so the names stay in order when the clocks change
        stamp = datetime.datetime.fromtimestamp(self.now(), datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        made = self.backups / f"hq-{stamp}.db"
        # Not *.db, so a copy cut short never counts as a backup
        partial = self.backups / "unfinished"
        partial.unlink(missing_ok=True)
        os.close(os.open(partial, os.O_CREAT | os.O_EXCL | os.O_RDWR, 0o600))
        try:
            copy = sqlite3.connect(partial, isolation_level=None)
            try:
                with self._lock:
                    self._db.backup(copy)
                    events = self._db.execute("SELECT count(*) FROM events").fetchone()[0]
                # One file, with no helper files beside it
                copy.execute("PRAGMA journal_mode = DELETE")
            finally:
                copy.close()
            if check_backup(partial) != events:
                raise RuntimeError("the new backup is missing events")
            os.replace(partial, made)
        finally:
            partial.unlink(missing_ok=True)
        for old in sorted(self.backups.glob("hq-*.db"))[:-BACKUPS_KEPT]:
            old.unlink()
        return made

    def newest_backup(self):
        """When the newest backup was made, or 0."""
        names = sorted(path.name for path in self.backups.glob("hq-*.db"))
        if not names:
            return 0
        made = datetime.datetime.strptime(names[-1], "hq-%Y%m%dT%H%M%SZ.db")
        return int(made.replace(tzinfo=datetime.timezone.utc).timestamp())
