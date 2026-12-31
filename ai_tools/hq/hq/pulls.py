"""What a pull request says about the work in it: its checks, and what people and review apps wrote."""

import json

# Ends what hq writes there itself, since it writes with the owner's account
MARK = "<!-- hq -->"
FAILED = ("FAILURE", "ERROR", "TIMED_OUT", "STARTUP_FAILURE")
# On a public repo anybody can comment. Only these get an agent to work
TRUSTED = ("OWNER", "MEMBER", "COLLABORATOR")
AUTHOR = "id body authorAssociation author { __typename login }"
QUERY = """query($owner: String!, $repo: String!, $number: Int!) {
  repository(owner: $owner, name: $repo) { pullRequest(number: $number) {
    reviewThreads(last: 100) { nodes { isResolved path line comments(last: 10) { nodes { %(author)s } } } }
    reviews(last: 50) { nodes { state %(author)s } }
    comments(last: 50) { nodes { %(author)s } }
  } }
}""" % {"author": AUTHOR}


def checks(rollup):
    """(whether some still run, the failed ones as 'name: link', the names of those someone or the host cancelled)."""
    running, failed, cancelled = False, [], []
    for check in rollup or []:
        # GitHub has two sorts, with different fields
        state = (check.get("conclusion") if check.get("status") == "COMPLETED" else "PENDING") if "status" in check else check.get("state")
        if state in ("PENDING", "EXPECTED"):
            running = True
        elif state == "CANCELLED":
            cancelled.append(check["name"])
        elif state in FAILED:
            failed.append(f"{check.get('name') or check.get('context')}: {check.get('detailsUrl') or check.get('targetUrl') or 'no link'}")
    return running, failed, cancelled


def said(answer, seen):
    """(what still needs an answer as [(id, text)], how many comments by strangers were left out).

    A thread counts by its last comment, so a new reply brings it up again.
    """
    found = json.loads(answer)["data"]["repository"]["pullRequest"]
    asks, strangers = [], 0

    def add(comment, text, bots):
        nonlocal strangers
        author = comment["author"] or {"__typename": "User", "login": "someone"}
        if comment["id"] in seen or MARK in comment["body"] or not comment["body"].strip():
            return
        if author["__typename"] == "Bot":
            if not bots:
                return
        elif comment["authorAssociation"] not in TRUSTED:
            strangers += 1
            return
        asks.append((comment["id"], text))

    def words(comment):
        return f"{(comment['author'] or {'login': 'someone'})['login']}: {comment['body'].strip()}"

    for thread in found["reviewThreads"]["nodes"]:
        comments = thread["comments"]["nodes"]
        if comments and not thread["isResolved"]:
            place = thread["path"] + (f":{thread['line']}" if thread["line"] else "")
            add(comments[-1], f"On {place}\n" + "\n".join(map(words, comments)), bots=True)
    for review in found["reviews"]["nodes"]:
        if review["state"] in ("COMMENTED", "CHANGES_REQUESTED"):
            # A review app's own text mostly sums up its threads
            add(review, words(review), bots=review["state"] == "CHANGES_REQUESTED")
    for comment in found["comments"]["nodes"]:
        add(comment, words(comment), bots=False)
    return asks, strangers
