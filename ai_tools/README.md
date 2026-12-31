# AI tools

Setup for [Claude Code](#claude-code), the Claude desktop app, [Codex](#codex) CLI, [Antigravity](#antigravity), [T3 Code](#t3-code), and [hq](#hq), on the laptop (macOS) and the desktop ([Ubuntu](#ubuntu-1)), with their [privacy](#privacy) settings, [user-level instructions](#user-level-instructions), and [skills](#skills).

The laptop is the MacBook Pro, and the desktop the Ubuntu machine, as the [main README](../README.md) says.

## First run

The main README's [First run](../README.md#first-run) sets up the AI tools with everything else. `bash setup.sh` runs their steps after the rest, and the main README's [manual steps](../README.md#manual-steps) include theirs. Then run the [checks](#check-it-works) here, on Ubuntu after a reboot, over SSH from the laptop.

## Automated setup

In the repo root:

```sh
bash setup.sh ai           # only the AI tools
bash setup.sh codex skills # only these steps
bash setup.sh --status ai  # report only
```

The steps, in order, are `claude-code`, `claude-desktop`, `codex`, `antigravity`, `t3-code`, `hq`, `skills`, and `manual-steps`. Ubuntu Server skips the desktop apps. Each is `ai_tools/<step>/install.sh`, apart from `manual-steps`, which prints every manual step left, these last. `bash setup.sh claude` runs `claude-code` and `claude-desktop`.

They work like the rest of [`setup.sh`](../README.md#how-setup-works). A model, effort, status line, or notification channel you set is kept unless you agree to replace it. The steps skip the Claude and T3 Code apps' settings while the apps run, since the apps overwrite them. On macOS they first ask to quit the apps, so run setup from Ghostty, not T3 Code. They add one MCP server, [hq](#hq)'s, to T3 Code on Ubuntu.

**(script)** marks what setup does.

## Updating

`upgrade-ai-tools` (or `just upgrade-ai-tools`), which `upgrade` runs, updates what's installed and lists failed stages. It picks the checkout as [`upgrade` does](../README.md#updating).

- `claude update`.
- The Claude, T3 Code, and Antigravity casks unless running, and the Codex and Antigravity CLIs.
- Claude Code marketplaces and user-installed plugins. It skips synced and built-in plugins. Since plugins can add hooks, it prints marketplace commits and plugin versions before and after the update for review.
- `t3 update` on Ubuntu, asking before restarting the service.
- `codex plugin marketplace upgrade`.

## Claude Code

Installed with the native installer, which auto-updates **(script)**.

### Notifications

Desktop notifications work in Ghostty, iTerm2, and kitty, inside tmux too. Elsewhere, set `"preferredNotifChannel": "terminal_bell"`. Phone pushes are on **(script)** but only reach a session connected with `/remote-control`. If `/config` shows **No mobile registered**, open the Claude app once.

### Browser (Claude in Chrome)

1. Install the [extension](https://chromewebstore.google.com/detail/claude/fcoeoabgfenejglbffodgkkbkcdhcgfn) and sign in with the same account.
2. Run `claude --chrome` once, then restart Chrome.
3. `/chrome` should show **Status: Enabled** and **Extension: Installed**.

### Computer use

1. In a session, `/mcp` → **`computer-use`** → **Enable**. It's per project.
2. Give the terminal **Accessibility** and **Screen Recording**, then **Try again**.

### Settings

- **Defaults (script).** Auto mode, auto memory off, transcripts kept 90 days, no permission rules added. The script resets these each run, so change them in [`claude-code/install.sh`](./claude-code/install.sh), not `/config`. T3 Code sets model, effort, mode, and sandbox per session.
- **No sandbox.** Commands that auto mode approves run with your full rights. Codex instead runs commands in its sandbox, in `workspace-write` mode. On Ubuntu, agents under the T3 Code service are in the `docker` group, which is root-equivalent.
- **Model (script).** `opus`, the latest Opus, at high effort. Your own model or effort is kept.
- **Trusted folders (script).** `~/Dev` and each git repo in it, as `~/Dev/<repo>` or `~/Dev/<group>/<repo>`, in both accounts, so Claude Code doesn't ask to trust them. Trusting a folder doesn't cover the repos inside it, so after you clone one, re-run `bash setup.sh claude-code codex`. Until then, `--status` shows it missing.
- **Interface (script).** Fullscreen TUI, normal key bindings.
- **Status line (script).** [`claude-code/statusline.sh`](./claude-code/statusline.sh): `Opus 5.6 · high · ctx 43% · 5h 24% · main`.
- **Subagents (script).** [`claude-code/subagent-hook.sh`](./claude-code/subagent-hook.sh) starts a Fable session's subagents on Opus. Under any other model they run on that model. Either way they run at the session's effort, not Claude Code's `medium`, unless the agent names a model or effort. Forks keep the session's model and effort. The hook refuses a worktree for an agent that only reads. Auto mode still checks what these subagents do, but not their start.
- **Worktrees (script).** [`claude-code/worktree-hook.sh`](./claude-code/worktree-hook.sh) puts `--worktree`, subagent, and background session worktrees under `~/.worktrees` with [`git wt`](../README.md#git), and removes clean, merged subagent worktrees when a session ends, but not on `/clear`. It copies the ignored paths `.worktreeinclude` lists; name an ignored directory, not a file inside one.
- **Manager hook (script).** In a [manager's](#hq) thread, [`role-hook.py`](./skills/productivity/manager/scripts/role-hook.py) adds what changed, what is open and your rules to each message you send, and all of it again after compaction. Other conversations get nothing.

### Two accounts

Claude Code runs a main account from `~/.claude` and a backup account from `~/.claude-backup`. Both get the same settings, instructions, and skills **(script)**, and stay signed in at once. History is per account, so `claude --resume` lists only that account's sessions.

```sh
claude-use          # show which account claude and new T3 Code threads use
claude-use backup   # switch both to the backup account
claude-use main     # and back
claude              # runs the account claude-use chose
claude-main         # runs the main account once, whatever claude-use chose
claude-backup       # runs the backup account once
claude-b            # the same, shorter
```

`claude-use` **(script)** changes the account for new sessions and new T3 Code threads. Sessions and threads already running keep theirs, and a T3 Code thread can't change account. In T3 Code it points every model selection on a Claude provider at the chosen account's provider, **Claude** or **Claude Backup**, including each project's own. Run it on each machine, since each has its own T3 Code settings.

Sign each account in with `claude-main auth login` or `claude-backup auth login`, and switch between them by hand. Don't route either through a proxy such as CLIProxyAPI, which Anthropic's [terms](https://code.claude.com/docs/en/legal-and-compliance) don't allow for subscription logins.

### Desktop app

The Claude app opens at login through a LaunchAgent **(script)**, with no menu bar icon, Option+Space quick entry, keep-awake while working, 30-day session archiving, and Cowork's browser tools, web search, and scheduled tasks on. To keep the Cowork ones off, set `coworkBrowserToolsEnabled`, `coworkWebSearchEnabled`, or `coworkScheduledTasksEnabled` to `false` in [`claude-desktop/install.sh`](./claude-desktop/install.sh).

On Ubuntu it installs from Anthropic's apt repo, so `apt upgrade` updates it, and its own **open at login** setting is on **(script)**. The settings are the same, without quick entry, since GNOME uses Alt+Space for the window menu. Computer use and dictation aren't on Linux.

Its default model is Opus at high effort. No settings file holds it, so you pick it once in the app (see [Manual steps](#manual-steps)).

## Codex

The CLI installs with brew **(script)**, and notifies in Ghostty with no config.

### Settings

In `~/.codex/config.toml` **(script)**:

- **Model.** `gpt-6.2-sol` at high effort, with concise output.
- **Permissions.** No prompts in the workspace; anything else goes to a reviewer agent. The sandbox has no network unless you set it under `[sandbox_workspace_write]`.
- **Status line.** Model and effort, directory, branch, and context used.
- **Skills.** Codex sees each skill's description, not only its name, so it can pick the right one.
- **Trusted folders.** `~/Dev` and each git repo in it, as for [Claude Code](#settings). A repo you marked untrusted stays untrusted.
- **Rewrite.** Needs yq 4.54.1 or later. The step leaves the file alone if yq would change another value or drop a full-line comment.

On macOS the file also gets the ChatGPT app's `[desktop]` settings **(script)**.

**Subagents (script).** [`codex/subagent-hook.sh`](./codex/subagent-hook.sh), added to `~/.codex/hooks.json`, starts an Astra session's subagents on Sol at the session's effort, unless the agent names a model. Under any other model they keep that model. Codex runs it only after you trust it in `/hooks` (see [Manual steps](#manual-steps)).

**Manager hook (script).** The same as in [Claude Code](#settings), added to `~/.codex/hooks.json` for two events. Each needs its own trust in `/hooks`.

## Antigravity

Google's [Antigravity](https://antigravity.google/) runs on your Google AI subscription. The `agy` CLI installs with brew on both OSes, and on macOS so does the Antigravity app **(script)**. On Ubuntu, the app on the laptop can open the desktop over SSH. Brew updates both, so `agy update` isn't needed.

### Settings

- **Defaults.** `agy` starts in auto mode, which runs commands in its sandbox. The script leaves the mode at `agy`'s default, since `agy` drops a setting equal to its default.
- **Model (script).** Gemini Neon at high effort. Your own model is kept.
- **Settings (script).** In `~/.gemini/antigravity-cli/settings.json`: notifications on, feedback surveys off, context and quota usage around the prompt, and `~/Dev` and its git repos trusted, as for [Claude Code](#settings). Entries you add stay.
- **Permissions (script).** `agy`, in a terminal and in T3 Code, writes anywhere in your home folder and the temp directories (`/tmp`, `/var/tmp`, `/dev/shm`, and macOS's per-user one) and runs any command without asking, pushes and `ssh` included. It still asks before `sudo`, `git push --force`, and editing files in `~/.ssh`, which catches slips only: a command worded another way gets past all three. The `antigravity` step adds the rules to the `settings.json` above and to T3 Code's profile, `~/.t3/userdata/providers/antigravity/<id>/config/config.json`. Rules you add there stay. The council's Gemini reviewer can't change your repo or home folder, apart from caches, as long as you add no write rules to `~/.gemini/config/config.json`, which `agy`'s `/permissions` calls **Shared**. The Antigravity app keeps its own rules in **Settings → Permissions**.
- **Instructions and skills.** `agy` reads [`~/.gemini/AGENTS.md`](#user-level-instructions) and the skills in `~/.gemini/config/skills` (and `~/.agents/skills`).
- **Sandbox (script).** On Ubuntu, AppArmor stops programs making the user namespaces `agy`'s sandbox needs, so without help auto mode is off and the [code review council's](./skills/engineering/code-review/references/council.md) Gemini member can't run. The script adds the profile `/etc/apparmor.d/antigravity-cli`, which lets `agy`'s binary alone make them.
- **Reviewer hook (script).** [`antigravity/reviewer-hook.sh`](./antigravity/reviewer-hook.sh), added to `~/.gemini/config/hooks.json`, runs before every tool call and does nothing outside a council review. In the council's Gemini member, it keeps commands in `agy`'s sandbox and allows only reading files and running commands. Your own hooks stay.
- **Managers (script).** T3 Code's `agy` doesn't run your hooks, so the line in [`antigravity/GEMINI.md`](./antigravity/GEMINI.md), added to `~/.gemini/GEMINI.md`, tells an `agy` agent that is a [manager](#hq) to ask `hq` for what changed. Your own rules there stay.

### Logins

`agy` keeps its login in the keyring, or over SSH in `~/.gemini/antigravity-cli/antigravity-oauth-token`, so on Ubuntu sign in over SSH. The app shares the CLI's login. T3 Code signs in to Antigravity on its own; see [T3 Code](#t3-code).

## T3 Code

[T3 Code](https://t3.codes/) runs the `claude`, `codex`, and `agy` CLIs, so their settings and skills apply there. Your [instructions](#user-level-instructions) tell agents to start T3 Code child agents in auto mode, since an Antigravity child can otherwise start in auto-accept-edits, which asks before every command. The `t3-code` cask auto-updates, and a LaunchAgent opens T3 Code at login with telemetry off **(script)**.

### Mobile

The phone app reaches the laptop through **T3 Connect**, which needs the laptop on, awake, and running T3 Code.

1. Install the phone app ([iOS](https://apps.apple.com/us/app/t3-code-remote-claude-more/id6787819824), or **T3 Code** by T3 Tools on Google Play).
2. In T3 Code, **Settings → Connections**: sign in to T3 Connect, turn it on for the local environment, and turn on **Publish agent activity**.
3. Sign in on the phone and choose the laptop.
4. In the phone app, turn on **Settings → Notifications → Device Notifications**.
5. Optional: turn on **Live Activity Updates** (iOS) or **Ongoing Agent Activity** (Android).
6. Keep the laptop awake with Amphetamine or `caffeinate -i`.

### App settings

Merged into `~/.t3/userdata/settings.json` and `client-settings.json` **(script)**:

- New threads use Claude Opus 5.6 at high effort, in auto mode, each in a worktree under `~/.t3/worktrees`. Your own model or effort is kept.
- T3 Code has no setting for each provider's default model. A new **Codex** thread starts on T3 Code's own default, so pick GPT-6.2 Sol at high effort once and T3 Code remembers it. A new **Antigravity** thread starts on `agy`'s default model, which is Gemini Neon at high effort.
- A **Claude Backup** provider runs Claude Code on the backup account's `~/.claude-backup`, beside T3 Code's own **Claude**, which uses `~/.claude`. `claude-use` picks which one new threads use; see [Two accounts](#two-accounts).
- The **Antigravity** provider is on, unless you turn it off. T3 Code runs `agy` in a profile of its own, linking your `~/.gemini/AGENTS.md`, `~/.gemini/GEMINI.md`, and `~/.gemini/config/skills` into it, and signs in to Antigravity in **Settings**, apart from `agy`. Its agents get [`agy`'s permissions](#settings-2).
- On Ubuntu, every thread gets [hq](#hq)'s tools, unless you turn them off in **Settings**.
- Worktree setup actions that existed when the script ran block the agent; a later one needs `"async": false`.
- T3 removes its worktrees 30 days after last activity, 15 after settling, after merge, or when their last thread is deleted, skipping ones in use or with uncommitted or untracked files. Ignored files such as `.env` go too, unless **Settings → Storage → Keep worktrees with local changes** is **Any local files**.
- Projects auto-pull, threads settle after 10 idle days, and PRs squash-merge with agent credits removed, concise titles, and bullet-point descriptions.

### Fresh checkouts

T3 starts each new worktree from origin's tip. It fetches the base branch first, or uses the local branch when origin lacks it. Offline, or when the fetch fails, a new worktree thread fails rather than branching locally. This is T3's default, which the script doesn't set.

Auto-pull fast-forwards a project's main checkout only while it's on the default branch with an upstream, and has no changed or untracked files and no local commits. Otherwise T3 skips the pull without saying so.

`--status` reports a setting or project override that turns either off, and how to turn it back on.

## hq

Runs the agents of your managers, on Ubuntu **(script)**. A manager is a T3 Code thread you talk to about one area of a project. It plans with you, sends agents to do the work, and comes back when it needs you or when something is done. [Try it](./skills/EXAMPLES.md#a-manager-for-one-area).

- **Managers.** Type `/manager camera` in a T3 Code thread on the desktop. The thread is renamed and pinned, and the panel opens beside it. Use one per area, and as many as you like. `/manager off` turns it off and keeps its rules and notes. `/manager delete` deletes everything of its own after asking you once, and never merged code. In any other thread, say "give this to the camera manager".
- **Work.** One agent builds and tests a change, and a model of another company reviews it. A critical or big change gets two reviewers of two other companies. Agents that only read, such as reviewers, get no worktree of their own. Bugs go back to an agent, for at most three rounds. The [skills](#skills) work as in any other thread, but agents do the commands, research, building, testing and review.
- **Getting it in.** As the "Delivery" section of the repo's `AGENTS.md` says, and as you confirmed once, `hq` merges into the development branch or opens a pull request. On a pull request it sends failed checks and comments back to an agent, and tells you when it's ready. It merges one only if you say so. "Just review pull request 12", "go on with my branch" and "don't publish it" work too. Code that others wrote runs only after your yes, and code from a fork never.
- **Bigger checks.** After 2 hours or 20 finished requests, one agent runs all of the project's tests while another reads what merged as a whole. Where merging deploys, all tests run first and the manager asks you.
- **Panel.** `https://<machine>.<tailnet>.ts.net:8444`, on any device on the tailnet, and never on the internet. It is only for looking, so it has no password.
- **Rules.** Say "from now on, never touch the old camera" in a manager's thread. It answers "Saved as a rule: …", and gets your words again with every message. A rule for every thread belongs in `AGENTS.md`.
- **Models.** [`hq/models.json`](./hq/hq/models.json) says which model does which job, best first. At most 16 agents work for one manager.
- **Sign-in.** `hq` works in T3 Code with the permissions of an Auto thread, so set a manager's thread to **Auto**, not full access. The sign-in lasts 30 days. Your phone gets an [alert](../README.md#notifications) 5 days before it ends; then run `hq sign-in`.
- **Your folders.** `hq` works in a copy of its own of each project, in `~/.local/share/hq/projects`. It fetches from `origin` and pushes there, and touches nothing of yours.
- **Service.** `systemctl --user status hq`; `journalctl --user -u hq` has its log. Your phone gets an alert when it stops.
- **Backups.** Its records are in `~/.local/share/hq/hq.db`. A checked copy is made in `backups` there each night, and the last two are kept. To go back to one:

  ```sh
  systemctl --user stop hq
  hq restore ~/.local/share/hq/backups/<file>
  systemctl --user start hq
  ```

  New tickets then count from 10,000 higher, so no number is used twice.

## Privacy

Turn off training by hand:

- **Claude.** [claude.ai → Settings → Privacy](https://claude.ai/settings/data-privacy-controls).
- **ChatGPT and Codex.** **Settings → Data controls → Improve the model for everyone**, and **Include environments** on chatgpt.com/codex.
- **Antigravity.** In `agy`, run `/config` and turn off **Enable Telemetry**. Google saves it with your account, so once covers every machine.
- Don't rate replies: a rating sends the whole conversation.

The script turns off Claude Code's error reporting, surveys, and feedback, Codex's analytics and feedback, and T3 Code's telemetry **(script)**. Claude Code's usage telemetry stays on, since features need its [feature flags](https://code.claude.com/docs/en/env-vars#features-that-need-feature-flag-fetching).

## User-level instructions

[`user-instructions.md`](./user-instructions.md) is copied to `~/.claude/CLAUDE.md`, `~/.claude-backup/CLAUDE.md`, `~/.codex/AGENTS.md`, and `~/.gemini/AGENTS.md` **(script)**. Edit the repo copy and re-run `bash setup.sh claude-code codex antigravity`.

## Skills

[`skills`](./skills/README.md) has 13, to build, deliver, review, find out, clean up and think. [The examples](./skills/EXAMPLES.md) show how to ask for each.

The `skills` step copies each into `~/.agents/skills` and links it from `~/.claude/skills`, `~/.claude-backup/skills`, and `~/.gemini/config/skills` **(script)**, deleting every other entry in them except dot-entries and Claude Code's `synced`. `--status` lists what it would delete. Edit skills in the repo and re-run the step. `code-review` replaces Claude Code's bundled one, and can ask reviewers from other companies. Outside T3 Code sign in to each selected CLI (`claude`, `codex` or `agy`).

## Ubuntu

The same steps, without computer use. The `codex` step installs `bubblewrap` and, if needed, loads AppArmor's bwrap profile **(script)**; test with `codex sandbox -- /bin/true`. The `claude-code` step installs `bubblewrap` and `socat` for Claude Code's sandbox and, if the sandbox can't start, adds rules to `/etc/apparmor.d/local` that let its helper make a user namespace **(script)**. Any program in `~/.local/share/claude/versions` gets the same exception. Check with `bash setup.sh claude-code --status`. The `antigravity` step adds an AppArmor profile so `agy`'s sandbox can start **(script)**; see [Settings](#settings-2). Codex keeps MCP OAuth tokens in `~/.codex/.credentials.json`, readable only by you, since the keyring is locked over SSH **(script)**.

### Notifications over SSH

Notifications travel over SSH to Ghostty on the laptop. The script sets Claude Code's channel to `ghostty` and Codex's to `osc9` unless you set your own **(script)**.

### T3 Code on Ubuntu

One T3 Code server runs as a service, so the laptop and phone share it. Never start a second one on the same data.

- **Service (script).** The `t3` CLI and a service on loopback port 3773, started at boot, telemetry off. `systemctl --user status t3code`; log in `~/.t3/userdata/logs/boot-service.log`.
- **Memory (script).** The script runs `t3 service protect --yes` after asking, since the command needs sudo. The command reserves memory for the server, SSH, and Tailscale, and has the out-of-memory killer pick agents first. `t3 service status` shows it, and `t3 service protect --undo` removes it. Agents share 35% of the memory with `claude` and `codex` sessions from a terminal; see [Heavy commands](../README.md#heavy-commands).
- While another server runs, such as the desktop app's own before the script turns it off, the script leaves the service and its settings alone, and `--status` reports it. Stop it or quit T3 Code, then re-run.
- The service and the desktop app get the same [app settings](#app-settings), and the script asks before restarting the service.
- Agents get the `docker` group after the first reboot. It's root-equivalent.
- **Desktop app (script).** On Ubuntu Desktop, the latest release's `.deb`, checked against the digest GitHub lists, with its own server off so it connects to the service, and telemetry off from the next login. It updates itself, asking for your password.

## Manual steps

`bash setup.sh manual-steps` prints the ones here that aren't done after the rest of the main README's [Manual steps](../README.md#manual-steps), leaving out each it can check is done. `bash setup.sh --status manual-steps` reports those checks.

### macOS

1. **Logins.**
   - Run `claude-main auth login`, then `claude-backup auth login`, signing in with the backup account. `claude-use` picks the one that `claude` and new T3 Code threads use; see [Two accounts](#two-accounts).
   - Sign in to the Claude app, and open T3 Code once.
   - Run `codex login`.
   - Run `agy login`. The Antigravity app shares its login.
   - In T3 Code's **Settings**, sign in to Antigravity. T3 Code keeps this login apart from `agy`'s.
2. **Codex hooks.** In Codex, run `/hooks` and trust the `PreToolUse` hook `~/.codex/hooks/subagent-hook.sh` and the `SessionStart` and `UserPromptSubmit` hooks that run the manager skill's `role-hook.py`. See [Settings](#settings-1).
3. **Notifications.** In **System Settings → Notifications**, allow notifications with the **Persistent** style for:
   - Claude and T3 Code. `manual-steps` opens the ones it can tell aren't set.
   - Any terminal other than Ghostty.
4. **Claude app model.** In the model picker of a new chat, Cowork task, and Code session, pick the latest Opus at **High** effort. The app remembers your last choice.
5. **Claude in Chrome.** See [Browser (Claude in Chrome)](#browser-claude-in-chrome).
6. **Claude Code computer use.** Per project, see [Computer use](#computer-use).
7. **T3 Code phone app.** See [Mobile](#mobile).
8. **Claude phone app.** Install it, sign in, and allow notifications.
9. **Training opt-outs.** See [Privacy](#privacy).
10. **GitHub repositories.** Enable **Allow squash merging** in each, and **Allow auto-merge** if you use it.

### Ubuntu

Over SSH, logins print a link to open on the laptop.

1. **Sudo work.** If setup ran without a terminal, run `bash setup.sh claude-desktop codex antigravity t3-code` from one.
2. **Claude Code.** `claude-main auth login`, then `claude-backup auth login`, signing in with the backup account.
3. **Codex.** Turn on device code login in ChatGPT's **Settings → Security**, then `codex login --device-auth`.
4. **Codex hooks.** In Codex, run `/hooks` and trust the `PreToolUse` hook `~/.codex/hooks/subagent-hook.sh` and the `SessionStart` and `UserPromptSubmit` hooks that run the manager skill's `role-hook.py`. See [Settings](#settings-1).
5. **Antigravity.** Over SSH, run `agy login`, open the link on the laptop, and paste the code it shows.
6. **Claude in Chrome.** At the desktop, see [Browser (Claude in Chrome)](#browser-claude-in-chrome).
7. **T3 Code.** Connect to the [service](#t3-code-on-ubuntu):
   - `t3 connect --headless` (open the link on the laptop), `t3 connect publish`, then `t3 service restart`.
   - On the phone, steps 3 to 5 of [Mobile](#mobile).
   - In the Tailscale admin console, turn on **HTTPS Certificates** under **DNS**.
   - Run `t3 pair --tailscale` and paste the link in T3 Code on the laptop (**Settings → Connections → Add environment**). Don't use T3 Code's SSH connection type, which can start a second server.
   - In T3 Code on the laptop, open the service's **Settings** and sign in to Antigravity. T3 Code keeps this login apart from `agy`'s.
   - After an agent first opens T3 Code's browser, re-run `bash setup.sh t3-code`. If it says the browser needs root, check `~/.local/bin/t3` is yours, then `sudo ~/.local/bin/t3 browser setup`.
   - At the desktop, run `t3 pair` and paste the link in the T3 Code app (**Settings → Connections → Add environment**).
8. **Claude app.** At the desktop, open Claude and sign in. In the model picker of a new chat, Cowork task, and Code session, pick the latest Opus at **High** effort, which the app remembers.

## Check it works

### macOS

- `command -v claude codex agy` prints three paths.
- `claude -p 'say ok'`, `codex exec --skip-git-repo-check 'say ok'`, and `agy -p 'say ok'` answer.
- `bash scripts/test-notification.sh` shows a notification.
- A commit from a T3 Code thread is signed.
- In a scratch repo under `~/Dev`, `claude -w test` starts in a worktree under `~/.worktrees`.
- Claude in Chrome and computer use can read a page or window title.

### Ubuntu

Over SSH from the laptop:

- `command -v claude codex agy t3` prints four paths.
- `claude -p 'say ok'`, `codex exec --skip-git-repo-check 'say ok'`, and `agy -p 'say ok'` answer.
- In tmux, `bash scripts/test-notification.sh` notifies on the laptop.
- After a reboot, `systemctl --user status t3code` is `active (running)`, T3 Code on the laptop reconnects, and an agent can run `docker ps`.

At the desktop, the T3 Code app shows the service's threads, and Claude opens signed in.

### Phone

- A turn on the Ubuntu server ends with a T3 Code push.
- A `/remote-control` session asked to notify you sends a Claude push.

## Maintenance

The `claude-code` step keeps its settings in `~/.claude` and the backup account's `~/.claude-backup`, and fails if `CLAUDE_CONFIG_DIR` points anywhere else. The `codex` step keeps its settings in `~/.codex`, and fails if `CODEX_HOME` points elsewhere. The `antigravity` step keeps its own in `~/.gemini`, and fails if `GEMINI_HOME` points elsewhere.

These apps don't document every key the steps write, and they update often, so the repo assumes the latest version of each and checks the keys instead:

| App | Checked by |
| :- | :- |
| Claude Code | `scripts/check-ai-settings.sh`, which looks for each key in [`scripts/claude-settings-keys.txt`](../scripts/claude-settings-keys.txt) in the installed CLI |
| Codex | `scripts/check-ai-settings.sh`, with `codex doctor` |
| T3 Code | `scripts/check-t3-settings.sh`, against the latest release's settings schema |
| Antigravity CLI | The `antigravity` step's `--status`, which looks for each key it sets in the installed `agy` |
| Claude desktop app, ChatGPT app if installed, and T3 Code app on Ubuntu | Each step's `--status`, which looks for the keys it sets in the installed app |

CI runs both scripts weekly against the latest releases. When one fails or `--status` reports a missing key, fix the step.

After a major update, check the model shows in each app, notifications arrive, `pmset -g assertions` shows keep-awake during a task, and T3 Code starts at login (`launchctl getenv T3CODE_TELEMETRY_ENABLED` prints `false` on macOS; `systemctl --user is-enabled t3code` on Ubuntu).
