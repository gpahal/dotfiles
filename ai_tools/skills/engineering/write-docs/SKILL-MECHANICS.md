# Skill mechanics

How skills are packaged and found, for this repo's skills and others. For the wording see [agent files](agent-files.md).

Give a skill a goal, its limits and what a good result looks like, in the fewest words that change what a strong model does. Cut a line and compare results before you add one. Any wording of a request must work, so don't define flags.

## Invocation

- For discovery by intent omit `disable-model-invocation` and leave implicit invocation enabled. Name the skill after its job, since some clients list names without descriptions. Say in the body what a request allows.
- For explicit opt-in set `disable-model-invocation: true` in SKILL.md and `allow_implicit_invocation: false` in agents/openai.yaml. A router may suggest these commands to the user.
- Add a skill for a distinct request. Keep optional methods as files without frontmatter. Link them only at the decision that needs them.

## Frontmatter

Codex reads `name` and `description` and ignores the other fields below, which are Claude Code's. claude.ai uploads and the Skills API reject any field outside `name`, `description`, `license`, `compatibility`, `metadata`, and `allowed-tools`.

- `description`: state the distinctive trigger and result briefly. Check the closest competing request in both clients. By default, [Claude Code](https://code.claude.com/docs/en/skills#some-skills-are-missing-from-claudes-context) budgets 1% of the context window for the skill listing and drops descriptions when it overflows. [Codex](https://learn.chatgpt.com/docs/build-skills) budgets 2% and shortens descriptions first. It lists names alone unless `omit_skill_descriptions = false` is set under `[features]`, as the `codex` step does. Claude Code caps the combined `description` and `when_to_use` text at 1,536 characters by default.
- `disable-model-invocation: true`: see _Invocation_.
- `argument-hint`: the hint autocomplete shows for the arguments, such as `[spec-path]`.
- `allowed-tools`: tools that run without a permission prompt during the turn that invokes the skill, such as `Bash(git add *) Bash(git commit *)`. The grant clears at the user's next message, and it restricts nothing: other tools stay available under the normal permission rules.
- `context: fork`: runs the skill as a sub-agent whose prompt is the skill body. The sub-agent doesn't see the conversation, so the body must carry the whole task, and a reference-only skill gives it nothing to do. `agent` picks the sub-agent type. It runs in the background unless `background: false` is set.
- `model` and `effort`: the model and effort level for the rest of the turn, or for the forked sub-agent with `context: fork`. Without a fork, `model` applies only when the user types `/name`: a skill Claude starts keeps the session's model. Codex ignores both, so a skill that needs a model for its own sub-agents names it in the body.

Two substitutions work in the body, in Claude Code only:

- `$ARGUMENTS` becomes the text typed after the skill name, and `$0` to `$9` its shell-quoted words, with `$ARGUMENTS[10]` and up for later ones. Write a literal `$1` as `\$1`. With no placeholder, Claude Code appends `ARGUMENTS: <text>` to the body. Codex documents no substitution, so word the body to work either way: "If the user passed arguments, …".
- `${CLAUDE_SKILL_DIR}` becomes the skill's own directory, so a bundled script runs from any working directory: `${CLAUDE_SKILL_DIR}/scripts/<script>.sh`. Codex lists each skill's `SKILL.md` path, so there the agent resolves the same relative path against that.

## agents/openai.yaml

Codex's per-skill settings. Every string is quoted:

```yaml
interface:
  display_name: "Title Case Name"
  short_description: "What it does, in 25 to 64 characters"
policy:
  allow_implicit_invocation: false
```

- `display_name` is the title in Codex's skill lists.
- `short_description` is the blurb beside it, 25 to 64 characters.
- `allow_implicit_invocation` defaults to `true`. Set it to `false` for every skill with `disable-model-invocation: true`. The user can still invoke it as `$name`.
- Optional fields: `icon_small`, `icon_large`, `brand_color`, `default_prompt` (must name the skill as `$name`), and `dependencies.tools` for MCP servers the skill needs.

## Names

Check for reserved names before choosing one. In Claude Code, a personal skill named like a bundled skill or built-in command replaces it, but not its aliases: the `code-review` skill replaces `/code-review`, and the `/review` alias still runs the bundled review. Codex's built-in slash commands can't be replaced, so there the skill is reached only as `$name`, beside the built-in.

## Referring to other skills

Claude Code invokes a skill as `/name` and Codex as `$name`, so name another skill in words: "the grill skill". A built-in command keeps its slash and names its tool: "Claude Code's `/simplify`". The agent can't start a user-invoked skill, so refer to one only as a suggestion for the user to run.

The installer puts every skill side by side in one directory, so a skill can use another skill's file at `../<skill>/<path>`, from either tool and whether the other skill is user-invoked or not. Name the skill in words beside the path: "the code-review skill's `references/council.md` (installed beside this skill)". In the repo the path resolves only within one category folder, so for a skill in another category, write the path as code instead of a link, and the repo has no broken links. This is how several skills share one reference without a model-invoked home for it.
