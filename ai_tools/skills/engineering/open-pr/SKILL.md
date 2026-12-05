---
name: open-pr
description: "Opens a pull request whose title says why the change matters and whose body starts with the problem. Use when the user asks to open, file, or create a PR."
---

# Open PR

1. If this branch already has a PR, update that one instead of opening another. Read the diff against the base branch, usually `origin/main`, and check that it does what the work set out to do, and nothing else.
2. Write the **title** in the repo's style, from `git log` and recent merged PRs. Say why the change matters, not which mechanism it uses:
   - Weak: `Negotiate permessage-deflate on the websocket`
   - Strong: `Cut websocket frame size by 70% with compression`
3. Write the **body**. Open with the problem, in the user's words from their request. Then give the fix in a sentence or two, then how it was verified. Never open with a list of changed files. Apply the unslop skill, and end with the attribution your harness or the user's instructions ask for.
4. Check the title and body for secrets and private details.
5. Push the branch, then open a real PR, not a draft, so review bots run: `pull_request_create` in T3 Code, otherwise `gh pr create`. If `gh pr create` fails because the GraphQL rate limit is used up, open it over REST: `gh api repos/<owner>/<repo>/pulls -f title=<title> -f head=<branch> -f base=<base> -F body=@<file>`.

Reply with the PR's URL. If the user also asked you to watch the PR, go on with the babysit-pr skill.
