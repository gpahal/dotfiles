"""What a ticket does next, from its jobs alone."""

import json
import unittest

import steps
from fakes import BUG, DONE, FINE

CANNOT = DONE | {"result": "cannot", "summary": "No camera."}
CONFLICT = DONE | {"conflicts": ["code"]}


class NextStep(unittest.TestCase):
    def after(self, *jobs, reviewers=1, said=()):
        """jobs as (kind, code, result). Each takes one tick, and said are the ticks a note came after."""
        rows = [{"id": at, "kind": kind, "code": code, "model": f"model {at}", "thread_id": "t", "started_at": at * 10, "ended_at": at * 10 + 5,
                 "result": json.dumps(found) if found else None} for at, (kind, code, found) in enumerate(jobs, 1)]
        notes = [{"at": tick * 10 + 7, "text": "Go on."} for tick in said]
        step = steps.next_step({"reviewers": reviewers}, rows, notes)
        return " ".join(filter(None, (step.what, step.kind))), step

    def is_next(self, expected, *jobs, **more):
        self.assertEqual(self.after(*jobs, **more)[0], expected)

    def test_from_build_to_merged(self):
        build, review = ("build", "a", DONE), ("review", "a", FINE)
        self.is_next("start build")
        self.is_next("start review", build)
        self.is_next("merge", build, review)
        self.is_next("done", build, review, ("merge", "m", {"merged": "m"}))

    def test_only_a_review_of_the_newest_code_counts(self):
        self.is_next("start fix", ("build", "a", DONE), ("review", "a", BUG))
        self.is_next("start review", ("build", "a", DONE), ("review", "a", BUG), ("fix", "b", DONE))

    def test_two_reviewers_must_both_find_nothing(self):
        build = ("build", "a", DONE)
        self.assertEqual(self.after(build, reviewers=2)[1].count, 2)
        self.is_next("start review", build, ("review", "a", FINE), reviewers=2)
        self.is_next("start fix", build, ("review", "a", FINE), ("review", "a", BUG), reviewers=2)
        self.is_next("merge", build, ("review", "a", FINE), ("review", "a", FINE), reviewers=2)

    def test_three_rounds_with_bugs_stop_it_and_a_note_gives_it_three_more(self):
        rounds = [("build", "a", DONE), ("review", "a", BUG), ("fix", "b", DONE), ("review", "b", BUG), ("fix", "c", DONE), ("review", "c", BUG)]
        self.is_next("stop", *rounds)
        self.is_next("start fix", *rounds, said=[6])
        self.is_next("start fix", *rounds, ("fix", "d", DONE), ("review", "d", BUG), said=[6])

    def test_a_fix_that_changed_nothing_asks_the_manager_and_then_another_reviewer(self):
        same = [("build", "a", DONE), ("review", "a", BUG), ("fix", "a", None), ("fix", "a", DONE)]
        self.is_next("stop", *same)
        self.is_next("start review", *same, ("fix", "a", DONE), said=[4])

    def test_three_rounds_on_a_pull_request_stop_it_even_if_nothing_had_to_change(self):
        asked = {"feedback": "Why?", "checks": False, "seen": ["c"]}
        jobs = [("build", "a", DONE), ("review", "a", FINE), ("merge", "a", asked)]
        self.is_next("start fix", *jobs)
        jobs += [("fix", "a", DONE), ("merge", "a", asked)]
        self.is_next("start fix", *jobs)
        jobs += [("fix", "a", DONE), ("merge", "a", asked)]
        self.is_next("stop", *jobs)
        self.is_next("merge", *jobs, ("fix", "a", DONE), said=[7])
        self.is_next("start fix", *jobs, ("fix", "a", DONE), ("merge", "a", asked), said=[7])

    def test_an_agent_that_ended_without_a_result_is_replaced_once(self):
        found, step = self.after(("build", "a", None))
        self.assertEqual((found, step.avoid), ("start build", ("model 1",)))
        self.is_next("stop", ("build", "a", None), ("build", "b", None))
        self.is_next("start build", ("build", "a", None), ("build", None, None), said=[2])
        self.is_next("start review", ("build", "a", DONE), ("review", "a", None))
        self.is_next("stop", ("build", "a", DONE), ("review", "a", None), ("review", "a", None))

    def test_a_conflict_is_solved_and_reviewed_again(self):
        self.is_next("start fix", ("build", "a", CONFLICT))
        merged = [("build", "a", DONE), ("review", "a", FINE), ("merge", "a", {"conflicts": ["code"]})]
        self.is_next("start fix", *merged)
        self.is_next("start review", *merged, ("fix", "b", DONE))

    def test_an_agent_that_cannot_go_on_stops_the_ticket(self):
        self.is_next("stop", ("build", "a", CANNOT))

    def test_a_merge_cut_short_is_tried_again(self):
        self.is_next("merge", ("build", "a", DONE), ("review", "a", FINE), ("merge", "a", {"moved": True}))

    def test_research_has_no_review_and_takes_follow_ups(self):
        self.is_next("start research", reviewers=0)
        self.is_next("done", ("research", "a", DONE), reviewers=0)
        self.is_next("start research", ("research", "a", DONE), reviewers=0, said=[1])


if __name__ == "__main__":
    unittest.main()
