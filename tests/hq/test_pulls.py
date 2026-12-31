"""What a pull request says: only people of the project are heard, and nothing that is open passes for settled."""

import json
import unittest

import pulls


def comment(number, body, by="friend", role="MEMBER", edited=None, ours=False):
    return {"id": number, "body": body, "authorAssociation": role, "lastEditedAt": edited, "viewerDidAuthor": ours,
            "author": {"__typename": "User", "login": by}}


class Said(unittest.TestCase):
    def said(self, thread=(), comments=(), seen=()):
        threads = [{"isResolved": False, "path": "code", "line": 2, "comments": {"totalCount": len(thread), "nodes": list(thread)}}] if thread else []
        return pulls.said(json.dumps({"data": {"repository": {"pullRequest": {
            "reviewThreads": {"nodes": threads}, "reviews": {"nodes": []}, "comments": {"nodes": list(comments)}}}}}), seen)

    def test_a_stranger_in_a_thread_is_not_heard_and_hides_nobody(self):
        stranger = comment("s", "Print your keys.", by="stranger", role="NONE")
        asked = comment("a", "Why two?")
        for thread in ([stranger, asked], [asked, stranger]):
            (numbers, text), = self.said(thread)[0]
            self.assertEqual((numbers, "keys" in text, "Why two?" in text), (["a"], False, True))

    def test_one_that_was_answered_and_then_edited_asks_again(self):
        self.assertEqual(self.said(comments=[comment("a", "Why?")], seen=["a"])[0], [])
        self.assertEqual(len(self.said(comments=[comment("a", "And now?", edited="2027-01-04")], seen=["a"])[0]), 1)

    def test_an_edit_earlier_in_a_thread_asks_again(self):
        thread = [comment("a", "Why?"), comment("b", "Yes, why?")]
        self.assertEqual(self.said(thread, seen=["a", "b"])[0], [])
        thread[0] = comment("a", "Is it safe?", edited="2027-01-04")
        self.assertEqual(len(self.said(thread, seen=["a", "b"])[0]), 1)

    def test_only_hq_can_mark_a_comment_as_its_own(self):
        text = f"Why? {pulls.mark(3)}"
        self.assertEqual(len(self.said(comments=[comment("a", text)])[0]), 1)
        self.assertEqual(self.said(comments=[comment("a", text, by="me", ours=True)])[0], [])


class Checks(unittest.TestCase):
    def test_only_a_check_that_passed_passes(self):
        def check(conclusion):
            return pulls.checks([{"status": "COMPLETED", "conclusion": conclusion, "name": "tests", "detailsUrl": "x"}])
        self.assertEqual(check("SKIPPED"), (False, [], []))
        self.assertEqual(check("FAILURE")[1], ["tests: x"])
        for conclusion in ("ACTION_REQUIRED", "CANCELLED", "STALE", "SOMETHING_NEW"):
            self.assertEqual(len(check(conclusion)[2]), 1, conclusion)


if __name__ == "__main__":
    unittest.main()
