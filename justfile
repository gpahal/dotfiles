# just's default sh -cu ignores a failure before ; or | within a recipe line.
set shell := ["bash", "-euo", "pipefail", "-c"]

# List recipes
default:
    @just --list

# Lint scripts, check bash 3.2 compatibility, docs, skills, and Claude settings keys
check: lint parse

# Run shellcheck, the bash 4 feature check, and the docs, skills, and Claude settings keys checks
lint:
    #!/bin/bash
    set -euo pipefail
    tmp="$(mktemp -d)"
    trap 'kill $(jobs -p) 2> /dev/null || true; rm -rf "$tmp"' EXIT
    # Reserve a slot per concurrent check. Never pass zero (unlimited) to xargs.
    case "${HEAVY_CPUS-4}" in '' | 0* | *[!0-9]*) echo 'HEAVY_CPUS must be a positive integer' >&2; exit 1 ;; esac
    failed=0
    checks=()
    for check in docs skills claude-keys; do
        if [ "${HEAVY_CPUS-4}" -le 3 ]; then
            bash "scripts/check-$check.sh" || failed=1
        else
            bash "scripts/check-$check.sh" > "$tmp/$check" 2>&1 &
            checks+=("$!")
        fi
    done
    files="$tmp/files"
    bash scripts/list-scripts.sh > "$files"
    # One job per physical core: more is slower
    if [ "$(uname -s)" == Darwin ]; then
        cores="$(sysctl -n hw.physicalcpu 2> /dev/null || true)"
    else
        cores="$( (lscpu -p=socket,core | grep -v '^#' | sort -u | wc -l | tr -d ' ') 2> /dev/null || true)"
    fi
    case "$cores" in '' | 0 | *[!0-9]*) cores="$(getconf _NPROCESSORS_ONLN)" ;; esac
    if [ -n "${HEAVY_CPUS:-}" ]; then
        slots=$((HEAVY_CPUS - ${#checks[@]}))
        [ "$cores" -le "$slots" ] || cores="$slots"
    fi
    xargs -0 -n 8 -P "$cores" shellcheck < "$files"
    bad="$(xargs -0 grep -nE '\b(mapfile|readarray|coproc)\b|\b(declare|local|typeset) +-[a-zA-Z]*[Ang]|\[\[ -v |(\btest|\[) +-v |\$\{[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?(\^|,)|\$\{[A-Za-z_][A-Za-z0-9_]*\[-[0-9]|\$\{[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?@[QEPAaUuLK]\}|&>>|;;&|(^|[^;]);&([[:space:]]|$)|\|&|\bwait +-n\b|\bEPOCH(SECONDS|REALTIME)\b|\$\{?BASHPID\b|\bprintf .*%\([^)]*\)T|(^|[^$])\{[A-Za-z_][A-Za-z0-9_]*\}[<>]|\bshopt .*\b(globstar|lastpipe)\b' /dev/null < "$files")" || true
    [ -z "$bad" ] || { printf '%s\n' "$bad" "These need bash 4; the scripts target /bin/bash 3.2." >&2; exit 1; }
    for pid in ${checks[@]+"${checks[@]}"}; do
        wait "$pid" || failed=1
    done
    for check in docs skills claude-keys; do
        if [ -f "$tmp/$check" ]; then cat "$tmp/$check" >&2; fi
    done
    exit "$failed"

# Check the zsh files' syntax, and on macOS the scripts' syntax under /bin/bash 3.2
parse:
    #!/bin/bash
    set -euo pipefail
    if [ "$(uname -s)" == Darwin ]; then
        bash scripts/list-scripts.sh | xargs -0 -n 1 /bin/bash -n
    fi
    for f in zsh/*.zsh; do zsh -n "$f"; done

# Run all tests, or the named ones, under /bin/bash (3.2 on macOS)
[positional-arguments]
test *tests:
    /bin/bash tests/run.sh "$@"

# Run a full setup in a throwaway OrbStack Ubuntu machine
test-ubuntu:
    bash scripts/test-ubuntu.sh

# Update the versions this repo pins, and list upstream skill commits to port (check: list only)
upgrade-repo mode="":
    @case {{quote(mode)}} in "") bash scripts/upgrade-repo.sh ;; check) bash scripts/upgrade-repo.sh --check ;; *) echo "Usage: just upgrade-repo [check]" >&2; exit 2 ;; esac

# Copy changed installed configs back into the repo (dry-run: list only)
copy-back mode="":
    @case {{quote(mode)}} in "") bash scripts/copy-back.sh ;; dry-run) bash scripts/copy-back.sh --dry-run ;; *) echo "Usage: just copy-back [dry-run]" >&2; exit 2 ;; esac

# List build and download caches with their sizes, then clear them (dry-run: list only)
clean-caches mode="":
    @case {{quote(mode)}} in "") bash scripts/clean-caches.sh ;; dry-run) bash scripts/clean-caches.sh --dry-run ;; *) echo "Usage: just clean-caches [dry-run]" >&2; exit 2 ;; esac

# Run setup.sh: all steps, or the named steps and groups, such as ai
[positional-arguments]
setup *steps:
    bash setup.sh "$@"

# Update everything installed, with this checkout's Brewfile and plugin pins
upgrade:
    bash scripts/upgrade.sh

# Update only the AI tools
upgrade-ai-tools:
    bash scripts/upgrade.sh ai-tools

# Report setup status; exits 1 on failure, 3 on attention
status:
    bash setup.sh --status

# Write the READMEs' Manual steps lists from manual-steps/steps.sh and ai_tools/manual-steps/steps.sh
manual-steps-doc:
    bash scripts/manual-steps-doc.sh

# Sign git commits and tags with an SSH key
git-signing:
    bash git/setup-signing.sh

# Turn on Touch ID for sudo on macOS
touch-id:
    bash macos/setup-touch-id-sudo.sh

# Load the NuPhy keyboard's backup in nuphy/ through NuPhy IO (export: save new exports there)
keyboard mode="import":
    bash nuphy/setup.sh {{quote(mode)}}

# Point the monitor at the machine the USB switch serves (no arguments: list devices and codes)
[positional-arguments]
monitor-input *args:
    bash monitor-input/setup.sh "$@"

# Send the Ubuntu alerts to this machine's ntfy server (test: fire test events)
alerts mode="":
    @case {{quote(mode)}} in "") bash ubuntu/setup-alerts.sh ;; test) bash ubuntu/setup-alerts.sh --test ;; *) echo "Usage: just alerts [test]" >&2; exit 2 ;; esac

# Create ntfy's users and tokens on Ubuntu, and print the tokens (--rotate <label>, --change-pass)
[positional-arguments]
ntfy-user *args:
    bash ntfy/setup-user.sh "$@"

# Save this Mac's ntfy token, so it shows the desktop server's notifications (default server: desktop)
[positional-arguments]
ntfy-device *args:
    bash ntfy/setup-device.sh "$@"

# Add an SSH host block to ~/.ssh/config
ssh-host alias hostname="":
    bash ssh/add-host.sh {{quote(alias)}} {{quote(hostname)}}

# Bring a GitHub repo's settings to the standard (default: this directory's repo; --check: report only)
[no-cd]
[positional-arguments]
github-repo *args:
    bash {{quote(justfile_directory() / "github/setup-repo.sh")}} "$@"
