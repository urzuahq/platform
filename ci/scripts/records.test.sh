#!/usr/bin/env bash
# Cases for records.sh over a stub garita: the right two runs, the actors file
# only when asked and readable, a shallow checkout or a missing base refused,
# a gate that fails on blocking findings or a run that could not run, and a
# change touching no record that passes only on garita's zero-exit no-op, and a
# merge-group run that checks each pull request against its parent in the
# group, where only the approval rule's findings are set aside.
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/records.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
cat > "$tmp/bin/garita" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$STUB_DIR/calls"
case "$*" in
  *"--trigger push"*) echo "${BASE_JSON:-{\"status\":\"stub\"\}}"; exit "${BASE_EXIT:-0}" ;;
  *) echo "${ALL_JSON:-{\"status\":\"stub\"\}}"; exit "${ALL_EXIT:-0}" ;;
esac
STUB
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
[ -n "${GH_DOWN:-}" ] && exit 1
case "$*" in
  *"/reviews"*) echo '[]' ;;
  *) echo '{"user":{"login":"alice"},"head":{"sha":"h"}}' ;;
esac
STUB
chmod +x "$tmp/bin/garita" "$tmp/bin/gh"

git init -q -b main "$tmp/origin"
git -C "$tmp/origin" -c user.name=t -c user.email=t@t commit -q --allow-empty -m one
git -C "$tmp/origin" -c user.name=t -c user.email=t@t commit -q --allow-empty -m two
git clone -q "file://$tmp/origin" "$tmp/full"
git clone -q --depth 1 "file://$tmp/origin" "$tmp/shallow"
queue_base=$(git -C "$tmp/full" rev-parse HEAD~1)
git clone -q "file://$tmp/origin" "$tmp/stack"
git -C "$tmp/stack" -c user.name=t -c user.email=t@t commit -q --allow-empty -m ahead
git -C "$tmp/stack" -c user.name=t -c user.email=t@t commit -q --allow-empty -m queued
stack_parent=$(git -C "$tmp/stack" rev-parse HEAD~1)
fail=0

run() { # dir, then env assignments
  local dir="$1"; shift
  rm -f "$tmp/calls"; rm -rf "$tmp/out"
  (cd "$dir" && env PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" OUT="$tmp/out" REPO=o/r "$@" "$script" >/dev/null 2>&1)
}

expect() { # want-exit description got want-calls (lines joined by |)
  local want="$1" desc="$2" got="$3" calls="$4" have
  have=$(paste -sd'|' "$tmp/calls" 2>/dev/null)
  if [ "$got" -ne "$want" ] || [ "$have" != "$calls" ]; then
    echo "  FAIL  $desc (want exit $want, got $got; calls: $have)"; fail=1
  else
    echo "  ok    $desc"
  fi
}

all="run --trigger ci records"
pr="run --trigger ci --base refs/remotes/origin/main records"
run "$tmp/full"; got=$?
expect 0 "a push checks every record only" "$got" "$all"

run "$tmp/full" BASE_REF=main; got=$?
expect 0 "a pull request also checks the change against its base" "$got" "$pr|run --trigger push --base refs/remotes/origin/main records"

run "$tmp/full" BASE_REF=main ACTORS=true PR_NUMBER=7; got=$?
expect 0 "actors are written and passed on a base run" "$got" "$pr|run --trigger push --base refs/remotes/origin/main --actors $tmp/out/actors.json records"
jq -e '.pr_author == "alice"' "$tmp/out/actors.json" >/dev/null || { echo "  FAIL  the actors file names the author"; fail=1; }

run "$tmp/full" BASE_REF=main ACTORS=true PR_NUMBER=7 GH_DOWN=1; got=$?
expect 0 "an unreadable API runs without actors, for urzua to judge" "$got" "$pr|run --trigger push --base refs/remotes/origin/main records"

run "$tmp/full" BASE_REF=main ACTORS=true; got=$?
expect 0 "actors without a pull request number write no actors file" "$got" "$pr|run --trigger push --base refs/remotes/origin/main records"

queued="$all|run --trigger push --base $queue_base records"

run "$tmp/full" EVENT=merge_group BASE_REF=main QUEUE_BASE="$queue_base" ACTORS=true PR_NUMBER=7; got=$?
expect 0 "a merge-group run checks the queued change against the queue's base, with no actors" "$got" "$queued"

run "$tmp/full" EVENT=merge_group BASE_REF=nope QUEUE_BASE="$queue_base"; got=$?
expect 0 "a merge-group run ignores the base branch name" "$got" "$queued"

run "$tmp/full" EVENT=merge_group BASE_REF=main; got=$?
expect 2 "a merge-group run without the queue's base cannot judge" "$got" ""

run "$tmp/full" EVENT=merge_group QUEUE_BASE=0000000000000000000000000000000000000000; got=$?
expect 2 "a queue base missing from the checkout is refused" "$got" ""

run "$tmp/full" EVENT=merge_group QUEUE_BASE="$(git -C "$tmp/full" rev-parse HEAD)"; got=$?
expect 2 "a queue base that is not an ancestor of the parent is refused" "$got" ""

run "$tmp/stack" EVENT=merge_group QUEUE_BASE="$queue_base"; got=$?
expect 0 "behind another entry, a pull request is checked against its parent, not the queue's base" "$got" "$all|run --trigger push --base $stack_parent records"

run "$tmp/full" EVENT=merge_group QUEUE_BASE="$queue_base" ALL_EXIT=1; got=$?
expect 1 "a merge-group run fails on blocking findings over every record" "$got" "$queued"

run "$tmp/full" EVENT=merge_group QUEUE_BASE="$queue_base" ALL_EXIT=2; got=$?
expect 2 "a merge-group run that could not run is not a pass" "$got" "$queued"

run "$tmp/shallow" EVENT=merge_group QUEUE_BASE="$queue_base"; got=$?
expect 2 "a merge-group run refuses a shallow checkout" "$got" ""

run "$tmp/full" EVENT=pull_request BASE_REF=main; got=$?
expect 0 "a pull_request event checks the change too" "$got" "$pr|run --trigger push --base refs/remotes/origin/main records"

run "$tmp/full" BASE_REF=main CHECK=urzua; got=$?
expect 0 "the check name is passed through" "$got" "run --trigger ci --base refs/remotes/origin/main urzua|run --trigger push --base refs/remotes/origin/main urzua"

run "$tmp/full" BASE_REF=main BASE_EXIT=1; got=$?
expect 1 "blocking findings on the change fail the gate" "$got" "$pr|run --trigger push --base refs/remotes/origin/main records"

run "$tmp/full" BASE_REF=main ALL_EXIT=1; got=$?
expect 1 "blocking findings over every record fail the gate, and the base run still runs" "$got" "$pr|run --trigger push --base refs/remotes/origin/main records"

run "$tmp/full" BASE_REF=main ALL_EXIT=2 BASE_EXIT=1; got=$?
expect 2 "a run that could not run outranks blocking findings" "$got" "$pr|run --trigger push --base refs/remotes/origin/main records"

run "$tmp/full" ALL_EXIT=3; got=$?
expect 2 "an unexpected exit is not a pass" "$got" "$all"

noop='{"severity":"error","rule":"no-op","message":"records examined nothing"}'
crashed='{"severity":"error","rule":"no-op","message":"records exited with code 1 and examined nothing"}'
decider='{"severity":"error","rule":"urzua/diff.decider-required","message":"no approval"}'
seen='{"examined":{"files":5},"findings":[]}'
both="$pr|run --trigger push --base refs/remotes/origin/main records"

run "$tmp/full" BASE_REF=main BASE_EXIT=1 BASE_JSON="{\"findings\":[$noop]}" ALL_JSON="$seen"; got=$?
expect 0 "a change touching no record passes when every record was checked" "$got" "$both"

# shellcheck disable=SC2016 # garita's message quotes names in literal backticks
noop_risk='{"severity":"error","rule":"risk","message":"the `guarded` class requires `records`, which examined nothing, so the class is not met"}'
# shellcheck disable=SC2016 # garita's message quotes names in literal backticks
other_noop_risk='{"severity":"error","rule":"risk","message":"the `guarded` class requires `scripts`, which examined nothing, so the class is not met"}'

run "$tmp/full" BASE_REF=main BASE_EXIT=1 BASE_JSON="{\"findings\":[$noop,$noop_risk]}" ALL_JSON="$seen"; got=$?
expect 0 "a change touching no record passes with garita's unmet-class verdict for this check" "$got" "$both"

run "$tmp/full" BASE_REF=main BASE_EXIT=1 BASE_JSON="{\"findings\":[$noop,$other_noop_risk]}" ALL_JSON="$seen"; got=$?
expect 1 "an unmet class for another check beside the no-op fails the gate" "$got" "$both"

run "$tmp/full" BASE_REF=main BASE_EXIT=1 BASE_JSON="{\"findings\":[$noop_risk]}" ALL_JSON="$seen"; got=$?
expect 1 "an unmet-class verdict with no no-op finding fails the gate" "$got" "$both"

run "$tmp/full" BASE_REF=main BASE_EXIT=1 BASE_JSON="{\"findings\":[$noop]}" ALL_JSON='{"examined":{"files":0},"findings":[]}'; got=$?
expect 1 "an empty change still fails when the run over every record examined nothing" "$got" "$both"

run "$tmp/full" BASE_REF=main BASE_EXIT=1 BASE_JSON="{\"findings\":[$noop]}" ALL_EXIT=1 ALL_JSON="$seen"; got=$?
expect 1 "an empty change still fails when the run over every record failed" "$got" "$both"

run "$tmp/full" BASE_REF=main BASE_EXIT=1 BASE_JSON="{\"findings\":[$noop,$decider]}" ALL_JSON="$seen"; got=$?
expect 1 "an urzua finding beside the no-op fails the gate" "$got" "$both"

run "$tmp/full" BASE_REF=main BASE_EXIT=1 BASE_JSON="{\"findings\":[$crashed]}" ALL_JSON="$seen"; got=$?
expect 1 "urzua exiting non-zero and examining nothing fails the gate" "$got" "$both"

run "$tmp/full" BASE_REF=main BASE_EXIT=1 BASE_JSON='not json' ALL_JSON="$seen"; got=$?
expect 1 "an unreadable report on the change fails the gate" "$got" "$both"

# shellcheck disable=SC2016 # garita's message quotes names in literal backticks
risk='{"severity":"error","rule":"risk","message":"the `protected` class requires `records`, which failed, so the class is not met"}'
# shellcheck disable=SC2016 # garita's message quotes names in literal backticks
other_risk='{"severity":"error","rule":"risk","message":"the `protected` class requires `scripts`, which failed, so the class is not met"}'
transition='{"severity":"error","rule":"urzua/status.transition-allowed","message":"Planned to Accepted is not allowed"}'

run "$tmp/full" BASE_REF=main BASE_EXIT=1 BASE_JSON="{\"findings\":[$decider,$risk]}" ALL_JSON="$seen"; got=$?
expect 1 "on a pull request the approval rule fails the gate" "$got" "$both"

run "$tmp/full" EVENT=merge_group QUEUE_BASE="$queue_base" BASE_EXIT=1 BASE_JSON="{\"findings\":[$decider,$risk]}" ALL_JSON="$seen"; got=$?
expect 0 "in the queue the approval rule alone does not fail the gate" "$got" "$queued"

run "$tmp/full" EVENT=merge_group QUEUE_BASE="$queue_base" BASE_EXIT=1 BASE_JSON="{\"findings\":[$transition]}" ALL_JSON="$seen"; got=$?
expect 1 "in the queue a forbidden transition across the queued change fails the gate" "$got" "$queued"

run "$tmp/full" EVENT=merge_group QUEUE_BASE="$queue_base" BASE_EXIT=1 BASE_JSON="{\"findings\":[$decider,$transition,$risk]}" ALL_JSON="$seen"; got=$?
expect 1 "in the queue a forbidden transition beside the approval rule fails the gate" "$got" "$queued"

run "$tmp/full" EVENT=merge_group QUEUE_BASE="$queue_base" BASE_EXIT=1 BASE_JSON="{\"findings\":[$risk]}" ALL_JSON="$seen"; got=$?
expect 1 "in the queue an unmet class with no approval finding fails the gate" "$got" "$queued"

run "$tmp/full" EVENT=merge_group QUEUE_BASE="$queue_base" BASE_EXIT=1 BASE_JSON="{\"findings\":[$decider,$other_risk]}" ALL_JSON="$seen"; got=$?
expect 1 "in the queue an unmet class for another check is not set aside with the approval rule" "$got" "$queued"

run "$tmp/full" EVENT=merge_group QUEUE_BASE="$queue_base" BASE_EXIT=2 BASE_JSON="{\"findings\":[$decider]}" ALL_JSON="$seen"; got=$?
expect 2 "in the queue a run that could not run is not set aside" "$got" "$queued"

run "$tmp/full" EVENT=merge_group QUEUE_BASE="$queue_base" BASE_EXIT=1 BASE_JSON="{\"findings\":[$noop]}" ALL_JSON="$seen"; got=$?
expect 0 "in the queue a change touching no record passes when every record was checked" "$got" "$queued"

run "$tmp/full" DEFAULT_BRANCH=main; got=$?
expect 0 "a push names the default branch as the base" "$got" "$pr"

run "$tmp/full" DEFAULT_BRANCH=nope; got=$?
expect 0 "a default branch missing from the checkout is left to garita" "$got" "$all"

git clone -q "file://$tmp/origin" "$tmp/two"
git -C "$tmp/two" update-ref refs/remotes/origin/release HEAD~1
run "$tmp/two" EVENT=pull_request BASE_REF=release DEFAULT_BRANCH=main; got=$?
expect 0 "a pull request's own base branch wins over the default branch in both runs" "$got" "run --trigger ci --base refs/remotes/origin/release records|run --trigger push --base refs/remotes/origin/release records"

run "$tmp/full" EVENT=merge_group BASE_REF=nope DEFAULT_BRANCH=main QUEUE_BASE="$queue_base"; got=$?
expect 0 "a merge-group run names the default branch over every record and the parent over the change" "$got" "$pr|run --trigger push --base $queue_base records"

run "$tmp/shallow" BASE_REF=main; got=$?
expect 2 "a shallow checkout is refused before garita runs" "$got" ""

run "$tmp/full" BASE_REF=nope; got=$?
expect 2 "a base branch missing from the checkout is refused" "$got" ""

run "$tmp" BASE_REF=main; got=$?
expect 2 "outside a git checkout" "$got" ""

if [ "$fail" -eq 0 ]; then echo "records: all cases passed"; else echo "records: FAILURES"; fi
exit "$fail"
