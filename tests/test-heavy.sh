#!/bin/bash

# heavy: who starts and who waits, what a job gets and reserves, a nested heavy that doesn't wait on
# itself, jobs that start at once or outlive heavy, the scope that caps a job or the watch that kills
# one over its memory where there's none, and the kill it reports. Then the heavy step, which loads the caps only when the running sessions fit under
# theirs, and whose shares match docker.slice's and zsh's.

# shellcheck source=lib.sh
source "$(CDPATH='' cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

HEAVY="$REPO_DIR/heavy/bin/heavy"
GIB=1073741824
# A 60 GiB budget on 8 CPUs, so a job with no flags gets 15 GiB and 2 CPUs
export HEAVY_DIR="$SANDBOX/heavy" HEAVY_TOTAL_MEM=$((100 * GIB)) HEAVY_TOTAL_CPUS=8 HEAVY_POLL=0.1
# macOS's budget is a smaller share
[ "$(/usr/bin/uname -s)" != Darwin ] || HEAVY_TOTAL_MEM=$((120 * GIB))
export HEAVY_DOCKER_STAT="$SANDBOX/docker.stat" HEAVY_SESSIONS_CGROUP="$SANDBOX/no-sessions"
export HEAVY_MEMINFO="$SANDBOX/heavy-meminfo"
free_mem() {
    echo "MemAvailable: $(($1 * 1024 * 1024)) kB" > "$HEAVY_MEMINFO"
}
free_mem 100
marks="$SANDBOX/marks"
mkdir "$marks"

# Neither on the machine: the job runs unpinned and uncapped, as on macOS
hide systemd-run taskset

# shellcheck disable=SC2016 # expanded by the job's shell
assert_exit 7 "$HEAVY" -- sh -c 'echo "$HEAVY_CPUS $HEAVY_MEM $OMP_NUM_THREADS ${HEAVY_JOB:+in a job}"; exit 7'
assert_eq "2 $((15 * GIB)) 2 in a job" "$RUN_OUTPUT" "what a job with no flags gets"

# A job over the budget could never start, so it's refused rather than left waiting forever
assert_exit 2 "$HEAVY" --mem 61G -- touch "$marks/too-big"
assert_exit 2 "$HEAVY" --cpus 9 -- touch "$marks/too-big"
[ ! -e "$marks/too-big" ] || fail "a job over the budget ran"

# heavy inside a job runs its command at once, though the outer job holds the whole budget
assert_exit 0 "$HEAVY" --mem 60G -- "$HEAVY" --mem 60G -- echo nested
assert_eq "nested" "$RUN_OUTPUT" "heavy inside a heavy job"
# shellcheck disable=SC2016 # expanded by the nested job
assert_exit 0 env OMP_NUM_THREADS=1 "$HEAVY" --cpus 4 -- "$HEAVY" --cpus 2 -- env CARGO_BUILD_JOBS=8 "$HEAVY" --cpus 8 -- \
    sh -c 'echo "$HEAVY_CPUS $OMP_NUM_THREADS $CARGO_BUILD_JOBS"'
assert_eq "2 1 2" "$RUN_OUTPUT" "nested worker counts"
assert_exit 2 "$HEAVY" -- "$HEAVY" --mem bogus --fits
assert_exit 2 "$HEAVY" -- "$HEAVY" --cpus 9 --fits
assert_exit 2 "$HEAVY" -- "$HEAVY" --mem 61G -- true

# With no scope, a job over its memory is killed with what it started, and one under it isn't.
# The memory is in a child, which the job outlives unless heavy kills both.
use_memory="perl -e '\$x = \"a\" x (100 << 20); sleep 2'; touch '$marks/went-on'"
assert_exit 137 env HEAVY_WATCH=0.2 "$HEAVY" --mem 50M -- sh -c "$use_memory"
assert_contains "$RUN_OUTPUT" "killed this job for memory"
[ ! -e "$marks/went-on" ] || fail "a job over its memory went on"
assert_exit 0 env HEAVY_WATCH=0.2 "$HEAVY" --mem 1G --metrics "$marks/sample" -- sh -c "$use_memory"
jq -e '.source == "sampled" and .peak_bytes > 0' "$marks/sample" > /dev/null || fail "missing sampled peak"

# A job that doesn't fit lets those behind it that do pass, but only for its first ten minutes
waiting() {
    [ "$("$HEAVY" status | grep -c '^waiting')" -eq "$1" ]
}
running() {
    [ "$("$HEAVY" status | grep -c '^running')" -eq "$1" ]
}
"$HEAVY" --mem 40G -- sh -c "touch '$marks/first'; while [ ! -e '$marks/release' ]; do sleep 0.1; done" &
wait_for test -e "$marks/first" || fail "the first job didn't start"
assert_exit 0 "$HEAVY" --mem 10G --fits
assert_exit 1 "$HEAVY" --mem 30G --fits
"$HEAVY" --mem 30G -- touch "$marks/second" 2> /dev/null &
wait_for waiting 1 || fail "the second job didn't join the line"
assert_exit 0 "$HEAVY" --mem 10G --fits
assert_exit 0 "$HEAVY" --mem 10G -- touch "$marks/third"
[ -e "$marks/third" ] && [ ! -e "$marks/second" ] || fail "a small job didn't pass one that has no room"
for job in "$HEAVY_DIR"/queue/*/job; do
    sed "s/^since=.*/since=$(($(date +%s) - 601))/" "$job" > "$SANDBOX/job" && mv "$SANDBOX/job" "$job"
done
assert_exit 1 "$HEAVY" --mem 10G --fits
"$HEAVY" --mem 10G -- touch "$marks/fourth" 2> /dev/null &
wait_for waiting 2 || fail "the fourth job didn't join the line"
sleep 0.5
[ ! -e "$marks/second" ] && [ ! -e "$marks/fourth" ] || fail "a job passed one that has waited long enough"
touch "$marks/release"
wait
[ -e "$marks/second" ] && [ -e "$marks/fourth" ] || fail "the waiting jobs didn't run once there was room"
assert_contains "$("$HEAVY" status)" "No jobs."

# Of the jobs that wait, the one whose command runs shortest starts first, and one with no run on record
# counts as a minute
rm -f "$marks/release"
in_order() {
    echo "[ -e '$marks/release' ] || $2; echo $1 >> '$marks/order'"
}
assert_exit 0 "$HEAVY" -- sh -c "$(in_order slow 'sleep 2')"
assert_exit 0 "$HEAVY" -- sh -c "$(in_order fast true)"
rm "$marks/order"
"$HEAVY" --cpus 8 -- sh -c "touch '$marks/all-cpus'; while [ ! -e '$marks/release' ]; do sleep 0.1; done" &
wait_for test -e "$marks/all-cpus" || fail "the job on every CPU didn't start"
"$HEAVY" --cpus 8 -- sh -c "echo new >> '$marks/order'" 2> /dev/null &
wait_for waiting 1 || fail "the new command didn't join the line"
"$HEAVY" --cpus 8 -- sh -c "$(in_order slow 'sleep 2')" 2> /dev/null &
wait_for waiting 2 || fail "the slow command didn't join the line"
"$HEAVY" --cpus 8 -- sh -c "$(in_order fast true)" 2> /dev/null &
wait_for waiting 3 || fail "the fast command didn't join the line"
touch "$marks/release"
wait
assert_eq "fast slow new" "$(paste -sd ' ' "$marks/order")" "the order jobs start in"

# Beside a running job, one starts only if a tenth of the memory stays free, and what agent sessions
# hold over their share comes out of the budget. The running job counts for what it hasn't used yet.
rm -f "$marks/release"
"$HEAVY" --mem 10G -- sh -c "touch '$marks/beside'; while [ ! -e '$marks/release' ]; do sleep 0.1; done" &
wait_for test -e "$marks/beside" || fail "the job to start beside didn't start"
tenth=$((HEAVY_TOTAL_MEM / GIB / 10))
free_mem $((tenth + 25))
assert_exit 0 "$HEAVY" --mem 14G --fits
assert_exit 1 "$HEAVY" --mem 16G --fits
free_mem 100
mkdir "$SANDBOX/no-sessions"
echo "anon $((HEAVY_TOTAL_MEM / 4 + 20 * GIB))" > "$SANDBOX/no-sessions/memory.stat"
assert_exit 0 "$HEAVY" --mem 30G --fits
assert_exit 1 "$HEAVY" --mem 31G --fits
rm -r "$SANDBOX/no-sessions"
touch "$marks/release"
wait

# Jobs that ask at once each run once, though Ubuntu's mkdir can succeed for several of them
real_mkdir="$(command -v mkdir)"
stub mkdir "case \"\$1\" in -*) exec '$real_mkdir' \"\$@\" ;; esac
'$real_mkdir' \"\$@\" 2> /dev/null || [ -d \"\$1\" ]"
for i in 1 2 3 4 5 6 7 8; do
    "$HEAVY" --mem 1G --cpus 1 -- sh -c "echo ran >> '$marks/at-once-$i'" 2> /dev/null &
done
wait
rm "$STUB_DIR/mkdir"
assert_eq 8 "$(cat "$marks"/at-once-* | grep -c ran)" "jobs that ran of 8 started at once"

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
echo 12345 > "$HEAVY_CGROUP/memory.peak"
assert_exit 0 "$HEAVY" --mem 2G --cpus 3 --metrics "$marks/report" -- echo capped
assert_eq "capped" "$RUN_OUTPUT" "a capped job's output"
assert_file_contains "$STUB_LOG" "systemd-run --user --scope --quiet --collect --slice=heavy.slice -p MemoryMax=$((2 * GIB)) -p MemorySwapMax=0 -p OOMPolicy=continue -- taskset -c 0,1,2 $HEAVY __run"
assert_eq '3 12345 0 false' "$(jq -r '"\(.cpus) \(.peak_bytes) \(.exit) \(tostring | contains("capped"))"' "$marks/report")" "private job metrics"
assert_exit 2 "$HEAVY" --metrics "$marks/report" -- true

# After one run a command reserves half more than its peak, at least 512M, but its cap stays
cat > "$SANDBOX/learn" <<EOF
touch "$marks/learning"
while [ ! -e "$marks/learn-go" ]; do sleep 0.1; done
EOF
touch "$marks/learn-go"
assert_exit 0 "$HEAVY" --mem 40G -- sh "$SANDBOX/learn"
rm "$marks/learn-go" "$marks/learning"
# A garbled line doesn't count, and doesn't start the job past the line
for file in "$HEAVY_DIR"/peaks/* "$HEAVY_DIR"/times/*; do echo 08 >> "$file"; done
: > "$STUB_LOG"
"$HEAVY" --mem 40G -- sh "$SANDBOX/learn" &
wait_for test -e "$marks/learning" || fail "the command with peaks on record didn't start"
assert_contains "$("$HEAVY" status)" "Reserved: 512M"
assert_file_contains "$STUB_LOG" "-p MemoryMax=$((40 * GIB)) "
assert_exit 0 "$HEAVY" --mem 50G --fits
touch "$marks/learn-go"
wait

# A copy that waits reserves by the peak the first one leaves
hold() {
    echo "touch '$marks/$1'; while [ ! -e '$marks/$1-go' ]; do sleep 0.1; done"
}
reserved() {
    grep -qF "Reserved: $1 " <<< "$("$HEAVY" status)"
}
"$HEAVY" --mem 30G -- sh -c "$(hold holder)" &
wait_for test -e "$marks/holder" || fail "the job to hold half the budget didn't start"
cat > "$SANDBOX/copy" <<EOF
"$HEAVY" status > "$marks/copy-status"
$(hold copy)
EOF
"$HEAVY" --mem 30G -- sh "$SANDBOX/copy" &
wait_for test -e "$marks/copy" || fail "the first copy didn't start"
"$HEAVY" --mem 30G -- sh "$SANDBOX/copy" 2> /dev/null &
copy=$!
wait_for waiting 1 || fail "the second copy didn't join the line"
touch "$marks/copy-go"
wait "$copy"
assert_file_contains "$marks/copy-status" "Reserved: 30.5G "
touch "$marks/holder-go"
wait

# A running job comes down to half more than its own peak, but not under what its command reached
# before, which it may again
export HEAVY_BEAT=0.2 HEAVY_SETTLE=1
echo $((10 * GIB)) > "$HEAVY_CGROUP/memory.peak"
hold grower > "$SANDBOX/grower"
touch "$marks/grower-go"
assert_exit 0 "$HEAVY" --mem 40G -- sh "$SANDBOX/grower"
rm "$marks/grower-go"
echo $((2 * GIB)) > "$HEAVY_CGROUP/memory.peak"
"$HEAVY" --mem 40G -- sh "$SANDBOX/grower" &
wait_for reserved 10.0G || fail "a job didn't settle at its command's highest peak"
touch "$marks/grower-go"
wait
"$HEAVY" --mem 40G -- sh -c "$(hold settler)" &
wait_for reserved 40.0G || fail "a new command didn't reserve its --mem"
wait_for reserved 3.0G || fail "a new command's job didn't settle by its own peak"
touch "$marks/settler-go"
wait
unset HEAVY_BEAT HEAVY_SETTLE
echo 12345 > "$HEAVY_CGROUP/memory.peak"

# A job counts for as long as anything in its scope runs, even once heavy is gone
export HEAVY_BEAT=0.2 HEAVY_STALE=1
"$HEAVY" --mem 5G -- sh -c "echo \$\$ > '$marks/outlives'; exec sleep 30" 2> /dev/null &
outlived=$!
wait_for test -s "$marks/outlives" || fail "the job to outlive heavy didn't start"
cp "$marks/outlives" "$HEAVY_CGROUP/cgroup.procs"
kill -9 "$outlived"
wait "$outlived" 2> /dev/null || true
sleep 2.5
running 1 || fail "a job that outlived heavy stopped counting"
kill "$(cat "$marks/outlives")"
: > "$HEAVY_CGROUP/cgroup.procs"
wait_for running 0 || fail "a job that ended after heavy still counts"
# What a finished job leaves running stays listed for its memory, but holds no CPUs
sleep 30 &
left=$!
echo "$left" > "$HEAVY_CGROUP/cgroup.procs"
assert_exit 0 "$HEAVY" --mem 5G --cpus 8 -- true
assert_contains "$RUN_OUTPUT" "left processes running"
sleep 1.5
assert_contains "$("$HEAVY" status)" "left running by: true"
assert_exit 0 "$HEAVY" --mem 60G --cpus 8 --fits
kill "$left"
: > "$HEAVY_CGROUP/cgroup.procs"
wait_for running 0 || fail "what a job left running still counts once it ended"
unset HEAVY_BEAT HEAVY_STALE

printf 'low 0\noom 3\noom_kill 2\n' > "$SANDBOX/cgroup/memory.events"
# shellcheck disable=SC2016 # expanded by the job's shell
assert_exit 137 "$HEAVY" --mem 2G -- sh -c 'kill -9 $$'
assert_contains "$RUN_OUTPUT" "the kernel killed 2 of this job's processes for memory"
# Its peak then says only what the command needs at least, so the rerun reserves its --mem
assert_exit 0 "$HEAVY" --mem 2G -- sh "$SANDBOX/learn"
echo "oom_kill 0" > "$SANDBOX/cgroup/memory.events"
rm "$marks/learn-go" "$marks/learning"
HEAVY_BEAT=0.1 HEAVY_SETTLE=0 "$HEAVY" --mem 40G -- sh "$SANDBOX/learn" &
wait_for test -e "$marks/learning" || fail "the rerun after a memory kill didn't start"
sleep 0.5
reserved 40.0G || fail "the rerun after a memory kill didn't reserve its --mem"
touch "$marks/learn-go"
wait

# systemd out of reach, as in Codex's sandbox: the job still runs
stub systemd-run 'exit 1'
assert_exit 0 "$HEAVY" -- echo uncapped
assert_contains "$RUN_OUTPUT" "uncapped"
# One whose memory can't be read keeps its reservation
stub ps 'exit 1'
HEAVY_WATCH=0.1 HEAVY_SETTLE=0 "$HEAVY" --mem 40G -- sh -c "$(hold unread)" 2> /dev/null &
wait_for test -e "$marks/unread" || fail "the job whose memory can't be read didn't start"
sleep 0.5
reserved 40.0G || fail "a job whose memory can't be read gave its reservation back"
touch "$marks/unread-go"
wait
rm "$STUB_DIR/ps"
unset HEAVY_CGROUP

# heavy status tags slice vs session jobs and counts only in-session reservations against session cap
mkdir -p "$SANDBOX/sessions-cg"
echo $((16 * GIB)) > "$SANDBOX/sessions-cg/memory.max"
printf 'anon %s\nshmem 0\n' $((2 * GIB)) > "$SANDBOX/sessions-cg/memory.stat"
export HEAVY_SESSIONS_CGROUP="$SANDBOX/sessions-cg"
stub systemd-run 'while [ "$1" != -- ]; do shift; done; shift; exec "$@"'
"$HEAVY" --mem 4G --cpus 2 -- sh -c "touch '$marks/slice-up'; while [ ! -e '$marks/scope-done' ]; do sleep 0.1; done" &
wait_for test -e "$marks/slice-up" || fail "the slice job didn't start"
status_out="$("$HEAVY" status)"
assert_contains "$status_out" "Agent sessions: 2.0G of their 16.0G cap (0M reserved in-session)."
grep -qE '^running[[:space:]]+4\.0G[[:space:]]+2 CPUs[[:space:]]+[0-9]+s[[:space:]]+slice[[:space:]]+sh -c' <<< "$status_out" ||
    fail "heavy status didn't report the slice job: $status_out"
grep -qx 'scope=slice' "$HEAVY_DIR"/run/*/job || fail "slice job file didn't record scope=slice"
stub systemd-run 'exit 1'
"$HEAVY" --mem 3G --cpus 1 -- sh -c "touch '$marks/sess-up'; while [ ! -e '$marks/scope-done' ]; do sleep 0.1; done" 2> /dev/null &
wait_for test -e "$marks/sess-up" || fail "the session job didn't start"
status_out="$("$HEAVY" status)"
assert_contains "$status_out" "Reserved: 7.0G and 3 CPUs."
assert_contains "$status_out" "Agent sessions: 2.0G of their 16.0G cap (3.0G reserved in-session)."
grep -qE '^running[[:space:]]+3\.0G[[:space:]]+1 CPUs[[:space:]]+[0-9]+s[[:space:]]+session[[:space:]]+sh -c' <<< "$status_out" ||
    fail "heavy status didn't report the session job: $status_out"
grep -qx 'scope=session' "$HEAVY_DIR"/run/*/job || fail "session job file didn't record scope=session"
# An older job file with no scope= line counts conservatively as in-session
mkdir -p "$HEAVY_DIR/run/0000000099"
printf 'mem=%s\ncpus=1\nsince=%s\ncmd=legacy\n' $((1 * GIB)) "$(date +%s)" > "$HEAVY_DIR/run/0000000099/job"
date +%s > "$HEAVY_DIR/beat/0000000099"
status_out="$("$HEAVY" status)"
assert_contains "$status_out" "Agent sessions: 2.0G of their 16.0G cap (4.0G reserved in-session)."
rm -rf "$HEAVY_DIR/run/0000000099" "$HEAVY_DIR/beat/0000000099"
touch "$marks/scope-done"
wait
export HEAVY_SESSIONS_CGROUP="$SANDBOX/no-sessions"

# A slow systemd probe doesn't block a second job that fits beside the first
# shellcheck disable=SC2016 # expanded when the stub runs
stub systemd-run '
case "$*" in
    *" -- true")
        if mkdir "'"$marks"'/probe-once" 2> /dev/null; then
            while [ ! -e "'"$marks"'/probe-go" ]; do sleep 0.1; done
        fi
        ;;
esac
while [ "$1" != -- ]; do shift; done; shift; exec "$@"
'
"$HEAVY" --mem 4G --cpus 2 -- touch "$marks/probed-first" &
wait_for test -d "$marks/probe-once" || fail "the first job didn't reach the systemd probe"
"$HEAVY" --mem 4G --cpus 2 -- touch "$marks/during-probe" &
wait_for test -e "$marks/during-probe" || { touch "$marks/probe-go"; wait; fail "a slow systemd probe blocked a second fitting job"; }
touch "$marks/probe-go"
wait
[ -e "$marks/probed-first" ] || fail "the first job didn't finish after the probe"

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
        cap t3code-claude-1.scope "$HOME/.config/systemd/user/t3code-.scope.d/dotfiles.conf"
        exit 0 ;;
    "--user show -p ControlGroup --value app-t3code.slice") echo /sessions; exit 0 ;;
    "--user list-units --type=scope "*) echo "t3code-claude-1.scope loaded active running claude"; exit 0 ;;
    "--user is-active --quiet t3code-claude-1.scope") exit 0 ;;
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

# Sessions that hold more than the cap would be killed as it loads, so the step stops before any
# change. What they hold in file cache doesn't count: the kernel takes that back.
mkdir -p "$CGROUP_ROOT/sessions"
printf '%s\n' "anon $((21 * 1024 * 1024 * 1024))" "file $((40 * 1024 * 1024 * 1024))" "shmem 0" > "$CGROUP_ROOT/sessions/memory.stat"
assert_exit 1 main
assert_contains "$RUN_OUTPUT" "Agent sessions hold 21.0 GiB of memory now, and this step caps them at 22.3 GiB"
[ ! -e "$HOME/.local/bin/heavy" ] || fail "the step copied heavy before stopping"
assert_file_not_contains "$STUB_LOG" "daemon-reload"
# So does one session over its own cap, though all of them fit
session="$CGROUP_ROOT/sessions/agents/t3code-claude-1.scope"
mkdir -p "$session"
printf '%s\n' "anon $((12 * 1024 * 1024 * 1024))" "shmem 0" | tee "$session/memory.stat" > "$CGROUP_ROOT/sessions/memory.stat"
assert_exit 1 main
assert_contains "$RUN_OUTPUT" "t3code-claude-1.scope holds 12.0 GiB of memory now"
assert_file_not_contains "$STUB_LOG" "daemon-reload"
printf '%s\n' "anon $((1024 * 1024 * 1024))" "file $((40 * 1024 * 1024 * 1024))" "shmem 0" > "$session/memory.stat"
printf '%s\n' "anon $((2 * 1024 * 1024 * 1024))" "file $((40 * 1024 * 1024 * 1024))" "shmem 0" > "$CGROUP_ROOT/sessions/memory.stat"
assert_exit 0 main
caps_loaded || fail "the caps didn't load once the sessions fit"
echo infinity > "$units/t3code-claude-1.scope.max"
! caps_loaded || fail "a session without its cap passed as capped"
# heavy and the docker step count the same share as heavy.slice gives
assert_eq "$HEAVY_PERCENT" "$(sed -n 's/^HEAVY_BUDGET_PERCENT=//p' "$HEAVY")" "heavy's budget, against the step's"
assert_eq "$HEAVY_PERCENT%" "$(sed -n 's/^MemoryMax=//p' "$REPO_DIR/docker/docker.slice")" "docker.slice's share"
assert_eq "$SESSION_PERCENT%" "$(sed -n 's/^MemoryMax=//p' "$REPO_DIR/heavy/systemd/session.conf")" "a session's share"
assert_file_contains "$REPO_DIR/zsh/functions.zsh" "-p MemoryMax=$SESSION_PERCENT% "
test_done
