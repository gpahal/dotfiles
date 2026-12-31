-- What hq stores: one SQLite file, ~/.local/share/hq/hq.db. Only what neither T3 Code nor Git
-- knows, and what can't be worked out. Times are Unix seconds. AUTOINCREMENT: after a manager is
-- deleted, no number is ever used again.

-- Who ------------------------------------------------------------------------------------------

CREATE TABLE projects (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    repo TEXT NOT NULL,                 -- where hq fetches from and pushes to
    settings TEXT,                      -- what the owner agreed to, as JSON. Empty until then
    repair INTEGER REFERENCES tickets ON DELETE SET NULL -- until it is done or cancelled, only it merges
);

CREATE TABLE managers (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL REFERENCES projects,
    name TEXT NOT NULL,                 -- 'camera'
    thread_id TEXT UNIQUE,              -- its T3 thread. Empty once it is off
    told INTEGER NOT NULL DEFAULT 0,    -- the last event it was told about
    UNIQUE (project_id, name)
);

-- What to do -----------------------------------------------------------------------------------

CREATE TABLE tasks (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    manager_id INTEGER NOT NULL REFERENCES managers,
    title TEXT NOT NULL,                -- the owner's own words are in events
    state TEXT NOT NULL CHECK (state IN ('open', 'done', 'cancelled'))
);

-- What it is doing right now is in the jobs on its newest code
CREATE TABLE tickets (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    task_id INTEGER NOT NULL REFERENCES tasks,
    title TEXT NOT NULL,
    body TEXT NOT NULL,                 -- why, what was found, cases, what to leave alone
    waits_for TEXT NOT NULL,            -- numbers of other tickets, as JSON
    place REAL NOT NULL,                -- its turn, changed by "do this first"
    guess INTEGER NOT NULL,             -- the manager's, in minutes
    reviewers INTEGER NOT NULL DEFAULT 1, -- 0 for research, 2 for a critical or big change
    state TEXT NOT NULL CHECK (state IN ('open', 'stopped', 'done', 'cancelled')),
    -- Where it ends. Empty: the way the project's settings say
    stop TEXT CHECK (stop IN ('report', 'reviewed', 'pull request', 'merged pull request')),
    start TEXT,                         -- a branch on origin whose work it goes on from
    start_code TEXT                     -- the commit that was there then
);

-- What hq started ------------------------------------------------------------------------------

-- An agent or a merge. The row is saved before it starts, so nothing is started twice.
-- Ended without a result: it didn't finish, and the ticket is no further
CREATE TABLE jobs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    project_id INTEGER NOT NULL REFERENCES projects,
    ticket_id INTEGER REFERENCES tickets, -- empty for a check of everything
    kind TEXT NOT NULL CHECK (kind IN
        ('build', 'fix', 'research', 'review', 'merge', 'look', 'audit', 'full tests')),
    model TEXT,                         -- and account. Empty for a merge
    thread_id TEXT,                     -- its T3 thread, once T3 has answered
    code TEXT,                          -- the commit it was given, left behind or pushes
    due_at INTEGER,                     -- when the agent says it will be done
    result TEXT,                        -- what it handed back, as JSON: done, can't go on, or bugs
    started_at INTEGER NOT NULL,
    ended_at INTEGER
);

-- What was said and what happened --------------------------------------------------------------

-- The text of a row never changes. A new rule or note ends the old one
CREATE TABLE events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    at INTEGER NOT NULL,
    project_id INTEGER NOT NULL REFERENCES projects,
    manager_id INTEGER REFERENCES managers, -- empty: for the whole project
    task_id INTEGER REFERENCES tasks,
    ticket_id INTEGER REFERENCES tickets,
    kind TEXT NOT NULL CHECK (kind IN (
        'owner',                        -- the owner's exact words about a task: request, change, answer
        'rule',                         -- the owner's exact words, for good
        'note',                         -- a manager's, for itself later or for the whole project
        'question',                     -- parked, until the owner's answer is recorded
        'act',                          -- for the manager to deal with, until it has
        'history')),                    -- one line for everything else
    text TEXT NOT NULL,
    ended_at INTEGER                    -- when a rule, note, question or act stopped counting
);
