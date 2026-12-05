---
name: trim-agent-docs
description: "Cuts a document agents read down to what changes their behavior: moves enforceable rules into checks, and keeps the rest only where blind-graded runs show it helps."
disable-model-invocation: true
argument-hint: "[file]"
---

# Trim agent docs

Measure which lines of a document agents read change what they do, and delete the rest. The document is the file the user named, or the repo's `AGENTS.md` without one. Record its size in bytes (`wc -c`) before you start.

## 1. Sort the claims

List every claim in the file. Sort each one as:

- **Restates**: the code, the config, or the environment already says it.
- **Enforceable**: a type, lint, or test could catch a violation.
- **Judgment call**: nothing mechanical can check it.

## 2. Delete and enforce

Delete the restating claims. Turn each enforceable claim into a type, lint, or test whose error names the fix. Show the check failing on a real violation, from a past commit or the code today, then delete the claim. Keep an operational, security, or risk rule until a check that enforces it exists and passes.

If no judgment calls survive, report and stop.

## 3. Run the versions

Before any run, write the task, what a good result looks like, and the keep-or-cut rule to a `mktemp -d` directory, `<plan>`. Change none of them once the first run starts. The rule is the default below unless the user gave one.

1. **Task.** Pick one real task from this repo that the surviving claims bear on, one the file's reader would get, small enough to finish in one run. Write the prompt the way a user would type it. Leave out every sign that it is measured: no word such as eval, test, variant, or score in the prompt, a directory, or a branch name, and no mention of other runs.
2. **Versions.** Write three versions of the file: **full** (the file after step 2), **minimal** (only the lines kept without testing, below), and **middle** (full minus the half of the judgment calls you judge least likely to matter).
3. **Runs.** Run each version three times, nine runs in all. A run is a fresh agent of your own family with no memory of the others, given one version and the task, in its own throwaway checkout (`git worktree add --detach <dir> HEAD`, with a directory name a user might pick, your uncommitted changes copied in, and the version in place). Start each one as the CLI from its checkout, so it loads that checkout's files and nothing from this conversation: `claude -p "<task>" --output-format stream-json --verbose` or `codex exec --json "<task>"`, saving the output as its transcript. Grant edits and the commands the task needs, inside its checkout only. If the file isn't one the CLI loads on its own, say in the prompt where to find it, as its real caller would.
4. **Transcripts.** From each transcript, list the files the run opened. A run that opened another run's checkout or `<plan>` is void: rerun it.
5. **Grade.** Run the repo's checks in each checkout first. Then a model from the other family grades every run blind, through the code-review-council skill's `scripts/run-reviewer.sh` (`../code-review-council/scripts/run-reviewer.sh`, installed beside this skill), with the model from the Council table in its `SKILL.md`, as the decisions skill runs it. Label each run's diff and final answer with a random letter, shuffle the order, and strip paths, branch names, and SHAs. Give the grader the task and what a good result looks like, never which version a run used. Keep the letter-to-version map outside the grader's reach. The grader scores each run from 1 to 10 with a one-line reason.

## 4. Keep or cut

The default rule: the shortest version wins, unless a longer version beats it, which means at least 2 of the longer version's 3 runs score above the shorter version's median. Compare middle with minimal, then full with the winner.

Kept without testing: paths, file names, and output formats another skill or script reads, and text addressed to one tool by name.

Rewrite the file as the winning version, even where a cut line still looks useful. Leave the changes uncommitted, and remove the throwaway checkouts.

## Report

The file's size before and after, the checks added and the failing run each showed, the rule as written, each run's score and version, and the files no run opened.
