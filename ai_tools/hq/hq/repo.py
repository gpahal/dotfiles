"""hq's own clone of a project. The owner's folders, branches and worktrees are never touched.

Agents work in worktrees without a branch, since some can't write to Git. hq saves what they left, and
keeps each saved commit under refs/hq/<job>.
"""

import os
import pathlib
import re
import shutil
import subprocess
import tempfile

# A clone can be long. Anything else that takes this long hangs.
CLONE_SECONDS = 1800
SECONDS = 180
SAVED = "refs/hq"


class Failed(Exception):
    """Git's own words, for the manager."""


class Refused(Failed):
    """Git, the host or hq said no for good, so trying again won't help."""


def git(*words, folder, check=True, seconds=SECONDS, hooks=False):
    """Hooks run only on what is published. Anywhere else they could add what nobody reviewed."""
    env = os.environ | {"GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C", "GIT_EDITOR": "true"}
    # The shell's or a hook's own repo must not win over the folder
    for name in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"):
        env.pop(name, None)
    if not hooks:
        # Behind any that the environment brings
        count = int(env.get("GIT_CONFIG_COUNT") or 0)
        env |= {"GIT_CONFIG_COUNT": str(count + 1), f"GIT_CONFIG_KEY_{count}": "core.hooksPath", f"GIT_CONFIG_VALUE_{count}": "/dev/null"}
    try:
        done = subprocess.run(["git", *words], cwd=folder, env=env, capture_output=True, text=True, errors="replace",
                              timeout=seconds, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        raise Failed(f"git {words[0]} took over {seconds // 60} minutes") from None
    if check and done.returncode:
        raise Failed((done.stderr or done.stdout).strip()[-1500:] or f"git {words[0]} failed")
    return done if not check else done.stdout.strip()


def owner_repo(folder):
    """The main checkout a folder belongs to, as (name, where hq fetches from and pushes to)."""
    common = pathlib.Path(git("rev-parse", "--path-format=absolute", "--git-common-dir", folder=folder))
    main = common.parent if common.name == ".git" else common
    top = pathlib.Path(git("rev-parse", "--show-toplevel", folder=folder, check=False).stdout.strip() or main)

    def full(url):
        return str((top / url).resolve()) if "://" not in url and ":" not in url.partition("/")[0] else url

    def used(repo):
        """What Git makes of origin there, to fetch and to push. Never shown or kept: the owner's settings can put a password in it."""
        return [[full(url) for url in git("remote", "get-url", "--all", *push, "origin", folder=repo).splitlines()] for push in ((), ("--push",))]
    url = git("config", "--get", "remote.origin.url", folder=folder, check=False).stdout.strip()
    if url:
        url = full(url)
        with tempfile.TemporaryDirectory() as copy:
            # hq's copy is on no branch, so settings for a branch don't reach it. None are for this one
            git("init", "--quiet", "--initial-branch=hq-without-a-branch", folder=copy)
            git("config", "remote.origin.url", url, folder=copy)
            if used(folder) != used(copy):
                raise Refused("hq's own copy would fetch or push somewhere else than this checkout does. Its origin has several addresses, an address "
                              "of its own for pushing, or settings that only this checkout has. git remote -v shows them, and "
                              "git config --show-origin --get-regexp '^(remote|url)' where they are set. Origin needs one address, set in this repo")
    return main.name.removesuffix(".git"), url


class Repo:
    def __init__(self, folder, url):
        self.folder = pathlib.Path(folder)
        self.url = url
        self.code = self.folder / "code"

    def git(self, *words, folder=None, **options):
        return git(*words, folder=folder or self.code, **options)

    def clone(self):
        if (self.code / ".git").exists():
            if self.git("config", "--get", "remote.origin.url") != self.url:
                raise Failed(f"{self.code} is a clone of another repo than {self.url}")
            return
        partial = self.folder / "cloning"
        shutil.rmtree(partial, ignore_errors=True)
        self.folder.mkdir(mode=0o700, parents=True, exist_ok=True)
        git("clone", "--no-checkout", self.url, str(partial), folder=self.folder, seconds=CLONE_SECONDS)
        git("checkout", "--detach", folder=partial)
        partial.rename(self.code)

    def fetch(self):
        self.git("fetch", "--prune", "origin")

    def default_branch(self):
        return self.git("rev-parse", "--abbrev-ref", "origin/HEAD").removeprefix("origin/")

    def has_branch(self, branch):
        return self.git("rev-parse", "--verify", "--quiet", f"refs/remotes/origin/{branch}", check=False).returncode == 0

    def tip(self, branch):
        return self.git("rev-parse", f"refs/remotes/origin/{branch}")

    def contains(self, where, commit):
        """Whether the commit is in it: a commit, or a branch as origin has it."""
        found = where if re.fullmatch("[0-9a-f]{40}|[0-9a-f]{64}", where) else f"refs/remotes/origin/{where}"
        return self.git("merge-base", "--is-ancestor", commit, found, check=False).returncode == 0

    # Worktrees, one for each job that changes something

    def worktree(self, job):
        return self.folder / "work" / str(job)

    def open_worktree(self, job, commit, conflict_with=None):
        """The job's folder at the commit. With conflict_with, that branch is being merged into it."""
        folder = self.worktree(job)
        if not folder.exists():
            folder.parent.mkdir(exist_ok=True)
            # Clears what is left of one that was deleted by hand
            self.git("worktree", "prune")
            self.git("worktree", "add", "--detach", str(folder), commit)
            if conflict_with:
                self._merge(folder, conflict_with)
        return folder

    def close_worktree(self, job):
        folder = self.worktree(job)
        if folder.exists():
            self.git("worktree", "remove", "--force", "--force", str(folder), check=False)
            shutil.rmtree(folder, ignore_errors=True)
        self.git("worktree", "prune", check=False)

    def show(self, folder, commit):
        """Puts a folder that agents only read at the commit. What Git ignores stays, such as installed packages."""
        self.git("checkout", "--detach", "--force", commit, folder=folder)
        self.git("clean", "-fdq", folder=folder)

    def _commit(self, folder, message):
        # Never leaves this machine, so it needs no signature
        self.git("-c", "commit.gpgsign=false", "commit", "--quiet", "--allow-empty",
                 "-m", message, folder=folder)

    def merging(self, job):
        folder = self.worktree(job)
        return folder.exists() and self.git("rev-parse", "--verify", "--quiet", "MERGE_HEAD", folder=folder, check=False).returncode == 0

    def save(self, job, message):
        """Commits what the job's agent left and returns the commit."""
        folder = self.worktree(job)
        self.git("add", "--all", folder=folder)
        if self.merging(job) or self.git("diff", "--cached", "--quiet", folder=folder, check=False).returncode:
            self._commit(folder, message)
        commit = self.git("rev-parse", "HEAD", folder=folder)
        self.keep(job, commit)
        return commit

    def _merge(self, folder, branch):
        """Merges the branch into the folder. Returns the files that conflict, and then leaves the merge open."""
        done = self.git("-c", "commit.gpgsign=false", "merge", "--no-edit", "--quiet",
                        f"refs/remotes/origin/{branch}", folder=folder, check=False)
        if done.returncode == 0:
            return []
        files = self.git("diff", "--name-only", "--diff-filter=U", folder=folder).splitlines()
        if not files:
            raise Failed((done.stderr or done.stdout).strip()[-1500:])
        return files

    def bring_in(self, job, branch):
        """Brings the branch's newest code into the job's saved work. Returns (commit, conflicting files)."""
        folder = self.worktree(job)
        files = self._merge(folder, branch)
        if files:
            self.git("merge", "--abort", folder=folder)
        commit = self.git("rev-parse", "HEAD", folder=folder)
        self.keep(job, commit)
        return commit, files

    # Looking

    def changed_files(self, commit, branch):
        """What the commit changes on the branch."""
        return self.git("diff", "--name-only", f"refs/remotes/origin/{branch}...{commit}").splitlines()

    def being_changed(self, job, branch):
        """What a running agent has changed so far."""
        folder = self.worktree(job)
        if not folder.exists():
            return []
        base = self.git("merge-base", "HEAD", f"refs/remotes/origin/{branch}", folder=folder, check=False).stdout.strip()
        changed = self.git("diff", "--name-only", base or "HEAD", folder=folder, check=False).stdout.splitlines()
        return changed + self.git("ls-files", "--others", "--exclude-standard", folder=folder, check=False).stdout.splitlines()

    # Merging

    def squash(self, job, commit, branch, message, onto=None):
        """One commit with the work and the branch's newest, as (commit, conflicting files).

        It goes on top of the branch, or of onto, what a pull request has already. None of the commits that
        agents made on the way is in it. The commit is None when the branch has it all, and onto itself when
        that has it all. It is saved, and pushed by push().
        """
        tip = self.tip(branch)
        folder = self.open_worktree(job, tip)
        self.git("checkout", "--detach", "--force", tip, folder=folder)
        # Worked out from the two commits alone, so no hook or leftover file can add to what was reviewed
        done = self.git("merge-tree", "--write-tree", "--name-only", "--no-messages", "HEAD", commit, folder=folder, check=False)
        # The tree, and then the files that conflict. A merge driver of the project's can write lines of its own before them
        lines = done.stdout.split("\n")
        start = max((at for at, line in enumerate(lines) if re.fullmatch("[0-9a-f]{40}|[0-9a-f]{64}", line)), default=None)
        if done.returncode == 0 and start != len(lines) - 2:
            raise Refused("a merge driver of this project writes to Git's own output. It has to write to stderr")
        if start is None or done.returncode not in (0, 1):
            raise Refused((done.stderr or done.stdout).strip()[-1500:])
        if done.returncode:
            files = [line for line in lines[start + 1:] if line]
            if not files:
                raise Refused(f"Git can't tell where this ticket's changes belong, since folders were moved on {branch}")
            return None, files
        tree = lines[start]
        if onto:
            behind = not self.contains(onto, tip)
            if not behind and tree == self.git("rev-parse", f"{onto}^{{tree}}"):
                return onto, []
            self.git("checkout", "--detach", "--force", onto, folder=folder)
            if behind:
                # Only says that the branch's newest is in it. The files come from the tree
                self.git("merge", "--no-commit", "--no-ff", "--strategy=ours", tip, folder=folder)
        elif tree == self.git("rev-parse", "HEAD^{tree}", folder=folder):
            return None, []
        self.git("read-tree", "--reset", "-u", tree, folder=folder)
        # With the owner's own settings, since this one is published: signed if they sign
        try:
            self.git("commit", "--quiet", "--allow-empty", "-m", message, folder=folder, hooks=True)
        except Failed as error:
            raise Refused(f"the commit wasn't made: {error}") from None
        if self.git("rev-parse", "HEAD^{tree}", folder=folder) != tree:
            raise Refused("a Git hook changed the code after the review. Have the ticket's agent run what that hook runs")
        # What a hook left beside the commit would be tested, and never go live
        self.git("reset", "--hard", "--quiet", folder=folder)
        self.git("clean", "-ffdxq", folder=folder)
        made = self.git("rev-parse", "HEAD", folder=folder)
        self.keep(job, made)
        return made, []

    def brought_in(self, commit, since):
        """The commits of the branch that squash() merged on top of since."""
        merges = self.git("rev-list", "--first-parent", "--min-parents=2", "--parents", f"{since}..{commit}").splitlines()
        return [line.split()[2] for line in merges]

    def push(self, commit, branch, *options):
        """Whether the branch took the commit. False when it had moved, which is no failure.

        Refused means that the host said no. Anything else leaves open whether the push arrived, so
        the caller looks again later.
        """
        done = self.git("push", *options, "origin", f"{commit}:refs/heads/{branch}", check=False, hooks=True)
        if done.returncode == 0:
            return True
        words = (done.stderr or done.stdout).strip()
        if "[rejected]" in words:
            return False
        if "[remote rejected]" in words:
            raise Refused(words[-1500:])
        raise Failed(words[-1500:])

    def there(self, branch):
        """The commit the host has on the branch now, or nothing."""
        return self.git("ls-remote", "origin", f"refs/heads/{branch}").partition("\t")[0]

    def push_ticket_branch(self, commit, branch, there):
        """A pull request's own branch. False when someone else pushed to it meanwhile, and then it stays as it is."""
        return self.push(commit, branch, f"--force-with-lease=refs/heads/{branch}:{there}")

    def drop_ticket_branch(self, branch, ours):
        """Deletes a pull request's branch, unless someone else pushed to it. False when the host won't."""
        there = self.there(branch)
        return there not in ours or self.git("push", f"--force-with-lease=refs/heads/{branch}:{there}", "origin",
                                             f":refs/heads/{branch}", check=False, hooks=True).returncode == 0

    def keep(self, job, commit):
        self.git("update-ref", f"{SAVED}/{job}", commit)

    def kept(self, job):
        return self.git("rev-parse", "--verify", "--quiet", f"{SAVED}/{job}", check=False).stdout.strip()

    def forget(self, jobs):
        for job in jobs:
            self.close_worktree(job)
            self.git("update-ref", "-d", f"{SAVED}/{job}", check=False)
