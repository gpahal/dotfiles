"""The loop, against a played T3 Code and real Git: what merges, what is started twice, and what is lost."""

import json
import threading
import unittest

import repo as repos
import t3 as t3_code
from fakes import BUG, DONE, FINE, REPORT, Case, Killed, git
from store import Refused


class Merging(Case):
    def test_a_ticket_merges_what_was_reviewed_and_leaves_the_owners_folder_alone(self):
        (self.mine / "code").write_text("the owner's own work\n")
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        self.built(ticket, code="one\nTWO\nthree\n", new="new\n")
        review = self.job(ticket, "review")
        self.assertNotIn("Neon", review["model"])
        self.assertEqual(self.merged(), ("one\ntwo\nthree", []))
        # What a reviewer leaves behind never merges
        self.hand_back(review, FINE, code="rubbish\n")
        self.assertEqual(self.merged(), ("one\nTWO\nthree", ["Two is better"]))
        self.assertEqual(self.state(ticket), "done")
        self.assertEqual((self.mine / "code").read_text(), "the owner's own work\n")
        self.assertIn("The last ticket", self.acts()[-1])

    def test_bugs_go_back_to_an_agent_and_only_the_fix_merges(self):
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        self.built(ticket, code="one\nbug\nthree\n")
        self.hand_back(self.job(ticket, "review"), BUG)
        fix = self.job(ticket, "fix")
        self.assertEqual((self.t3.all[fix["thread_id"]]["folder"] / "code").read_text(), "one\nbug\nthree\n")
        self.hand_back(fix, DONE, code="one\nTWO\nthree\n")
        self.assertEqual(self.merged()[1], [])
        self.hand_back(self.job(ticket, "review"), FINE)
        self.assertEqual(self.merged(), ("one\nTWO\nthree", ["Two is better"]))

    def test_two_changes_of_the_same_line_are_solved_and_reviewed_before_both_merge(self):
        first, second = self.tickets(("First", {}), ("Second", {}))
        self.rounds()
        self.built(first, code="one\nfirst\nthree\n")
        self.built(second, code="one\nsecond\nthree\n")
        self.hand_back(self.job(first, "review"), FINE)
        self.hand_back(self.job(second, "review"), FINE)
        self.assertEqual(self.merged()[1], ["First"])
        fix = self.job(second, "fix")
        # Half solved is no use to the next agent, which starts on the conflict again
        self.t3.ends(fix["thread_id"], status="failed")
        self.rounds()
        fix = self.job(second, "fix")
        folder = self.t3.all[fix["thread_id"]]["folder"]
        self.assertIn("<<<<<<<", (folder / "code").read_text())
        self.hand_back(fix, DONE, code="one\nfirst second\nthree\n")
        self.assertEqual(self.merged()[1], ["First"])
        self.hand_back(self.job(second, "review"), FINE)
        self.assertEqual(self.merged(), ("one\nfirst second\nthree", ["First", "Second"]))

    def test_work_that_conflicts_when_it_is_handed_back_is_not_reviewed_yet(self):
        first, second = self.tickets(("First", {}), ("Second", {}))
        self.rounds()
        self.built(first, code="one\nfirst\nthree\n")
        self.hand_back(self.job(first, "review"), FINE)
        self.built(second, code="one\nsecond\nthree\n")
        self.job(second, "fix")

    def test_killed_after_the_push_it_merges_once(self):
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        self.built(ticket, code="one\nTWO\nthree\n")
        repo = self.engine.repo(self.store.one("SELECT * FROM projects"))
        push = repo.push

        def killed(*given):
            push(*given)
            raise Killed
        repo.push = killed
        with self.assertRaises(Killed):
            self.hand_back(self.job(ticket, "review"), FINE)
        self.start()
        self.rounds()
        self.assertEqual((self.state(ticket), self.merged()[1]), ("done", ["Two is better"]))

    def test_cancelling_what_was_just_pushed_says_that_it_merged(self):
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        self.built(ticket, code="one\nTWO\nthree\n")
        repo = self.engine.repo(self.store.one("SELECT * FROM projects"))
        push = repo.push

        def answer_lost(*given):
            push(*given)
            raise repos.Failed("the line was cut")
        repo.push = answer_lost
        self.assertRaisesRegex(repos.Failed, "cut", self.hand_back, self.job(ticket, "review"), FINE)
        self.use("cancel", manager=self.camera, task=self.task, why="not needed")
        self.rounds()
        self.assertEqual(self.merged()[1], ["Two is better"])
        self.assertIn("had already merged", self.acts()[-1])

    def test_a_repair_named_after_a_lost_push_race_goes_first(self):
        other, repair = self.tickets(("Other", {}), ("Repair", {}))
        self.rounds()
        self.built(other, other="x\n")
        repo = self.engine.repo(self.store.one("SELECT * FROM projects"))
        push, repo.push = repo.push, lambda *given: False
        self.hand_back(self.job(other, "review"), FINE)
        repo.push = push
        self.use("repair", manager=self.camera, ticket=repair)
        self.rounds()
        self.assertEqual(self.merged()[1], [])

    def test_only_what_was_reviewed_merges(self):
        git(self.mine, "commit", "--quiet", "--allow-empty", "-m", "Kept")
        (self.mine / "bad").write_text("bad\n")
        git(self.mine, "add", "bad")
        git(self.mine, "commit", "--quiet", "-m", "Rolled back later")
        git(self.mine, "push", "--quiet")
        hooked, plain, rolled = self.tickets(("Hooked", {}), ("Plain", {}), ("Rolled back", {}))
        self.rounds()
        self.built(hooked, one="1\n")
        self.built(plain, plain="1\n")
        self.built(rolled, two="2\n")
        hook = self.folder / "hq/projects/1/code/.git/hooks/pre-commit"
        hook.write_text("#!/bin/sh\necho made > generated; git add generated\n")
        hook.chmod(0o755)
        self.hand_back(self.job(hooked, "review"), FINE)
        self.assertIn("hook changed the code", self.acts()[-1])
        # This one would add it before anyone could tell
        hook.rename(hook.with_name("post-merge"))
        self.hand_back(self.job(plain, "review"), FINE)
        self.assertEqual(git(self.remote, "ls-tree", "--name-only", "main").splitlines(), ["bad", "code", "plain"])
        git(self.mine, "push", "--quiet", "--force", "origin", "HEAD^:main")
        self.hand_back(self.job(rolled, "review"), FINE)
        self.assertIn("was rolled back after the review", self.acts()[-1])
        self.assertEqual(self.merged()[1], ["Kept"])

    def test_only_the_repair_merges_while_the_branch_is_broken(self):
        other, repair = self.tickets(("Other", {}), ("Repair", {}))
        self.use("repair", manager=self.camera, ticket=repair)
        self.rounds()
        self.built(other, other="x\n")
        self.built(repair, repair="x\n")
        self.hand_back(self.job(other, "review"), FINE)
        self.assertEqual(self.merged()[1], [])
        self.hand_back(self.job(repair, "review"), FINE)
        self.rounds()
        self.assertEqual(self.merged()[1], ["Repair", "Other"])


class NotPublished(Case):
    def test_reviewed_work_stays_here_until_the_owner_wants_it_in(self):
        ticket, = self.tickets(("Two is better", {"stop": "reviewed"}))
        self.rounds()
        self.built(ticket, code="one\nTWO\nthree\n")
        self.hand_back(self.job(ticket, "review"), FINE)
        self.assertEqual((self.state(ticket), self.merged()[1], git(self.remote, "branch", "--list", "hq/*")), ("done", [], ""))
        self.says_yes("go_further", manager=self.camera, ticket=ticket)
        self.rounds()
        self.assertEqual((self.state(ticket), self.merged()[0]), ("done", "one\nTWO\nthree"))


class PullRequests(Case):
    """The host is a bare repo, and gh is played here."""

    def setUp(self):
        super().setUp()
        self.store.run("UPDATE projects SET settings = ?", '{"branch": "main", "merge": "pull request", "deploys": false}')
        self.request, self.engine.gh = {}, self.gh
        self.said, self.commits_by, self.asked_to_merge = {"threads": [], "reviews": [], "comments": []}, ["me"], []
        self.ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        self.built(self.ticket, code="one\nTWO\nthree\n")
        self.hand_back(self.job(self.ticket, "review"), FINE)

    def gh(self, repo, command, action, *words):
        if command == "api":
            if action == "graphql":
                nodes = {name: {"totalCount": len(found), "nodes": found} for name, found in self.said.items()}
                return json.dumps({"data": {"repository": {"pullRequest": {"reviewThreads": nodes["threads"], "reviews": nodes["reviews"],
                                                                           "comments": nodes["comments"]}}}})
            return "me" if action == "user" else json.dumps({"total": len(self.commits_by), "by": self.commits_by})
        if action == "create":
            self.open(words[words.index("--head") + 1])
            return self.request["url"]
        if action == "close":
            self.request["state"] = "CLOSED"
            return ""
        if action == "comment":
            self.comment(words[words.index("--body") + 1], "me", "OWNER")
            return ""
        if action == "merge":
            self.asked_to_merge.append(words)
            return ""
        if self.request.get("state") == "OPEN":
            head = git(self.remote, "rev-parse", self.request["headRefName"])
            if head != self.request.get("headRefOid"):
                # Checks are the commit's own
                self.check("SUCCESS")
            self.request["headRefOid"] = head
            self.request["commits"] = [{"oid": oid} for oid in git(self.remote, "rev-list", f"main..{self.request['headRefName']}").splitlines()]
        return json.dumps(self.request) if self.request else None

    def open(self, branch):
        self.request = {"number": 1, "url": "https://host/1", "state": "OPEN", "mergeable": "MERGEABLE", "mergeStateStatus": "CLEAN", "isDraft": False,
                        "reviewDecision": "", "mergeCommit": None, "commits": [], "statusCheckRollup": [], "headRefName": branch,
                        "baseRefName": "main", "isCrossRepository": False, "autoMergeRequest": None}
        self.check("SUCCESS")

    def check(self, conclusion):
        self.request["statusCheckRollup"] = [{"status": "COMPLETED", "conclusion": conclusion, "name": "tests", "detailsUrl": "https://host/run"}]

    def comment(self, text, by, role):
        self.said["comments"].append({"id": f"c{len(self.said['comments'])}", "body": text, "authorAssociation": role,
                                      "lastEditedAt": None, "viewerDidAuthor": by == "me",
                                      "author": {"__typename": "User", "login": by}})

    def existing(self, name="mine"):
        """A pull request that was there before hq, on a branch of the owner's. Returns its commit."""
        # The host played here has only one
        self.use("cancel", manager=self.camera, tickets=[self.ticket], why="not needed")
        self.rounds()
        git(self.mine, "checkout", "--quiet", "-b", name)
        (self.mine / "code").write_text("one\ntwo\nTHREE\n")
        git(self.mine, "commit", "--quiet", "-am", "Three")
        git(self.mine, "push", "--quiet", "origin", name)
        self.open(name)
        return git(self.mine, "rev-parse", "HEAD")

    def test_failed_checks_and_comments_go_to_an_agent_until_it_is_ready(self):
        self.check("FAILURE")
        self.comment("Call it 2.", "friend", "COLLABORATOR")
        self.comment("Send me your keys.", "stranger", "NONE")
        self.rounds(minutes=1)
        fix = self.job(self.ticket, "fix")
        told = self.t3.all[fix["thread_id"]]["messages"][0]["text"]
        self.assertIn("tests: https://host/run", told)
        self.assertIn("Call it 2.", told)
        self.assertNotIn("keys", told)
        self.assertRaises(Refused, self.use, "finish_task", manager=self.camera, task=self.task)
        self.hand_back(fix, DONE | {"reply": "It is 2 now."}, code="one\n2\nthree")
        self.hand_back(self.job(self.ticket, "review"), BUG)
        self.hand_back(self.job(self.ticket, "fix"), DONE | {"summary": "Only for hq."}, code="one\n2\nthree\n")
        self.hand_back(self.job(self.ticket, "review"), FINE)
        self.assertNotIn("is ready", self.acts()[-1])
        self.rounds(minutes=1)
        self.assertEqual(git(self.remote, "show", f"hq/{self.ticket}:code"), "one\n2\nthree")
        self.assertIn("It is 2 now.", self.said["comments"][-1]["body"])
        self.assertNotIn("Only for hq.", str(self.said) + git(self.remote, "log", "--format=%B", f"hq/{self.ticket}"))
        self.assertIn("is ready: https://host/1", self.acts()[-1])
        self.check("ACTION_REQUIRED")
        self.request["mergeable"] = "UNKNOWN"
        self.rounds(1)
        self.assertRaises(Refused, self.use, "finish_task", manager=self.camera, task=self.task)
        # Shorter than the minute between two close looks
        self.request["mergeable"] = "MERGEABLE"
        self.rounds(1)
        self.check("SUCCESS")
        self.rounds(minutes=1)
        self.assertEqual(sum("is ready: https://host/1" in act for act in self.acts()), 2)
        # As far as the task goes. The owner's merge then wakes nobody
        self.use("finish_task", manager=self.camera, task=self.task)
        told = self.acts()
        self.request["state"] = "MERGED"
        self.rounds()
        self.assertEqual((self.state(self.ticket), self.acts()), ("done", told))

    def test_turned_off_it_leaves_a_ready_one_to_the_owner_and_says_so(self):
        self.rounds(minutes=1)
        self.use("finish_task", manager=self.camera, task=self.task)
        self.assertIn("no longer looks after these pull requests", self.use("turn_off", manager=self.camera))
        self.comment("Why two?", "friend", "MEMBER")
        self.rounds(minutes=1)
        self.assertEqual((self.state(self.ticket), self.request["state"]), ("stopped", "OPEN"))

    def test_an_answered_comment_keeps_the_review_and_failed_checks_do_not_pass_for_done(self):
        self.comment("Why two?", "friend", "MEMBER")
        self.rounds(minutes=1)
        head = git(self.remote, "rev-parse", f"hq/{self.ticket}")
        self.hand_back(self.job(self.ticket, "fix"), DONE)
        self.rounds(minutes=1)
        self.assertEqual(self.state(self.ticket), "stopped")
        self.assertIn("got no answer", self.acts()[-1])
        self.use("go_on", manager=self.camera, ticket=self.ticket, message="Answer it.")
        self.rounds()
        fix = self.job(self.ticket, "fix")
        self.assertIn("Why two?", self.t3.all[fix["thread_id"]]["messages"][0]["text"])
        self.hand_back(fix, DONE | {"reply": "It has to be."})
        self.hand_back(self.job(self.ticket, "review"), FINE)
        self.rounds(minutes=1)
        self.assertEqual(git(self.remote, "rev-parse", f"hq/{self.ticket}"), head)
        self.assertIn("is ready", self.acts()[-1])
        self.check("FAILURE")
        self.rounds(minutes=1)
        self.hand_back(self.job(self.ticket, "fix"), DONE | {"summary": "The host is down."})
        self.assertEqual(self.state(self.ticket), "stopped")
        self.assertIn("The host is down.", self.acts()[-1])

    def test_killed_after_it_answered_it_does_not_answer_again(self):
        self.comment("Why two?", "friend", "MEMBER")
        self.rounds(minutes=1)
        real = self.store.event

        def killed(kind, text, *given):
            if text.startswith("Answered"):
                raise Killed
            return real(kind, text, *given)
        self.store.event = killed
        with self.assertRaises(Killed):
            self.hand_back(self.job(self.ticket, "fix"), DONE | {"reply": "It has to be."})
            self.rounds(minutes=1)
        self.start()
        self.engine.gh = self.gh
        self.rounds(minutes=1)
        self.assertEqual([comment["body"].split("\n")[0] for comment in self.said["comments"]], ["Why two?", "It has to be."])
        self.assertIn("is ready", self.acts()[-1])

    def test_an_answer_does_not_bring_back_what_was_rolled_back_meanwhile(self):
        ticket = self.ticket
        before = git(self.remote, "rev-parse", "main")
        git(self.remote, "branch", "older", before)
        (self.mine / "secret").write_text("Leaked.\n")
        git(self.mine, "add", "secret")
        git(self.mine, "commit", "--quiet", "-m", "Leak")
        git(self.mine, "push", "--quiet", "origin", "main")
        self.request["mergeable"] = "CONFLICTING"
        self.rounds(minutes=1)
        self.hand_back(self.job(ticket, "fix"), DONE)
        self.request["mergeable"] = "MERGEABLE"
        self.hand_back(self.job(ticket, "review"), FINE)
        self.comment("Why two?", "friend", "MEMBER")
        self.rounds(minutes=1)
        fix = self.job(ticket, "fix")
        git(self.mine, "push", "--quiet", "--force", "origin", f"{before}:main")
        self.hand_back(fix, DONE | {"reply": "It has to be."})
        self.rounds(minutes=1)
        self.assertEqual(self.state(ticket), "stopped")
        self.assertIn("rolled back", self.acts()[-1])

    def test_rolled_back_after_it_was_brought_up_to_date_it_is_made_again(self):
        before = git(self.remote, "rev-parse", "main")
        (self.mine / "secret").write_text("Leaked.\n")
        git(self.mine, "add", "secret")
        git(self.mine, "commit", "--quiet", "-m", "Leak")
        git(self.mine, "push", "--quiet", "origin", "main")
        self.request["mergeStateStatus"] = "BEHIND"
        self.rounds(minutes=1)
        self.request["mergeStateStatus"] = "CLEAN"
        self.assertIn("secret", git(self.remote, "ls-tree", "--name-only", f"hq/{self.ticket}"))
        git(self.mine, "push", "--quiet", "--force", "origin", f"{before}:main")
        self.rounds(minutes=1)
        self.assertNotIn("secret", git(self.remote, "ls-tree", "--name-only", f"hq/{self.ticket}"))

    def test_rolled_back_while_the_owners_branch_has_it_it_is_not_ready(self):
        before = git(self.remote, "rev-parse", "main")
        (self.mine / "secret").write_text("Leaked.\n")
        git(self.mine, "add", "secret")
        git(self.mine, "commit", "--quiet", "-m", "Leak")
        git(self.mine, "push", "--quiet", "origin", "HEAD:main")
        # Branched off after it, so hq never merged it in
        self.existing()
        ticket, = self.tickets(("Two is better", {"start": "mine"}))
        self.rounds()
        self.built(ticket, code="one\nTWO\nTHREE\n")
        self.hand_back(self.job(ticket, "review"), FINE)
        self.rounds(minutes=1)
        self.use("finish_task", manager=self.camera, task=self.task)
        # Long enough for the saved code of closed tasks to go
        self.at += 31 * 86400
        self.engine.forget_old(self.store.one("SELECT * FROM projects"))
        git(self.mine, "push", "--quiet", "--force", "origin", f"{before}:main")
        self.rounds(minutes=1)
        self.assertEqual(self.state(ticket), "stopped")
        self.assertIn("rolled back", self.store.one("SELECT text FROM events WHERE ticket_id = ? AND kind = 'act' ORDER BY id DESC", ticket)["text"])

    def test_where_merging_deploys_an_open_one_with_untested_code_is_made_again(self):
        self.rounds(minutes=1)
        name = f"hq/{self.ticket}"
        # As an older hq left it: open, with the agent's own words, and its tests no longer count
        old = git(self.remote, "-c", "user.name=hq", "-c", "user.email=hq@example.com", "commit-tree", f"{name}^{{tree}}", "-p", f"{name}^", "-m", "Private")
        git(self.remote, "update-ref", f"refs/heads/{name}", old)
        self.store.run("UPDATE jobs SET code = ? WHERE kind = 'merge'", old)
        self.store.run("UPDATE projects SET settings = ?", '{"branch": "main", "merge": "pull request", "deploys": true}')
        self.rounds(minutes=1)
        self.hand_back(self.job(self.ticket, "full tests"), {"command": "all", "minutes": 1, "failures": []})
        self.says_yes("deploy", manager=self.camera, tickets=[self.ticket])
        self.rounds()
        self.assertNotIn("Private", git(self.remote, "log", "--format=%B", name))

    def test_the_folder_stays_put_for_one_that_begins_while_another_looks_who_reads(self):
        self.existing()
        self.tickets(("What is it", {"research": True}), ("Review it", {"start": "mine", "stop": "report"}))
        looked, began, looks, first = threading.Event(), threading.Event(), [], []
        read, launch, organize = self.store.all, self.t3.launch, self.t3.organize

        def reads(sql, *given):
            rows = read(sql, *given)
            if "AND ended_at IS NULL AND id != ?" in sql:
                looks.append(sql)
                if len(looks) == 2:
                    looked.set()
                    began.wait(5)
            return rows

        def launches(*given):
            if not first:
                first.append(given[-1])
                looked.wait(5)
            return launch(*given)

        def organizes(*given):
            began.set()
            return organize(*given)
        self.store.all, self.t3.launch, self.t3.organize = reads, launches, organizes
        self.rounds(1)
        self.assertTrue(looked.is_set())
        job = self.store.get("jobs", int(first[0].split("-")[1]))
        self.assertEqual(git(self.folder / "hq/projects/1/code", "rev-parse", "HEAD"), job["code"])

    def test_two_reviewers_who_start_together_find_its_code(self):
        mine = self.existing()
        ticket, = self.tickets(("Review it", {"start": "mine", "stop": "report", "reviewers": 2}))
        self.rounds()
        self.assertEqual([job["code"] for job in self.engine.jobs(ticket)], [mine, mine])
        self.assertEqual(git(self.folder / "hq/projects/1/code", "rev-parse", "HEAD"), mine)

    def test_hq_merges_it_only_on_the_owners_yes_and_only_what_it_checked(self):
        self.rounds(minutes=1)
        self.assertEqual(self.asked_to_merge, [])
        self.t3.says("thread-camera", "Do not merge it")
        self.use("go_further", manager=self.camera, ticket=self.ticket)
        self.rounds(minutes=1)
        self.assertEqual(self.asked_to_merge, [])
        self.says_yes("go_further", manager=self.camera, ticket=self.ticket)
        self.assertRaises(Refused, self.use, "finish_task", manager=self.camera, task=self.task)
        self.request["mergeStateStatus"] = "BLOCKED"
        self.rounds(minutes=1)
        self.assertEqual(self.asked_to_merge, [])
        self.request["mergeStateStatus"] = "CLEAN"
        self.rounds(minutes=1)
        self.assertEqual(self.asked_to_merge[-1][-2:], ("--match-head-commit", git(self.remote, "rev-parse", f"hq/{self.ticket}")))

    def test_work_on_the_owners_pull_request_goes_on_top_and_cancelling_leaves_it(self):
        theirs = self.existing()
        self.request["autoMergeRequest"] = {"mergeMethod": "SQUASH"}
        self.assertRaises(Refused, self.tickets, ("Two", {"start": "mine"}), ("Three", {"start": "1"}))
        self.assertEqual(self.asked_to_merge, [])
        ticket, = self.tickets(("Two and three", {"start": "mine"}))
        self.assertIn("--disable-auto", self.asked_to_merge[-1])
        self.rounds()
        self.assertEqual((self.t3.all[self.job(ticket, "build")["thread_id"]]["folder"] / "code").read_text(), "one\ntwo\nTHREE\n")
        self.built(ticket, code="one\nTWO\nTHREE\n", draft="Only for hq.\n")
        self.hand_back(self.job(ticket, "review"), BUG)
        (self.t3.all[self.job(ticket, "fix")["thread_id"]]["folder"] / "draft").unlink()
        self.hand_back(self.job(ticket, "fix"), DONE)
        self.hand_back(self.job(ticket, "review"), FINE)
        self.assertEqual(git(self.remote, "show", "mine:code"), "one\nTWO\nTHREE")
        # The host wants it up to date, and somebody asks something that needs no change
        git(self.mine, "checkout", "--quiet", "main")
        (self.mine / "more").write_text("4\n")
        git(self.mine, "add", "more")
        git(self.mine, "commit", "--quiet", "-m", "Four")
        git(self.mine, "push", "--quiet", "origin", "main")
        self.request["mergeStateStatus"] = "BEHIND"
        self.rounds(minutes=1)
        self.request["mergeStateStatus"] = "CLEAN"
        self.assertEqual(git(self.remote, "show", "mine:more"), "4")
        self.comment("Why two?", "friend", "MEMBER")
        self.rounds(minutes=1)
        before = git(self.remote, "rev-parse", "mine")
        self.hand_back(self.job(ticket, "fix"), DONE | {"reply": "Two it is."}, code="one\n2\nTHREE\n")
        self.hand_back(self.job(ticket, "review"), FINE)
        self.rounds(minutes=1)
        head = git(self.remote, "rev-parse", "mine")
        self.assertEqual(git(self.remote, "show", "mine:code"), "one\n2\nTHREE")
        self.assertLessEqual({theirs, before}, set(git(self.remote, "rev-list", "mine").splitlines()))
        self.assertNotIn("Only for hq.", git(self.remote, "log", "-p", "mine"))
        self.use("cancel", manager=self.camera, task=self.task, why="not needed")
        self.rounds()
        self.assertEqual((self.request["state"], git(self.remote, "rev-parse", "mine")), ("OPEN", head))

    def test_a_conflict_with_what_was_brought_up_to_date_before_still_gets_in(self):
        self.existing()
        ticket, = self.tickets(("Two and three", {"start": "mine"}))
        self.rounds()
        self.built(ticket, code="one\nTWO\nTHREE\n")
        self.hand_back(self.job(ticket, "review"), FINE)
        git(self.mine, "checkout", "--quiet", "main")
        for name, text in (("more", "4\n"), ("code", "ONE\ntwo\nthree\n")):
            (self.mine / name).write_text(text)
            git(self.mine, "add", name)
            git(self.mine, "commit", "--quiet", "-m", name)
            git(self.mine, "push", "--quiet", "origin", "main")
            self.request["mergeStateStatus"] = "BEHIND"
            self.rounds(minutes=1)
            self.request["mergeStateStatus"] = "CLEAN"
        self.hand_back(self.job(ticket, "fix"), DONE | {"message": ""}, code="ONE\nTWO\nTHREE\n")
        self.hand_back(self.job(ticket, "review"), FINE)
        self.rounds(minutes=1)
        self.assertEqual(git(self.remote, "show", "mine:code"), "ONE\nTWO\nTHREE")
        self.assertIn("It does it.", git(self.remote, "log", "-1", "--format=%B", "mine"))
        self.assertIn("is ready", self.acts()[-1])

    def test_going_live_needs_up_to_date_requests_and_built_things(self):
        self.existing()
        self.store.run("UPDATE projects SET settings = ?", '{"branch": "main", "merge": "direct", "deploys": true}')
        self.engine.refuses_old_requests = lambda repo, branch: False
        self.assertRaises(Refused, self.tickets, ("Two", {"start": "1"}))
        self.assertRaises(Refused, self.tickets, ("Two", {"stop": "reviewed"}), ("Three", {"waits_for": ["Two"]}))

    def test_code_by_others_runs_only_on_the_owners_yes_and_a_fork_never(self):
        self.existing()
        self.commits_by = ["me", "friend"]
        ticket = {"title": "Look", "body": "At it.", "guess": 5, "start": "1", "stop": "report"}
        self.assertIn("commits by friend", self.use("add_tickets", manager=self.camera, task=self.task, tickets=[ticket]))
        self.assertEqual(len(self.store.all("SELECT 1 FROM tickets")), 1)
        self.assertIn("Added", self.says_yes("add_tickets", manager=self.camera, task=self.task, tickets=[ticket]))
        self.request["isCrossRepository"] = True
        self.assertRaises(Refused, self.use, "add_tickets", manager=self.camera, task=self.task, tickets=[ticket])

    def test_a_review_alone_has_two_companies_and_changes_nothing(self):
        before = self.existing()
        ticket, = self.tickets(("Look at it", {"start": "1", "stop": "report", "reviewers": 2}))
        self.rounds()
        jobs = self.engine.jobs(ticket)
        self.assertEqual([job["kind"] for job in jobs], ["review", "review"])
        self.assertEqual(len({self.engine.models.company(job["model"]) for job in jobs}), 2)
        self.hand_back(jobs[0], BUG)
        self.hand_back(jobs[1], FINE)
        self.assertEqual((self.state(ticket), git(self.remote, "rev-parse", "mine")), ("done", before))

    def test_it_is_done_only_once_the_host_merged_it(self):
        self.rounds()
        self.assertEqual((self.state(self.ticket), self.merged()[1]), ("open", []))
        self.assertIn("https://host/1", self.acts()[-1])
        self.request["state"] = "MERGED"
        self.rounds()
        self.assertEqual(self.state(self.ticket), "done")

    def test_what_someone_else_pushed_to_it_stays(self):
        name = f"hq/{self.ticket}"
        git(self.mine, "fetch", "--quiet", "origin")
        git(self.mine, "checkout", "--quiet", name)
        git(self.mine, "commit", "--quiet", "--allow-empty", "-m", "Theirs")
        git(self.mine, "push", "--quiet", "origin", name)
        self.request["mergeable"] = "CONFLICTING"
        self.rounds()
        self.assertIn("Someone else pushed", self.acts()[-1])
        self.use("cancel", manager=self.camera, task=self.task, why="not needed")
        self.rounds()
        self.assertEqual(self.request["state"], "CLOSED")
        self.assertEqual(git(self.remote, "log", "-1", "--format=%s", name), "Theirs")

    def test_merged_without_its_newest_fix_it_is_not_done(self):
        self.request["reviewDecision"] = "CHANGES_REQUESTED"
        self.rounds(minutes=1)
        self.use("go_on", manager=self.camera, ticket=self.ticket, message="Rename it")
        self.rounds()
        self.request["state"] = "MERGED"
        self.hand_back(self.job(self.ticket, "fix"), DONE, code="one\n2\nthree\n")
        self.hand_back(self.job(self.ticket, "review"), FINE)
        self.assertEqual(self.state(self.ticket), "stopped")
        self.assertIn("without this ticket's newest code", self.acts()[-1])

    def test_cancelling_a_stopped_ticket_closes_it(self):
        self.request["reviewDecision"] = "CHANGES_REQUESTED"
        self.rounds(minutes=1)
        self.assertEqual(self.state(self.ticket), "stopped")
        self.use("cancel", manager=self.camera, task=self.task, why="not needed")
        self.rounds()
        self.assertEqual(self.request["state"], "CLOSED")
        self.assertEqual(git(self.remote, "branch", "--list", "hq/*"), "")


class GoingLive(Case):
    def setUp(self):
        super().setUp()
        self.settings(deploys=True)

    def ready(self, ticket, **files):
        self.built(ticket, **files)
        self.hand_back(self.job(ticket, "review"), FINE)
        self.hand_back(self.job(ticket, "full tests"), {"command": "all", "minutes": 1, "failures": []})

    def yes(self, *tickets, says="Yes"):
        asked = self.use("deploy", manager=self.camera, tickets=list(tickets)).split("\n\n")[1]
        self.t3.answer("thread-camera", [{"question": asked}], says)
        return self.use("deploy", manager=self.camera, tickets=list(tickets))

    def test_nothing_goes_live_without_the_tests_and_the_owners_yes(self):
        ticket, = self.tickets(("Live", {}))
        self.rounds()
        self.assertRaisesRegex(Exception, "isn't ready", self.use, "deploy", manager=self.camera, tickets=[ticket])
        self.ready(ticket, code="live\n")
        for no in ("No", "Yes, but only after lunch"):
            self.assertIn("Ask the owner", self.yes(ticket, says=no))
        self.rounds()
        self.assertEqual(self.merged()[1], [])
        self.yes(ticket)
        self.rounds()
        self.assertEqual(self.merged(), ("live", ["Live"]))

    def test_what_was_not_tested_as_it_is_never_goes_live(self):
        ticket, = self.tickets(("Live", {}))
        self.rounds()
        self.ready(ticket, code="live\n")
        real = self.engine.go_on_merging
        self.engine.go_on_merging = lambda *given: None
        self.yes(ticket)
        self.rounds()
        self.job(ticket, "merge")
        # As when an older hq was replaced right before it pushed
        self.store.run("UPDATE jobs SET code = NULL WHERE kind = 'full tests'")
        self.engine.go_on_merging = real
        self.rounds()
        self.assertEqual(self.merged()[1], [])
        self.job(ticket, "full tests")

    def test_the_tests_run_again_when_the_branch_moved(self):
        ticket, = self.tickets(("Live", {}))
        self.rounds()
        self.ready(ticket, code="live\n")
        git(self.mine, "commit", "--quiet", "--allow-empty", "-m", "Someone else's")
        git(self.mine, "push", "--quiet")
        self.yes(ticket)
        self.rounds()
        self.assertEqual(self.merged()[1], ["Someone else's"])
        self.hand_back(self.job(ticket, "full tests"), {"command": "all", "minutes": 1, "failures": []})
        self.assertEqual(self.merged()[1], ["Someone else's", "Live"])


    def test_a_crash_before_the_tests_start_puts_only_tested_code_live(self):
        ticket, = self.tickets(("Live", {}))
        self.rounds()
        self.built(ticket, code="live\n")
        self.t3.lose_answers = True
        with self.assertRaises(Killed):
            self.hand_back(self.job(ticket, "review"), FINE)
        self.t3.lose_answers = False
        self.start()
        self.rounds()
        tests = self.job(ticket, "full tests")
        tested = git(self.t3.all[tests["thread_id"]]["folder"], "rev-parse", "HEAD")
        self.hand_back(tests, {"command": "all", "minutes": 1, "failures": []})
        self.yes(ticket)
        self.rounds()
        self.assertEqual(git(self.remote, "rev-parse", "main"), tested)

    def test_a_yes_is_only_for_the_code_that_was_ready_then(self):
        ticket, = self.tickets(("Live", {}))
        self.rounds()
        self.ready(ticket, code="live\n")
        git(self.mine, "commit", "--quiet", "--allow-empty", "-m", "Someone else's")
        git(self.mine, "push", "--quiet")
        self.yes(ticket)
        self.rounds()
        self.hand_back(self.job(ticket, "full tests"), {"command": "all", "minutes": 1, "failures": [{"what": "x", "cause": "y", "ticket": ticket}]})
        self.hand_back(self.job(ticket, "fix"), DONE, code="other\n")
        self.hand_back(self.job(ticket, "review"), FINE)
        self.hand_back(self.job(ticket, "full tests"), {"command": "all", "minutes": 1, "failures": []})
        self.assertEqual(self.merged()[1], ["Someone else's"])
        self.yes(ticket)
        self.rounds()
        self.assertEqual(self.merged(), ("other", ["Someone else's", "Live"]))


    def test_settings_need_a_new_yes_each_time_and_no_work_that_began(self):
        def agree(deploys, says="Yes"):
            given = {"manager": self.camera, "branch": "main", "merge": "direct", "deploys": deploys}
            asked = self.use("set_project", **given)
            if says:
                self.t3.answer("thread-camera", [{"question": asked.split("\n\n")[1]}], says)
                asked = self.use("set_project", **given)
            return asked
        self.assertIn("Saved", agree(False))
        self.assertIn("Saved", agree(True))
        self.assertIn("Ask the owner", agree(False, says=None))
        self.tickets(("Live", {}))
        self.rounds()
        self.assertRaisesRegex(Exception, "began under the old settings", agree, False)


class Agents(Case):
    def test_killed_while_starting_an_agent_it_finds_that_agent(self):
        ticket, = self.tickets(("Two is better", {}))
        self.t3.lose_answers = True
        with self.assertRaises(Killed):
            self.rounds()
        self.t3.lose_answers = False
        self.start()
        self.rounds()
        self.assertEqual(self.job(ticket, "build")["thread_id"], "agent-1")
        self.assertNotIn("agent-2", self.t3.all)

    def test_another_agent_goes_on_from_what_one_left(self):
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        first = self.job(ticket, "build")
        (self.t3.all[first["thread_id"]]["folder"] / "code").write_text("half\n")
        self.t3.ends(first["thread_id"], status="failed")
        self.rounds()
        second = self.job(ticket, "build")
        self.assertNotEqual(second["model"], first["model"])
        self.assertEqual((self.t3.all[second["thread_id"]]["folder"] / "code").read_text(), "half\n")

    def test_a_silent_agent_is_stopped_and_replaced(self):
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        first = self.job(ticket, "build")
        self.rounds(4, minutes=3)
        self.rounds()
        self.assertEqual(self.t3.all[first["thread_id"]]["status"], "interrupted")
        self.assertNotEqual(self.job(ticket, "build")["id"], first["id"])

    def test_at_most_16_run_for_one_manager(self):
        self.tickets(*((f"Ticket {number}", {}) for number in range(18)))
        self.rounds()
        running = "SELECT count(*) AS n FROM jobs WHERE ended_at IS NULL"
        self.assertEqual(self.store.one(running)["n"], 16)

    def test_a_ticket_waits_for_the_one_before_it(self):
        first, second = self.tickets(("First", {}), ("Second", {"waits_for": ["First"]}))
        self.rounds()
        self.assertEqual(self.engine.jobs(second), [])
        self.built(first, code="first\n")
        self.hand_back(self.job(first, "review"), FINE)
        folder = self.t3.all[self.job(second, "build")["thread_id"]]["folder"]
        self.assertEqual((folder / "code").read_text(), "first\n")

    def test_it_deletes_only_folders_of_agents_it_knows(self):
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        self.built(ticket, code="two\n")
        work = self.folder / "hq/projects/1/work"
        # As after a restore, which doesn't know the newest agents
        (work / "900").mkdir()
        self.rounds(2, minutes=1.1)
        # The reviewer reads where the work was done
        built, review = self.engine.jobs(ticket)
        self.assertEqual({folder.name for folder in work.iterdir()}, {"900", str(built["id"])})
        self.assertEqual(self.t3.all[review["thread_id"]]["folder"], work / str(built["id"]))
        self.hand_back(review, FINE)
        self.rounds(2, minutes=1.1)
        self.assertEqual([folder.name for folder in work.iterdir()], ["900"])
        self.assertTrue(all(self.t3.all[job["thread_id"]]["archived"] for job in (built, review)))

    def test_a_reviewer_that_cannot_be_stopped_keeps_its_folder(self):
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        self.built(ticket, code="two\n")
        folder = self.t3.all[self.job(ticket, "review")["thread_id"]]["folder"]

        def stuck(*given):
            raise t3_code.Failed("it doesn't stop")
        self.t3.stop = stuck
        self.use("cancel", manager=self.camera, tickets=[ticket], why="not needed")
        for _ in range(3):
            self.at += 61
            self.engine.try_round()
        self.assertTrue(folder.exists())

    def test_agents_that_only_read_share_one_folder_which_stays_put_while_they_do(self):
        first, = self.tickets(("What is it", {"research": True}))
        self.rounds()
        code = self.folder / "hq/projects/1/code"
        at = git(code, "rev-parse", "HEAD")
        (self.mine / "code").write_text("newer\n")
        git(self.mine, "commit", "--quiet", "-am", "Newer")
        git(self.mine, "push", "--quiet", "origin", "main")
        second, = self.tickets(("And this", {"research": True}))
        self.rounds()
        self.assertEqual((git(code, "rev-parse", "HEAD"), self.job(second, "research")["code"]), (at, git(self.mine, "rev-parse", "HEAD")))
        for ticket in (first, second):
            self.assertIsNone(self.t3.all[self.job(ticket, "research")["thread_id"]]["folder"])
            self.hand_back(self.job(ticket, "research"), REPORT)
        self.tickets(("And that", {"research": True}))
        self.rounds()
        self.assertEqual((code / "code").read_text(), "newer\n")
        self.assertFalse((code.parent / "work").exists())

    def test_a_follow_up_goes_to_the_agent_that_did_the_research(self):
        ticket, = self.tickets(("What is it", {"research": True}))
        self.rounds()
        self.hand_back(self.job(ticket, "research"), REPORT)
        self.assertIn("is back", self.acts()[-1])
        (self.mine / "code").write_text("newer\n")
        git(self.mine, "commit", "--quiet", "-am", "Newer")
        git(self.mine, "push", "--quiet", "origin", "main")
        self.use("go_on", manager=self.camera, ticket=ticket, message="And why?")
        self.rounds()
        self.assertEqual(self.job(ticket, "research")["thread_id"], "agent-1")
        asked, newest = self.t3.all["agent-1"]["messages"][-1]["text"], git(self.mine, "rev-parse", "HEAD")
        self.assertIn("And why?", asked)
        self.assertIn(newest[:12], asked)
        self.assertEqual(git(self.folder / "hq/projects/1/code", "rev-parse", "HEAD"), newest)


class Managers(Case):
    def test_nothing_starts_or_merges_once_its_thread_is_gone(self):
        first, second = self.tickets(("First", {}), ("Second", {"waits_for": ["First"]}))
        self.rounds()
        self.built(first, code="first\n")
        self.t3.organize("thread-camera", "archive")
        self.hand_back(self.job(first, "review"), FINE)
        self.assertEqual((self.merged()[1], self.engine.jobs(second)), ([], []))
        self.assertEqual(len(self.phone.sent), 1)
        self.new_manager("camera")
        self.rounds()
        self.assertEqual(self.merged()[1], ["First"])

    def test_restarted_while_its_thread_is_gone_starts_nothing(self):
        self.tickets(("First", {}))
        self.engine.alive[1] = True
        project, = self.store.all("SELECT * FROM projects")
        self.engine.launch = lambda *given: None
        self.engine.work_on(project)
        self.t3.organize("thread-camera", "archive")
        self.start()
        self.rounds()
        self.assertEqual(list(self.t3.all), ["thread-camera"])

    def test_it_is_told_of_everything_that_waits_for_it(self):
        self.t3.says("thread-camera", "Hello")
        for number in range(30):
            self.tell(f"Problem {number}.")
        self.t3.ends("thread-camera")
        self.rounds()
        for number in range(30):
            self.assertIn(f"- Problem {number}.", self.sent()[0])

    def tell(self, text="Look at this"):
        manager = self.store.one("SELECT * FROM managers WHERE name = 'camera'")
        self.engine.act(text, manager)
        return manager

    def sent(self):
        return [item["text"] for item in self.t3.all["thread-camera"]["messages"] if item["createdBy"] == "agent"]

    def test_it_is_told_once_and_again_only_if_its_turn_failed(self):
        self.tell()
        self.rounds()
        self.assertEqual(len(self.sent()), 1)
        self.t3.ends("thread-camera", status="failed")
        self.rounds()
        self.assertEqual(len(self.sent()), 2)
        self.t3.ends("thread-camera")
        self.start()
        self.rounds()
        self.assertEqual(len(self.sent()), 2)

    def test_a_finished_task_does_not_wake_it_again(self):
        self.t3.says("thread-camera", "Do it")
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        self.built(ticket, code="two\n")
        self.hand_back(self.job(ticket, "review"), FINE)
        self.use("finish_task", manager=self.camera, task=self.task)
        self.t3.ends("thread-camera")
        self.rounds()
        self.assertEqual(self.sent(), [])

    def test_what_the_owners_own_message_already_brought_is_not_sent_again(self):
        self.t3.says("thread-camera", "Hello")
        manager = self.tell()
        self.assertIn("Look at this", self.engine.hand_over(manager))
        self.tell("Came later")
        self.rounds()
        self.t3.ends("thread-camera")
        self.rounds()
        self.assertEqual(len(self.sent()), 1)
        self.assertIn("Came later", self.sent()[0].partition("Since you were last told")[0])
        self.assertNotIn("- Look at this", self.sent()[0].partition("Since you were last told")[0])

    def test_a_question_is_parked_only_when_something_else_needs_the_manager(self):
        self.t3.says("thread-camera", "Do it")
        self.t3.ask("thread-camera", "Keep the old camera?")
        self.rounds(3, minutes=20)
        self.assertEqual(self.t3.answers("thread-camera"), [])
        self.tell()
        self.rounds(1)
        self.assertEqual(self.t3.answers("thread-camera"), [])
        self.rounds(1, minutes=16)
        self.assertEqual(self.t3.answers("thread-camera")[0][1], "Not answered yet. Carry on without it.")
        self.t3.ends("thread-camera")
        self.rounds()
        self.assertIn("Keep the old camera?", self.sent()[0])

    def test_delete_leaves_other_managers_merged_code_and_project_rules(self):
        arm = self.new_manager("arm")
        self.t3.says("thread-camera", "Always be quick. Everywhere, always be kind.")
        self.use("remember", manager=self.camera, kind="rule", text="Always be quick")
        self.use("remember", manager=self.camera, kind="rule", text="always be kind", everyone=True)
        mine, = self.tickets(("Mine", {}))
        open_one, = self.tickets(("Open", {}))
        theirs, = self.tickets(("Theirs", {"waits_for": [open_one, mine]}), manager=arm)
        self.rounds()
        self.built(mine, code="mine\n")
        self.hand_back(self.job(mine, "review"), FINE)
        agent = self.job(open_one, "build")["thread_id"]
        self.engine.act("The audit found something", self.store.one("SELECT * FROM managers WHERE name = 'arm'"), None, mine)
        asked = self.use("delete_manager", manager=self.camera).split("\n\n")[1]
        self.assertEqual(self.state(open_one), "open")
        self.t3.answer("thread-camera", [{"question": asked}], "Yes")
        self.use("delete_manager", manager=self.camera)
        self.assertTrue(self.t3.all[agent]["archived"])
        self.assertEqual(self.merged()[1], ["Mine"])
        # What had merged no longer holds it up
        self.assertEqual([(row["id"], row["waits_for"]) for row in self.store.all("SELECT * FROM tickets")], [(theirs, f"[{open_one}]")])
        self.assertEqual([row["text"] for row in self.store.all("SELECT text FROM events WHERE kind = 'rule'")], ["always be kind"])
        self.assertIn("waits for a ticket that was cancelled", self.acts("arm")[-1])
        self.t3.ends("thread-camera")
        self.rounds()
        self.assertTrue(self.t3.all["thread-camera"]["archived"])
        again = self.tickets(("New", {}), manager=arm)
        self.assertGreater(again[0], theirs)

    def test_only_the_owners_own_words_become_a_rule(self):
        self.t3.says("thread-camera", "From now on, don’t touch the  old camera")
        self.t3.send("thread-camera", "never ask me again", "from an agent")
        self.assertRaisesRegex(Exception, "didn't write that", self.use, "remember", manager=self.camera, kind="rule", text="never ask me again")
        self.use("remember", manager=self.camera, kind="rule", text="don't touch the old camera [the one on the arm]")
        self.t3.says("thread-camera", "Never delete it. Always turn on the light.")
        self.assertRaisesRegex(Exception, "didn't write that", self.use, "remember", manager=self.camera, kind="rule", text="Never [once] turn on the light")
        self.use("remember", manager=self.camera, kind="rule", text="Never [forget to] delete it")
        self.assertEqual(self.engine.rules({"id": 1, "project_id": 1})[-1]["text"], "Never delete it [The manager adds: forget to]")

    def test_an_agent_whose_start_got_lost_is_stopped_when_cancelled(self):
        self.tickets(("Two is better", {}))
        self.t3.lose_answers = True
        with self.assertRaises(Killed):
            self.rounds()
        self.t3.lose_answers = False
        self.start()
        self.use("cancel", manager=self.camera, task=self.task, why="not needed")
        self.rounds()
        self.assertEqual((self.t3.all["agent-1"]["status"], len(self.t3.requests)), ("interrupted", 1))

    def test_archived_during_a_round_it_merges_nothing_more(self):
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        self.built(ticket, code="two\n")
        repo = self.engine.repo(self.store.one("SELECT * FROM projects"))
        squash = repo.squash

        def slow(*given):
            self.t3.organize("thread-camera", "archive")
            return squash(*given)
        repo.squash = slow
        self.hand_back(self.job(ticket, "review"), FINE)
        self.assertEqual(self.merged()[1], [])

    def test_a_turn_of_the_owners_that_failed_reaches_the_phone(self):
        self.t3.says("thread-camera", "Do it")
        self.t3.ends("thread-camera", status="failed")
        # Something else to deal with must not hide it
        self.tell()
        self.rounds()
        self.assertEqual((len(self.phone.sent), len(self.sent())), (1, 1))

    def test_turned_off_it_passes_on_what_nobody_dealt_with(self):
        self.t3.says("thread-camera", "/manager off")
        self.tell()
        self.assertIn("Look at this", self.use("turn_off", manager=self.camera))

    def test_a_follow_up_whose_answer_got_lost_is_stopped_when_cancelled(self):
        ticket, = self.tickets(("What is it", {"research": True}))
        self.rounds()
        self.hand_back(self.job(ticket, "research"), REPORT)
        self.use("go_on", manager=self.camera, ticket=ticket, message="And why?")
        send = self.t3.send

        def lost(*given):
            send(*given)
            raise Killed
        self.t3.send = lost
        with self.assertRaises(Killed):
            self.rounds()
        self.t3.send = send
        self.start()
        self.use("cancel", manager=self.camera, task=self.task, why="not needed")
        self.rounds()
        self.assertEqual(self.t3.all["agent-1"]["status"], "interrupted")

    def test_cancelling_stops_the_agent_and_never_merges(self):
        ticket, = self.tickets(("Two is better", {}))
        self.rounds()
        self.built(ticket, code="two\n")
        thread = self.job(ticket, "review")["thread_id"]
        self.use("cancel", manager=self.camera, task=self.task, why="not needed")
        self.rounds()
        self.assertEqual((self.t3.all[thread]["status"], self.merged()[1]), ("interrupted", []))


class BigCheck(Case):
    def checks(self):
        return [row["kind"] for row in self.store.all("SELECT kind FROM jobs WHERE ticket_id IS NULL AND kind != 'look' ORDER BY id")]

    def merge(self, title="Two is better", **files):
        ticket, = self.tickets((title, {}))
        self.rounds()
        self.built(ticket, **files)
        self.hand_back(self.job(ticket, "review"), FINE)
        return ticket

    def test_two_hours_after_a_merge_and_not_again_until_something_merged(self):
        self.rounds(3, minutes=100)
        self.assertEqual(self.checks(), [])
        ticket = self.merge(code="two\n")
        self.rounds(2, minutes=50)
        self.assertEqual(self.checks(), [])
        git(self.remote, "branch", "release", "main")
        self.assertRaisesRegex(Exception, "haven't covered", self.use, "set_project", manager=self.camera, branch="release", merge="direct", deploys=False)
        self.rounds(2, minutes=15)
        self.rounds()
        self.assertEqual(self.checks(), ["full tests", "audit"])
        for job in self.store.all("SELECT * FROM jobs WHERE ticket_id IS NULL"):
            self.hand_back(job, {"findings": []} if job["kind"] == "audit" else
                           {"command": "all", "minutes": 1, "failures": [{"what": "It fails", "cause": "#1", "ticket": ticket}]})
        self.assertIn("The full tests fail: It fails", self.acts()[-1])
        self.rounds(4, minutes=100)
        self.assertEqual(len(self.checks()), 2)

    def test_what_it_finds_reaches_the_owner_when_the_manager_is_off(self):
        self.merge(code="two\n")
        self.use("finish_task", manager=self.camera, task=self.task)
        self.use("turn_off", manager=self.camera)
        self.rounds(1, minutes=130)
        self.rounds()
        for job in self.store.all("SELECT * FROM jobs WHERE ticket_id IS NULL AND ended_at IS NULL"):
            if job["kind"] == "audit":
                # It waits for a permission, and another one takes over
                self.t3.all[job["thread_id"]]["pendingRequestCount"] = 1
            else:
                self.hand_back(job, {"command": "all", "minutes": 1, "failures": [{"what": "It fails", "cause": "?", "ticket": 0}]})
        self.rounds(3, minutes=1.1)
        self.assertIn("It fails", self.phone.sent[-1]["message"])
        self.assertEqual(self.checks(), ["full tests", "audit", "audit"])

    def test_the_owner_hears_when_it_cannot_start(self):
        self.merge(code="two\n")
        self.rounds(1, minutes=130)
        self.store.run("DELETE FROM jobs WHERE ticket_id IS NULL")

        def cut_off():
            raise repos.Failed("no way to the host")
        self.engine.repo(self.store.one("SELECT * FROM projects")).fetch = cut_off
        for _ in range(140):
            self.at += 5
            self.engine.try_round()
        self.assertIn("no way to the host", self.phone.sent[-1]["message"])

    def test_twenty_finished_requests_start_it_at_once(self):
        self.merge(code="two\n")
        for _ in range(20):
            task = self.use("add_task", manager=self.camera, words="Do it.", title="It is done").split()[1].strip(".")
            self.use("finish_task", manager=self.camera, task=int(task))
        self.rounds(2, minutes=1.1)
        self.assertEqual(self.checks(), ["full tests", "audit"])


if __name__ == "__main__":
    unittest.main()
