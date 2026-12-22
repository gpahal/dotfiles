#!/bin/bash
set -uo pipefail

# Wait on one GitHub pull request, printing one line per event, until a condition holds.
#
#   pr-wait.sh <pr> [--repo owner/name] [--until green|ready|any-change] [--interval <seconds>]
#              [--timeout <seconds>]
#
# <pr> is a PR number or URL. Without --repo, the repo comes from the URL or the checkout.
# --until green (default): the gating checks pass on the head, twice in a row. The gating checks are
#   the base branch's required checks, or every check but the review bots' when none is required.
#   A PR with no check at all after 2 minutes counts as green.
# --until ready: green, Greptile or Macroscope reviewed the head, no review thread is unresolved,
#   and the branch isn't behind its base.
# --until any-change: the first event.
# Events go to stdout, prefixed #<pr>: a gating check failed, the checks finished, a comment,
# review, or thread comment from someone other than the author or the gh user, the merge state
# became BEHIND or DIRTY. The first poll records what exists and reports only what comes after.
# Exit: 0 the condition holds or the PR merged. 1 it needs action: a gating check failed, the branch
# conflicts, the PR closed, ready found unresolved threads or a BEHIND branch, or GitHub failed 10
# polls in a row. 2 bad arguments, an unreadable PR, or another pr-wait already watching it.
# 3 --timeout seconds passed (default 9000, 2.5 hours).
# A lock under ${XDG_STATE_HOME:-~/.local/state}/pr-wait keeps one watcher per PR.

say() { printf '#%s %s\n' "$num" "$1"; }

# Fatal messages go to stdout, so a monitor shows the agent why the watch stopped
die() {
    printf 'pr-wait: %s\n' "$1"
    exit "${2:-2}"
}

usage() {
    sed -n 's/^#   //p' "$0"
    exit 2
}

num="" pr="" repo="" until=green interval=20 timeout=9000
while [ $# -gt 0 ]; do
    case "$1" in
        --repo | --until | --interval | --timeout)
            [ $# -ge 2 ] || die "$1 needs a value"
            case "$1" in
                --repo) repo="$2" ;;
                --until) until="$2" ;;
                --interval) interval="$2" ;;
                --timeout) timeout="$2" ;;
            esac
            shift 2
            ;;
        -h | --help) usage ;;
        -*) die "unknown option $1" ;;
        *)
            [ -z "$pr" ] || die "give one PR, not '$pr' and '$1'"
            pr="$1"
            shift
            ;;
    esac
done
[ -n "$pr" ] || die "missing PR number. Did a variable expand to nothing? Usage: pr-wait.sh <pr> [--repo owner/name]"
case "$until" in green | ready | any-change) ;; *) die "--until is green, ready, or any-change, not '$until'" ;; esac
case "$interval" in '' | *[!0-9]* | 0) die "--interval is a whole number of seconds above 0" ;; esac
case "$timeout" in '' | *[!0-9]*) die "--timeout is a whole number of seconds" ;; esac
case "$pr" in
    https://github.com/*/*/pull/*)
        rest="${pr#https://github.com/}"
        repo="${repo:-${rest%%/pull/*}}"
        num="${rest#*/pull/}"
        num="${num%%[/?#]*}"
        ;;
    *) num="${pr#\#}" ;;
esac
case "$num" in '' | *[!0-9]*) die "'$pr' is not a PR number or PR URL" ;; esac
[ "$num" -gt 0 ] || die "'$pr' is not a PR number or PR URL"
if [ -z "$repo" ]; then
    repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner 2> /dev/null)" ||
        die "no --repo given and the current directory has no GitHub repo"
fi
repo_re='^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'
[[ $repo =~ $repo_re ]] || die "'$repo' is not owner/name"
err="$(gh pr view "$num" -R "$repo" --json number 2>&1 > /dev/null)" ||
    die "cannot read $repo#$num: $(printf '%s\n' "$err" | tail -n 1)"

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/pr-wait"
stem="$state_dir/${repo//\//__}__$num"
lock="$stem.pid"
seen="$stem.seen"
errfile="$stem.err"
mkdir -p "$state_dir" || die "cannot create $state_dir"
# The kernel drops this lock when the watcher dies, however it dies, so no lock is ever stale and the
# file stays. perl, since macOS has no flock command: it locks this shell's descriptor 9.
exec 9>> "$lock" || die "cannot write $lock"
perl -e 'use Fcntl ":flock";
    open my $f, ">>&=", 9 or exit 2;
    flock $f, LOCK_EX | LOCK_NB or exit($!{EWOULDBLOCK} ? 1 : 2);
    truncate $f, 0;
    syswrite $f, $ARGV[0]' "$$"
case $? in
    0) ;;
    1)
        other="$(cat "$lock" 2> /dev/null)"
        [ -n "$other" ] || die "another pr-wait already watches $repo#$num, so this watcher exits."
        die "pid $other already watches $repo#$num, so this watcher exits. If no events reach you from it, run kill $other and start again."
        ;;
    *) die "cannot lock $lock" ;;
esac
trap 'rm -f "$seen" "$errfile"; : > "$lock"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
: > "$seen"

# shellcheck disable=SC2016 # GraphQL variables
QUERY='query($owner: String!, $name: String!, $number: Int!) {
  viewer { login }
  repository(owner: $owner, name: $name) {
    pullRequest(number: $number) {
      url state headRefOid baseRefName mergeStateStatus
      author { login }
      comments(last: 100) { nodes { id url body author { login __typename } } }
      reviews(last: 100) { nodes { id url state body commit { oid } author { login __typename } } }
      reviewThreads(last: 100) { nodes { isResolved comments(first: 100) { nodes { id url body author { login } } } } }
    }
  }
}'
# One line per fact, tab-separated: S state, E <id> <event>, U <thread url>, R <bot that reviewed
# the head>. CI and deploy bots' comments are skipped, since their checks carry that news.
# shellcheck disable=SC2016 # jq variables
PR_JQ='.data.viewer.login as $viewer
| .data.repository.pullRequest as $p
| ($p.headRefOid[0:7]) as $short
| def login: .author.login // "ghost";
  def mine: login as $l | ($viewer == $l or ($p.author.login // "") == $l);
  def text: (.body // "") | gsub("<[^>]*>"; " ") | gsub("\\s+"; " ") | .[0:100];
  def reviewbot: login | test("greptile|macroscope"; "i");
"S\t\($p.state)\t\($p.headRefOid)\t\($p.mergeStateStatus)\t\($p.baseRefName)\t\($p.url)",
($p.comments.nodes[] | select((mine or (login | test("github-actions|vercel|netlify|railway|cloudflare"; "i"))) | not)
  | "E\t\(.id)\tcomment from \(login): \(text) \(.url)"),
($p.reviews.nodes[] | select((mine or .author.__typename == "Bot") | not)
  | select(.state == "APPROVED" or .state == "CHANGES_REQUESTED" or ((.body // "") | test("\\S")))
  | "E\t\(.id)\treview from \(login) (\(.state | ascii_downcase | gsub("_"; " "))): \(text) \(.url)"),
($p.reviewThreads.nodes[]
  | (select(.isResolved | not) | .comments.nodes[0] // empty | "U\t\(.url)"),
    (.comments.nodes[] | select(mine | not) | "E\t\(.id)\tthread comment from \(login): \(text) \(.url)")),
($p.reviews.nodes[] | select(reviewbot and .commit.oid == $p.headRefOid) | "R\t\(login)"),
($p.comments.nodes[] | select(reviewbot and ((.body // "") | contains($short))) | "R\t\(login)")'
# Duplicate names (the push and pull_request runs of one job) collapse to the worst bucket
CHECKS_JQ='group_by(.name)
| map(max_by({"fail": 4, "cancel": 3, "pending": 2, "pass": 1, "skipping": 0}[.bucket] // 2))
| .[] | "\(.name)\t\(.bucket)\t\(.link)"'

# emit <key> <line>: print an event once, and nothing on the first poll
emit() {
    grep -qxF -- "$1" "$seen" && return 0
    printf '%s\n' "$1" >> "$seen"
    "$baseline" && return 0
    events=$((events + 1))
    say "$2"
}

# Required check names for the base branch, from rulesets and classic branch protection, so a
# required check that hasn't started yet counts as pending. A 404 means no protection, and a 403 a
# private repo whose plan can't read it. gh prints the error body to stdout, so only a call that
# succeeds counts.
required_checks() {
    local out
    {
        out="$(gh api "repos/$repo/rules/branches/$1" \
            --jq '.[] | select(.type == "required_status_checks") | .parameters.required_status_checks[].context')" &&
            printf '%s\n' "$out"
        out="$(gh api "repos/$repo/branches/$1/protection/required_status_checks" \
            --jq '.contexts[]?, .checks[]?.context')" && printf '%s\n' "$out"
    } 2> /dev/null | grep . | sort -u
}

# poll: read the PR once, print its events, and exit when the condition holds or can't. Returns 1
# when GitHub fails.
poll() {
    local pr_lines checks rc kind a b c d e tally fails pending total open line
    local state="" head="" merge="" base="" url="" unresolved=0 urls="" reviewed=""
    pr_lines="$(gh api graphql -f query="$QUERY" -f owner="${repo%/*}" -f name="${repo#*/}" \
        -F number="$num" --jq "$PR_JQ" 2> "$errfile")" || return 1
    checks="$(gh pr checks "$num" -R "$repo" --json name,bucket,link --jq "$CHECKS_JQ" 2> "$errfile")"
    rc=$?
    # gh pr checks exits 8 while checks are pending and 1 when one failed, or when there are none
    case "$rc" in 0 | 1 | 8) ;; *) return 1 ;; esac
    if [ -z "$checks" ] && [ "$rc" -ne 0 ] && ! grep -q 'no checks reported' "$errfile"; then
        return 1
    fi
    events=0
    while IFS=$'\t' read -r kind a b c d e; do
        case "$kind" in
            S) state="$a" head="$b" merge="$c" base="$d" url="$e" ;;
            E) emit "c:$a" "$b" ;;
            U)
                unresolved=$((unresolved + 1))
                urls="$urls $a"
                ;;
            R) reviewed="$a" ;;
        esac
    done <<< "$pr_lines"
    [ -n "$head" ] || {
        printf 'no pull request in the response\n' > "$errfile"
        return 1
    }
    case "$state" in
        MERGED) die "merged: $url" 0 ;;
        CLOSED) die "closed without merging: $url" 1 ;;
    esac
    if ! "$have_required"; then
        required="$(required_checks "$base")"
        have_required=true
    fi

    # F lines for failed gating checks, then: gating total, gating pending, every check pending
    tally="$(printf '%s\n' "$checks" | REQUIRED="$required" awk -F'\t' '
        BEGIN { n = split(ENVIRON["REQUIRED"], r, "\n"); for (i = 1; i <= n; i++) if (r[i] != "") { gate[r[i]] = 1; req = 1 } }
        $1 != "" {
            bucket[$1] = $2; link[$1] = $3
            bot = tolower($1) ~ /greptile|macroscope|coderabbit/
            if (!req && !bot) gate[$1] = 1
            if ($2 == "pending" && tolower($1) !~ /coderabbit/) all_pending++
        }
        END {
            for (g in gate) {
                total++
                b = (g in bucket) ? bucket[g] : "pending"
                if (b == "fail" || b == "cancel") print "F\t" g "\t" link[g]
                else if (b == "pending") pending++
            }
            print "T\t" total + 0 "\t" pending + 0 "\t" all_pending + 0
        }')"
    fails="" total=0 pending=0 open=0
    while IFS=$'\t' read -r kind a b c; do
        case "$kind" in
            F)
                line="check failed: $a $b"
                fails="$fails$line"$'\n'
                emit "fail:$head:$a:$b" "$line"
                ;;
            T) total="$a" pending="$b" open="$c" ;;
        esac
    done <<< "$tally"

    short="${head:0:7}"
    summary="$((total - pending - $(printf '%s' "$fails" | grep -c .)))/$total gating checks passed; merge state $merge"
    [ "$until" != ready ] || summary="$summary; $unresolved unresolved threads; ${reviewed:-no Greptile or Macroscope} on the head"
    # Checks appear a few seconds after a push, so a set counts as finished only once it is the
    # same on two polls in a row
    stable=false
    [ "$checks" != "$prev_checks" ] || stable=true
    prev_checks="$checks"
    green=false
    if [ "$total" -gt 0 ] && [ "$pending" -eq 0 ] && [ -z "$fails" ] && "$stable"; then
        green=true
    elif [ "$total" -eq 0 ] && [ -z "$checks" ] && [ "$SECONDS" -ge 120 ]; then
        green=true
        summary="no checks; merge state $merge"
    fi
    if [ "$total" -gt 0 ] && [ "$pending" -eq 0 ] && [ "$open" -eq 0 ] && "$stable"; then
        emit "checks:$head" "checks finished on $short: $summary"
    fi
    case "$merge" in
        BEHIND) emit "merge:BEHIND:$head" "merge state is BEHIND: update the branch from $base before merging" ;;
        DIRTY) emit "merge:DIRTY:$head" "merge state is DIRTY: the branch conflicts with $base, rebase it" ;;
    esac

    if [ "$until" == any-change ]; then
        [ "$events" -eq 0 ] || exit 0
        return 0
    fi
    [ "$merge" != DIRTY ] || die "merge state is DIRTY: the branch conflicts with $base, rebase it" 1
    [ -z "$fails" ] || {
        printf '%s' "$fails" | while IFS= read -r line; do say "$line"; done
        exit 1
    }
    "$green" || return 0
    if [ "$until" == green ]; then
        say "green on $short: $summary"
        exit 0
    fi
    # ready waits for Greptile or Macroscope, never for CodeRabbit
    [ -n "$reviewed" ] || return 0
    [ "$unresolved" -eq 0 ] || {
        say "blocked by $unresolved unresolved threads on $short:$urls"
        exit 1
    }
    [ "$merge" != BEHIND ] || {
        say "merge state is BEHIND: update the branch from $base before merging"
        exit 1
    }
    say "ready on $short: $summary"
    exit 0
}

baseline=true have_required=false required="" prev_checks=$'\n' summary="no poll has succeeded yet"
failures=0 events=0 short=""
SECONDS=0
while :; do
    # Without the lock, so a gh or sleep that outlives a killed watcher doesn't hold it
    if poll 9>&-; then
        failures=0
        baseline=false
    else
        failures=$((failures + 1))
        reason="$(tail -n 1 "$errfile" 2> /dev/null)"
        printf 'pr-wait: poll failed (%s/10): %s\n' "$failures" "${reason:-gh failed}" >&2
        [ "$failures" -lt 10 ] || die "GitHub failed 10 polls in a row: ${reason:-gh failed}" 1
    fi
    if [ "$SECONDS" -ge "$timeout" ]; then
        say "timed out after ${SECONDS}s waiting for $until${short:+ on $short}: $summary"
        exit 3
    fi
    left=$((timeout - SECONDS))
    [ "$left" -lt "$interval" ] || left="$interval"
    sleep "$left" 9>&-
done
