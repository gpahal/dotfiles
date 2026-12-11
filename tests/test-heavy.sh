#!/bin/bash

# heavy: who starts and who waits, what a job gets, and what it says when it's killed or can't be
# capped. Then the heavy step: the memory caps it loads on Ubuntu.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

HEAVY="$REPO_DIR/heavy/bin/heavy"
GIB=1073741824
# A 60 GiB budget on 8 CPUs, so a job with no flags gets 15 GiB and 2 CPUs
export HEAVY_DIR="$SANDBOX/heavy" HEAVY_TOTAL_MEM=$((100 * GIB)) HEAVY_TOTAL_CPUS=8 HEAVY_POLL=0.1
export HEAVY_DOCKER_STAT="$SANDBOX/docker.stat"
marks="$SANDBOX/marks"
mkdir "$marks"

# Neither on the machine: the job runs unpinned and uncapped, as on macOS
hide systemd-run taskset

# shellcheck disable=SC2016 # expanded by the job's shell
assert_exit 7 "$HEAVY" -- sh -c 'echo "$HEAVY_CPUS $HEAVY_MEM $OMP_NUM_THREADS ${HEAVY_JOB:+in a job}"; exit 7'
assert_eq "2 $((15 * GIB)) 2 in a job" "$RUN_OUTPUT" "what a job with no flags gets"
# shellcheck disable=SC2016
assert_eq "5" "$(OMP_NUM_THREADS=5 "$HEAVY" -- sh -c 'echo "$OMP_NUM_THREADS"')" "a worker count already set"
assert_eq "piped" "$(echo piped | "$HEAVY" -- cat)" "the job's stdin"

assert_exit 2 "$HEAVY" --mem 61G -- touch "$marks/too-big"
assert_contains "$RUN_OUTPUT" "more than the whole heavy budget, 60.0G"
assert_exit 2 "$HEAVY" --cpus 9 -- touch "$marks/too-big"
[ ! -e "$marks/too-big" ] || fail "a job over the budget ran"

# heavy inside a job runs its command at once, though the outer job holds the whole budget
assert_exit 0 "$HEAVY" --mem 60G -- "$HEAVY" --mem 60G -- echo nested
assert_eq "nested" "$RUN_OUTPUT" "heavy inside a heavy job"

# Jobs start in the order they asked: the third fits beside the first, but waits behind the second
waiting() {
    [ "$("$HEAVY" status | grep -c '^waiting')" -eq "$1" ]
}
running() {
    [ "$("$HEAVY" status | grep -c '^running')" -eq "$1" ]
}
"$HEAVY" --mem 40G -- sh -c "touch '$marks/first'; while [ ! -e '$marks/release' ]; do sleep 0.1; done" &
wait_for test -e "$marks/first" || fail "the first job didn't start"
"$HEAVY" --mem 30G -- touch "$marks/second" 2> "$SANDBOX/second.err" &
wait_for waiting 1 || fail "the second job didn't join the line"
"$HEAVY" --mem 10G -- touch "$marks/third" 2> /dev/null &
wait_for waiting 2 || fail "the third job didn't join the line"
wait_for grep -q "waiting for 30.0G and 2 CPUs: 1 running, 0 ahead" "$SANDBOX/second.err" ||
    fail "the second job didn't say what it waits for: $(cat "$SANDBOX/second.err")"
[ ! -e "$marks/second" ] && [ ! -e "$marks/third" ] || fail "a job started with no room, or out of turn"
assert_contains "$("$HEAVY" status)" "Reserved: 40.0G and 2 CPUs"
touch "$marks/release"
wait
[ -e "$marks/second" ] && [ -e "$marks/third" ] || fail "the waiting jobs didn't run once there was room"
assert_contains "$("$HEAVY" status)" "No jobs."

# A job killed while it waits leaves the line
"$HEAVY" --mem 60G -- sleep 30 2> /dev/null &
holder=$!
wait_for running 1 || fail "the job holding the budget didn't start"
"$HEAVY" -- true 2> /dev/null &
waiter=$!
wait_for waiting 1 || fail "the job didn't join the line"
kill -TERM "$waiter"
wait "$waiter" 2> /dev/null || true
wait_for waiting 0 || fail "a job killed while waiting stayed in line"
# The job's sleep is heavy's child, and ends the job once killed
pkill_children() {
    local child
    for child in $(ps -o pid= -o ppid= | awk -v p="$1" '$2 == p { print $1 }'); do
        kill "$child" 2> /dev/null || true
    done
}
pkill_children "$holder"
wait "$holder" 2> /dev/null || true
assert_contains "$("$HEAVY" status)" "No jobs."

# A job whose beat stopped, as after kill -9, is dropped, and the next one starts
mkdir -p "$HEAVY_DIR/run/0000000001"
printf 'mem=%s\ncpus=8\nsince=0\ncmd=dead\n' $((60 * GIB)) > "$HEAVY_DIR/run/0000000001/job"
echo $(($(date +%s) - 100)) > "$HEAVY_DIR/beat/0000000001"
assert_exit 0 "$HEAVY" -- echo after-dead
assert_eq "after-dead" "$RUN_OUTPUT" "a job behind a dead one"

# Docker's containers come out of the same budget: what they can't give back, anon and shmem
printf 'anon %s\nfile %s\nshmem %s\n' $((40 * GIB)) $((50 * GIB)) $((10 * GIB)) > "$HEAVY_DOCKER_STAT"
"$HEAVY" -- touch "$marks/beside-docker" 2> /dev/null &
wait_for waiting 1 || fail "the job didn't join the line"
sleep 0.5
[ ! -e "$marks/beside-docker" ] || fail "a job started in memory Docker's containers hold"
assert_contains "$("$HEAVY" status)" "Docker's containers: 50.0G"
printf 'anon %s\nfile %s\n' $((40 * GIB)) $((50 * GIB)) > "$HEAVY_DOCKER_STAT"
wait
[ -e "$marks/beside-docker" ] || fail "the job didn't start once Docker's containers shrank"
rm -f "$HEAVY_DOCKER_STAT"

# With systemd and taskset: a scope in heavy.slice capped at the reservation, pinned to its CPUs,
# and after a kill for memory, the reason
# shellcheck disable=SC2016 # expanded when the stubs run
stub systemd-run 'while [ "$1" != -- ]; do shift; done; shift; exec "$@"'
# shellcheck disable=SC2016
stub taskset 'shift 2; exec "$@"'
mkdir "$SANDBOX/cgroup"
echo "oom_kill 0" > "$SANDBOX/cgroup/memory.events"
export HEAVY_CGROUP="$SANDBOX/cgroup"
assert_exit 0 "$HEAVY" --mem 2G --cpus 3 -- echo capped
assert_eq "capped" "$RUN_OUTPUT" "a capped job's output"
assert_file_contains "$STUB_LOG" "systemd-run --user --scope --quiet --collect --slice=heavy.slice -p MemoryMax=$((2 * GIB)) -p MemorySwapMax=0 -p OOMPolicy=continue -- taskset -c 0,1,2 $HEAVY __run"
printf 'low 0\noom 3\noom_kill 2\n' > "$SANDBOX/cgroup/memory.events"
# shellcheck disable=SC2016 # expanded by the job's shell
assert_exit 137 "$HEAVY" --mem 2G -- sh -c 'kill -9 $$'
assert_contains "$RUN_OUTPUT" "the kernel killed 2 of this job's processes for memory: it reserved 2.0G. Rerun it with a larger --mem"

# systemd out of reach, as in Codex's sandbox: the job runs, and says only its caller's limits cap it
stub systemd-run 'exit 1'
assert_exit 0 "$HEAVY" -- echo uncapped
assert_contains "$RUN_OUTPUT" "systemd can't be reached from here"
assert_contains "$RUN_OUTPUT" "uncapped"
unset HEAVY_CGROUP

# The step, on Ubuntu. systemd holds a slice's cap once reloaded: the share its file gives of RAM.
units="$SANDBOX/units"
printf 'MemTotal: %s kB\n' $((64 * 1024 * 1024)) > "$SANDBOX/meminfo"
# shellcheck disable=SC2016 # expanded when the stub runs
stub_systemctl_units "$units" 'cap() {
    local percent
    percent="$(sed -n "s/^MemoryMax=\([0-9]*\)%$/\1/p" "$2" 2> /dev/null)"
    [ -z "$percent" ] || echo $((64 * 1024 * 1024 * 1024 / 100 * percent)) > "$dir/$1.max"
}
case "$*" in
    "--user daemon-reload")
        [ ! -e "$dir/reload-fails" ] || exit 1
        cap heavy.slice "$HOME/.config/systemd/user/heavy.slice"
        cap app-t3code.slice "$HOME/.config/systemd/user/app-t3code.slice.d/dotfiles.conf"
        exit 0 ;;
    "--user show -p ControlGroup --value app-t3code.slice") echo /sessions; exit 0 ;;
    "--user show -p MemoryMax -p NeedDaemonReload "*)
        echo "MemoryMax=$(cat "$dir/$7.max" 2> /dev/null || echo infinity)"
        echo "NeedDaemonReload=no"
        exit 0 ;;
esac'
load_script heavy/install.sh
as_os ubuntu
# shellcheck disable=SC2034 # the step reads it
MEMINFO="$SANDBOX/meminfo"
# shellcheck disable=SC2034 # the step reads it
CGROUP_ROOT="$SANDBOX/cgroup"

assert_exit 3 main --status
assert_contains "$RUN_OUTPUT" "missing    Memory caps loaded: heavy's jobs at 60% of RAM (heavy.slice), and agent sessions at 25% (app-t3code.slice)"
# Sessions that hold more than the cap would be killed as it loads, so the step stops before any
# change. What they hold in file cache doesn't count: the kernel takes that back.
mkdir -p "$CGROUP_ROOT/sessions"
printf '%s\n' "anon $((15 * 1024 * 1024 * 1024))" "file $((40 * 1024 * 1024 * 1024))" "shmem 0" > "$CGROUP_ROOT/sessions/memory.stat"
assert_exit 1 main
assert_contains "$RUN_OUTPUT" "Agent sessions hold 15.0 GiB of memory now, and this step caps them at 16.0 GiB"
[ ! -e "$HOME/.local/bin/heavy" ] || fail "the step copied heavy before stopping"
assert_file_not_contains "$STUB_LOG" "daemon-reload"
printf '%s\n' "anon $((2 * 1024 * 1024 * 1024))" "file $((40 * 1024 * 1024 * 1024))" "shmem 0" > "$CGROUP_ROOT/sessions/memory.stat"
assert_idempotent main
assert_contains "$FIRST_OUTPUT" "Loaded the memory caps"
assert_contains "$RUN_OUTPUT" "The memory caps are already loaded"
assert_eq "" "$(cmp "$REPO_DIR/heavy/bin/heavy" "$HOME/.local/bin/heavy" 2>&1)" "the installed heavy"
[ -x "$HOME/.local/bin/heavy" ] || fail "the installed heavy isn't executable"
assert_exit 0 main --status
# heavy and the docker step count the same share as heavy.slice gives
assert_eq "$HEAVY_PERCENT" "$(sed -n 's/^HEAVY_BUDGET_PERCENT=//p' "$HEAVY")" "heavy's budget, against the step's"
assert_eq "$HEAVY_PERCENT%" "$(sed -n 's/^MemoryMax=//p' "$REPO_DIR/docker/docker.slice")" "docker.slice's share"

# A cap something else set, such as a set-property, shows as missing
echo 999 > "$units/app-t3code.slice.max"
assert_exit 3 main --status
assert_contains "$RUN_OUTPUT" "missing    Memory caps loaded"

# No user manager: the files are copied, and the caps load at the next login
rm -f "$units"/*.max
touch "$units/no-user-manager"
assert_exit 0 main
assert_contains "$RUN_OUTPUT" "Couldn't reach your systemd user manager, so the memory caps aren't loaded yet."
assert_not_contains "$(cat "$STUB_LOG")" "daemon-reload"
rm -f "$units/no-user-manager"

# macOS: heavy alone, since there are no cgroups to cap
rm -rf "$HOME/.config" "$HOME/.local"
as_os macos
assert_idempotent main
[ -x "$HOME/.local/bin/heavy" ] || fail "heavy isn't installed on macOS"
[ ! -e "$HOME/.config/systemd" ] || fail "the step copied systemd units on macOS"
assert_not_contains "$FIRST_LOG" "systemctl"
assert_exit 0 main --status
assert_contains "$RUN_OUTPUT" "skipped    Memory caps: macOS has no cgroups"
test_done
