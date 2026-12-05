# Code archaeology (git + in-repo)

## How to search it

For each substantive commit, pull the PR context:

```bash
# PR body, linked issues, conversation comments, and review summaries
gh pr view <number> --json title,body,author,createdAt,mergedAt,labels,closingIssuesReferences,comments,reviews,files

# Inline review comments on the diff, which gh pr view doesn't return
gh api --paginate repos/{owner}/{repo}/pulls/<number>/comments
```

## Common pitfalls

- **Squash-merge flatlands.** If the repo squashes PRs, individual commits in the branch history are lost. Fall back to PR body and comments.
- **Misleading commit messages.** "Small refactor" sometimes hides an intentional behavior change. Look at the diff, not the message.
- **Cargo-culted patterns.** The author may have copied a pattern without understanding why. Check if the pattern originated earlier in the codebase and investigate *that* commit.
