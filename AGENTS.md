# AGENTS.md

Dotfiles for macOS 27 and an Ubuntu 26.04 desktop used over SSH, the only supported OSes. `setup.sh` runs steps that install tools and configs, the AI tools in `ai_tools`, and the skills in `ai_tools/skills`.

## Steps

- A step is an `install.sh` beside the files it installs, in `<step>/` or `ai_tools/<step>/`, with a read-only `status` and an `apply`. Copy the shape of `editorconfig/install.sh` (config only), `vim/install.sh`, or `docker/install.sh` (items). Files a step sources only define things.
- Before writing a step, read the comments on `item`, `items_apply_confirmed`, and `memo` in `lib/common.sh`, and the other `lib/*.sh` headers.
- A step's header says so if it changes the system regardless of `HOME`.
- Every function named `*_files` is treated as a files function, so name nothing else that way.

## Rules for steps

A step that breaks a rule says why in its header, as `homebrew/install.sh` does.

- Every step is idempotent: when everything is set up, it says so and changes nothing.
- Ask before any sudo change: mark the item `--sudo` and apply it with `items_apply_confirmed`, or pass the change to `confirm_sudo_changes`. A declined `confirm`, the answer without a terminal, doesn't fail the step.
- A missing prerequisite fails the step before any change (`require_cmd <cmd> || return 1`), with `STEP_NEEDS="<step>"` as a literal on its own line. When only an optional integration lacks a command, set up the rest, then fail, with `status` reporting it.
- A state that could still break something is reported by `--status`, or fails the step before any change. `status` skips its slowest checks under `status_for_alerts`.
- A failed install fails the step after it does what else it can.
- No code cleans up after older versions of the repo, but user edits to files a step merges into stay.
- Copied configs are replaced whole, with no backup, so nothing per-machine goes in one. Files other tools also edit (shell startup files, `~/.ssh/config`, `~/.gitconfig`, app settings) only get settings merged or lines added. A one-machine setting gets its own script that setup doesn't run, such as `git/setup-signing.sh`.
- Every step runs on either OS and skips with a message what doesn't apply there. Branch on `is_macos` or `is_ubuntu`. A step only one OS supports sets `STEP_OS`, as `chrome/install.sh` does.
- `vim/plug.vim` is vendored, and the vim and tmux plugin pins change only through `just upgrade-repo`.

## Running and testing

- Run setup against your real `$HOME`, a step whose header says it changes the system regardless of `HOME`, or `just test-ubuntu` only when asked. `--status` only reads.
- To try a step, run `T="$(mktemp -d)"; env -u <var>... HOME="$T" TMUX_TMPDIR="$T" bash setup.sh <step> </dev/null`, unsetting the variables `setup_sandbox` in `tests/lib.sh` unsets.
- Try Ubuntu as a non-root user in an `ubuntu:26.04` container after `apt-get install sudo-rs`, or in an OrbStack VM for systemd.
- Run one file with `just test skills`. Run all checks, only when asked, with `heavy -- just check test`.
- Test only what could lock the user out (SSH, firewall, sudo), delete or overwrite their data, leak a secret or open a port, or misuse root, and tricky logic whose breakage `setup.sh` and `--status` wouldn't show: parsing, dedupe, ordering, and state kept across runs. Leave wording, happy paths, and idempotence untested. A config-only step joins `tests/test-config-steps.sh`. CI's live checks (`scripts/check-*-settings.sh`, `check-brew-packages.sh`) cover external tools.
- Before writing a test, read the headers of `tests/lib.sh`, `tests/sentinels.sh`, and `tests/run.sh`.
- `DOTFILES_ASSUME_YES=1` and `DOTFILES_SSH_KEY_ONLY=1` act only where `systemd-detect-virt -q` succeeds, so a test that sets them stubs it or replaces `on_test_machine`.

## Delivery

- Development branch: `main`.
- Changes reach it by pull request, squash-merged once CI passes.
- Merging deploys: no. Each machine changes only when its owner runs `setup.sh`.

## Docs

Docs change with the code, in the same commit; `just check` catches most drift. By hand:

- The Claude, Codex, or Gemini models in `claude-code`, `codex`, or `antigravity`: the Council table in `ai_tools/skills/engineering/code-review/references/council.md`, and `ai_tools/hq/hq/models.json`.
- How an app's settings keys are checked: the table in `ai_tools/README.md` "Maintenance". Name no app version: the repo assumes the latest.
- What an AI tool's step does: the **(script)** marks in `ai_tools/README.md`.
- `scripts/upgrade.sh`: "Updating" in README for `upgrade`, and in `ai_tools/README.md` for `upgrade-ai-tools`.
- A version pinned in the repo: `scripts/upgrade-repo.sh`, so `upgrade` reports it, and "Updating the repo's pins" in README.
- A key added to `scripts/claude-settings-keys.txt`: check it against Claude Code first.

READMEs say what a user does and sees; how a step handles a case goes in a comment or a test. Run prose through `unslop`.

## Manual steps

A manual step is the last resort. Automate in a step what a script can do. If anything readable (a file, a setting, a CLI, an API) shows whether it's done, give it a `--check`, so `manual-steps` leaves it out once done and `--status` reports it; a check that can't tell returns 2, so a guess never shows as missing. If only part of it can be checked, split that part into its own step.

`manual-steps/steps.sh` and `ai_tools/manual-steps/steps.sh` are the single source, `lib/manual.sh` says how to declare a step, and `just manual-steps-doc` writes the READMEs' lists from them.

## Skills

Load `write-docs` before editing a skill or this file. Most skills are modified upstream copies (see the skills README's Acknowledgements), so port upstream diffs by hand, keep our changes, and then move the commit in `ai_tools/skills/upstream.lock`. The `skills` step deletes every entry in `~/.agents/skills`, `~/.claude/skills`, `~/.claude-backup/skills`, and `~/.gemini/config/skills` it didn't install, apart from Claude Code's `synced` and dot-entries.
