"""What a pull request says about the work in it: its checks, and what people and review apps wrote."""

import json
import re

# In what hq writes there itself, since it writes with the owner's account
MARK = re.compile(r"<!-- hq \d+ -->")
PASSED = ("SUCCESS", "NEUTRAL", "SKIPPED")
FAILED = ("FAILURE", "ERROR", "TIMED_OUT", "STARTUP_FAILURE")
# On a public repo anybody can comment. Only these get an agent to work
TRUSTED = ("OWNER", "MEMBER", "COLLABORATOR")
AUTHOR = "id body lastEditedAt viewerDidAuthor authorAssociation author { __typename login }"
QUERY = """query($owner: String!, $repo: String!, $number: Int!) {
  repository(owner: $owner, name: $repo) { pullRequest(number: $number) {
    reviewThreads(last: 100) { nodes { isResolved path line comments(last: 10) { nodes { %(author)s } } } }
    reviews(last: 50) { nodes { state %(author)s } }
    comments(last: 50) { nodes { %(author)s } }
  } }
}""" % {"author": AUTHOR}


def checks(rollup):
    """(whether some still run, the failed ones as 'name: link', the names of those that say nothing
    about the work, such as a cancelled one or one that waits for a person)."""
    running, failed, unclear = False, [], []
    for check in rollup or []:
        # GitHub has two sorts, with different fields
        state = (check.get("conclusion") if check.get("status") == "COMPLETED" else "PENDING") if "status" in check else check.get("state")
        if state in ("PENDING", "EXPECTED"):
            running = True
        elif state in FAILED:
            failed.append(f"{check.get('name') or check.get('context')}: {check.get('detailsUrl') or check.get('targetUrl') or 'no link'}")
        elif state not in PASSED:
            unclear.append(f"{check.get('name') or check.get('context')} ({str(state).replace('_', ' ').lower()})")
    return running, failed, unclear


def mark(job):
    """Ends the answer to what this merge brought back, so a restart finds that it was posted."""
    return f"<!-- hq {job} -->"


def _shown(answer):
    return json.loads(answer)["data"]["repository"]["pullRequest"]


def posted(answer, job):
    return any(comment["viewerDidAuthor"] and mark(job) in comment["body"] for comment in _shown(answer)["comments"]["nodes"])


def said(answer, seen):
    """(what still needs an answer as [(id, text)], how many comments by strangers were left out).

    A thread counts by the last comment in it that isn't a stranger's, so a new reply brings it up again.
    """
    found, asks, strangers = _shown(answer), [], 0

    def version(comment):
        # One that was edited since is a new one
        return " ".join(filter(None, (comment["id"], comment["lastEditedAt"])))

    def ours(comment):
        return comment["viewerDidAuthor"] and MARK.search(comment["body"])

    def heard(comments, bots):
        """Those an agent may read."""
        nonlocal strangers
        kept = []
        for comment in comments:
            bot = (comment["author"] or {}).get("__typename") == "Bot"
            if not comment["body"].strip() or bot and not bots:
                continue
            if not bot and not comment["viewerDidAuthor"] and comment["authorAssociation"] not in TRUSTED:
                strangers += 1
                continue
            kept.append(comment)
        return kept

    def add(comments, place=""):
        if comments and version(comments[-1]) not in seen and not ours(comments[-1]):
            asks.append((version(comments[-1]), place + "\n".join(
                f"{(comment['author'] or {'login': 'someone'})['login']}: {comment['body'].strip()}" for comment in comments)))

    for thread in found["reviewThreads"]["nodes"]:
        if not thread["isResolved"]:
            add(heard(thread["comments"]["nodes"], bots=True), f"On {thread['path']}" + (f":{thread['line']}" if thread["line"] else "") + "\n")
    for review in found["reviews"]["nodes"]:
        if review["state"] in ("COMMENTED", "CHANGES_REQUESTED"):
            # A review app's own text mostly sums up its threads
            add(heard([review], bots=review["state"] == "CHANGES_REQUESTED"))
    for comment in found["comments"]["nodes"]:
        add(heard([comment], bots=False))
    return asks, strangers
