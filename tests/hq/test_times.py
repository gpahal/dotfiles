"""Guesses of how long things take, and which model does a job."""

import unittest

import models
import times


class Shown(unittest.TestCase):
    def test_rounded_and_never_over_60_minutes(self):
        self.assertEqual([times.shown(minutes * 60) for minutes in (1, 23, 58, 70, 130, 179, 300)],
                         ["5 min", "25 min", "1 hour", "1 h 15 min", "2 h 15 min", "3 hours", "5 hours"])

    def test_what_an_agent_says(self):
        self.assertEqual(times.said_seconds("TIME LEFT: 12 min\n... TIME LEFT: about 1.5 h"), 5400)
        self.assertIsNone(times.said_seconds("It takes 12 min"))

    def test_tickets_that_wait_for_each_other_add_up_and_others_do_not(self):
        tickets = [{"id": 1, "task_id": 1, "waits_for": []}, {"id": 2, "task_id": 2, "waits_for": [1]}, {"id": 3, "task_id": 2, "waits_for": []}]
        self.assertEqual(times.tasks_left(tickets, {1: 600, 2: 600, 3: 900}, 16), {1: 600, 2: 1200})


class Models(unittest.TestCase):
    def setUp(self):
        self.models = models.Models()

    def test_the_company_that_wrote_never_reviews(self):
        for wrote, limits in (({"Anthropic"}, {"codex": 0}), ({"OpenAI"}, {"claudeAgent": 0, "claudeBackup": 0}), ({"Google", "OpenAI"}, {})):
            picked = self.models.pick("review", limits, wrote)
            self.assertNotIn(self.models.company(picked), wrote)
        self.assertIsNone(self.models.pick("review", {"antigravity": 0}, {"Anthropic", "OpenAI"}))

    def test_a_third_company_never_writes_or_nobody_could_review(self):
        self.assertIsNone(self.models.pick("fix", {"antigravity": 0, "claudeAgent": 0, "claudeBackup": 0}, {"Google", "Anthropic"}))

    def test_with_two_reviewers_one_company_writes_it_all(self):
        self.assertEqual(self.models.company(self.models.pick("fix", {}, {"Anthropic"}, reviewers=2)), "Anthropic")
        self.assertIsNone(self.models.pick("fix", {"claudeAgent": 0, "claudeBackup": 0, "antigravity": 0}, {"Anthropic"}, reviewers=2))

    def test_the_claude_account_with_more_left_goes_first(self):
        self.assertEqual(self.models.pick("audit", {"antigravity": 0, "claudeAgent": 20, "claudeBackup": 90}), "Opus high on claudeBackup")


if __name__ == "__main__":
    unittest.main()
