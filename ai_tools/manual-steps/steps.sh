# The AI tool steps scripts can't do, as ai_tools/README.md's "Manual steps" lists them. The
# manual-steps step and the main README list them after the rest, through manual-steps/steps.sh.
# lib/manual.sh says how to declare one; the checks are functions in checks.sh. Source it; don't
# run it.
# shellcheck shell=bash

AI_MANUAL_DOC="$DOTFILES_DIR/ai_tools/README.md"

# ai_manual_steps [<group>]: adds the steps to the list. With a group, such as "AI tools", they go
# under it, after the rest, and leave out what the rest already cover.
ai_manual_steps() {
    # Links in the steps point from it; manual_step records it
    # shellcheck disable=SC2034 # lib/manual.sh reads it
    local MANUAL_DOC="$AI_MANUAL_DOC" group="${1:-}"

    [ -z "$group" ] || manual_group macos "**$group**"
    manual_step macos logins <<'MD'
**Logins.**
MD
    manual_step macos claude-login --parent logins --bullet --elsewhere \
        --check claude_signed_in "Signed in to both Claude Code accounts" <<'MD'
Run `claude-main auth login`, then `claude-backup auth login`, signing in with the backup account. `claude-use` picks the one that `claude` and new T3 Code threads use; see [Two accounts](#two-accounts).
MD
    manual_step macos app-logins --parent logins --bullet <<'MD'
Sign in to the Claude app, and open T3 Code once.
MD
    manual_step macos codex-login --parent logins --bullet --elsewhere \
        --check codex_signed_in "Signed in to Codex" <<'MD'
Run `codex login`.
MD
    manual_step macos antigravity-login --parent logins --bullet --elsewhere \
        --check antigravity_signed_in "Signed in to Antigravity" <<'MD'
Run `agy login`. The Antigravity app shares its login.
MD
    manual_step macos t3-antigravity --parent logins --bullet \
        --check t3_antigravity_signed_in "Signed in to Antigravity in T3 Code" <<'MD'
In T3 Code's **Settings**, sign in to Antigravity. T3 Code keeps this login apart from `agy`'s.
MD
    manual_step macos codex-hooks --check codex_hooks_trusted "Codex's subagent and manager hooks trusted" <<'MD'
**Codex hooks.** In Codex, run `/hooks` and trust the `PreToolUse` hook `~/.codex/hooks/subagent-hook.sh` and the `SessionStart` and `UserPromptSubmit` hooks that run the manager skill's `role-hook.py`. See [Settings](#settings-1).
MD
    manual_step macos notifications <<'MD'
**Notifications.** In **System Settings → Notifications**, allow notifications with the **Persistent** style for:
MD
    manual_step macos app-notifications --parent notifications --bullet --check app_notifications \
        "Claude and T3 Code notifications allowed, with the Persistent style" <<'MD'
Claude and T3 Code. `manual-steps` opens the ones it can tell aren't set.
MD
    manual_step macos other-notifications --parent notifications --bullet <<'MD'
Any terminal other than Ghostty.
MD
    # The app keeps the picker's choice in no file a script can set or read
    manual_step macos claude-app-model <<'MD'
**Claude app model.** In the model picker of a new chat, Cowork task, and Code session, pick the latest Opus at **High** effort. The app remembers your last choice.
MD
    manual_step macos claude-in-chrome \
        --check claude_in_chrome "Claude in Chrome's extension installed, and claude --chrome run" <<'MD'
**Claude in Chrome.** See [Browser (Claude in Chrome)](#browser-claude-in-chrome).
MD
    manual_step macos computer-use <<'MD'
**Claude Code computer use.** Per project, see [Computer use](#computer-use).
MD
    manual_step macos t3-phone <<'MD'
**T3 Code phone app.** See [Mobile](#mobile).
MD
    manual_step macos claude-phone <<'MD'
**Claude phone app.** Install it, sign in, and allow notifications.
MD
    manual_step macos training <<'MD'
**Training opt-outs.** See [Privacy](#privacy).
MD
    manual_step macos github-squash-merge \
        --check github_squash_merge "Squash merging allowed in your GitHub repositories" <<'MD'
**GitHub repositories.** Enable **Allow squash merging** in each, and **Allow auto-merge** if you use it.
MD

    manual_group ubuntu "${group:+**$group.** }Over SSH, logins print a link to open on the laptop."
    manual_step ubuntu sudo-work --check ai_sudo_work_done "The AI tools' sudo changes made" <<'MD'
**Sudo work.** If setup ran without a terminal, run `bash setup.sh claude-desktop codex antigravity t3-code` from one.
MD
    manual_step ubuntu claude-login --elsewhere --check claude_signed_in "Signed in to both Claude Code accounts" <<'MD'
**Claude Code.** `claude-main auth login`, then `claude-backup auth login`, signing in with the backup account.
MD
    manual_step ubuntu codex-login --elsewhere --check codex_signed_in "Signed in to Codex" <<'MD'
**Codex.** Turn on device code login in ChatGPT's **Settings → Security**, then `codex login --device-auth`.
MD
    manual_step ubuntu codex-hooks --check codex_hooks_trusted "Codex's subagent and manager hooks trusted" <<'MD'
**Codex hooks.** In Codex, run `/hooks` and trust the `PreToolUse` hook `~/.codex/hooks/subagent-hook.sh` and the `SessionStart` and `UserPromptSubmit` hooks that run the manager skill's `role-hook.py`. See [Settings](#settings-1).
MD
    manual_step ubuntu antigravity-login --elsewhere --check antigravity_signed_in "Signed in to Antigravity" <<'MD'
**Antigravity.** Over SSH, run `agy login`, open the link on the laptop, and paste the code it shows.
MD
    manual_step ubuntu claude-in-chrome \
        --check claude_in_chrome "Claude in Chrome's extension installed, and claude --chrome run" <<'MD'
**Claude in Chrome.** At the desktop, see [Browser (Claude in Chrome)](#browser-claude-in-chrome).
MD
    manual_step ubuntu t3-code <<'MD'
**T3 Code.** Connect to the [service](#t3-code-on-ubuntu):
MD
    manual_step ubuntu t3-connect --parent t3-code --bullet --elsewhere \
        --check t3_connect_linked "T3 Connect linked and publishing agent activity" <<'MD'
`t3 connect --headless` (open the link on the laptop), `t3 connect publish`, then `t3 service restart`.
MD
    manual_step ubuntu t3-phone --parent t3-code --bullet \
        --check t3_phone_connected "T3 Code's phone app connected" <<'MD'
On the phone, steps 3 to 5 of [Mobile](#mobile).
MD
    # The rest's Tailscale step covers it
    [ -n "$group" ] || manual_step ubuntu tailscale-https --parent t3-code --bullet \
        --check tailscale_https_on "Tailscale HTTPS certificates on" <<'MD'
In the Tailscale admin console, turn on **HTTPS Certificates** under **DNS**.
MD
    manual_step ubuntu t3-mac-paired --parent t3-code --bullet \
        --check t3_mac_paired "T3 Code on the laptop paired with the service" <<'MD'
Run `t3 pair --tailscale` and paste the link in T3 Code on the laptop (**Settings → Connections → Add environment**). Don't use T3 Code's SSH connection type, which can start a second server.
MD
    manual_step ubuntu t3-antigravity --parent t3-code --bullet \
        --check t3_antigravity_signed_in "Signed in to Antigravity in T3 Code" <<'MD'
In T3 Code on the laptop, open the service's **Settings** and sign in to Antigravity. T3 Code keeps this login apart from `agy`'s.
MD
    manual_step ubuntu t3-browser --parent t3-code --bullet --elsewhere \
        --check t3_browser_ready "T3 Code's browser can run in Chrome's sandbox" <<'MD'
After an agent first opens T3 Code's browser, re-run `bash setup.sh t3-code`. If it says the browser needs root, check `~/.local/bin/t3` is yours, then `sudo ~/.local/bin/t3 browser setup`.
MD
    manual_step ubuntu t3-desktop-paired --parent t3-code --bullet \
        --check t3_desktop_paired "T3 Code's desktop app paired with the service" <<'MD'
At the desktop, run `t3 pair` and paste the link in the T3 Code app (**Settings → Connections → Add environment**).
MD
    manual_step ubuntu claude-app <<'MD'
**Claude app.** At the desktop, open Claude and sign in. In the model picker of a new chat, Cowork task, and Code session, pick the latest Opus at **High** effort, which the app remembers.
MD
}
