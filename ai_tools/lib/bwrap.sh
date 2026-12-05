# shellcheck shell=bash

# Ubuntu's AppArmor restriction on user namespaces, which Codex's and Claude Code's sandboxes meet
# through bubblewrap. Ubuntu's bwrap-userns-restrict profile lets bwrap create a user namespace,
# and stacks what bwrap runs under its unpriv_bwrap profile, which denies every capability.

BWRAP_PROFILE=/etc/apparmor.d/bwrap-userns-restrict
USERNS_RESTRICT_SYSCTL=/proc/sys/kernel/apparmor_restrict_unprivileged_userns

bwrap_works() {
    bwrap --unshare-all --ro-bind / / /bin/true &>/dev/null
}

userns_restricted() {
    [ "$(cat "$USERNS_RESTRICT_SYSCTL" 2>/dev/null)" == "1" ]
}

# bwrap_profile_can_fix <what fails> <command that shows it>: fails, saying why, unless the
# restriction is on and Ubuntu's profile is there to load
bwrap_profile_can_fix() {
    if ! userns_restricted; then
        echo "  $1, and AppArmor's user namespace restriction isn't the" >&2
        echo "  cause. Check: $2" >&2
        return 1
    fi
    if [ ! -f "$BWRAP_PROFILE" ]; then
        echo "  bwrap needs AppArmor's $BWRAP_PROFILE, which is missing. Reinstall the" >&2
        echo "  apparmor package that provides it, restoring its deleted config files:" >&2
        echo "  sudo apt-get install --reinstall -o Dpkg::Options::=--force-confmiss apparmor" >&2
        return 1
    fi
}
