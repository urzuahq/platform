#!/usr/bin/env bash
# Re-runs the jobs of a completed workflow run that GitHub cancelled because
# no hosted runner ever picked them up, and waits for the outcome, until the
# run has no such job or has had MAX_ATTEMPTS attempts.
#
# It never changes a result: a lost job runs again on the same commit, with the
# jobs that need it, and must pass there. A job counts as lost only when it was
# cancelled, had no runner, ran no step, and carries GitHub's own annotation.
# When the run or any other job was cancelled, by a person or a timeout, it
# re-runs nothing, so a run someone stopped stays stopped. GitHub concludes a run
# whose only trouble is a lost job as `failure`, not `cancelled`.
#
# Each re-run recovers one job, so a run that lost several needs an attempt for
# each. A re-run copies the other jobs into the next attempt under new ids and
# without their annotations, but with their completion time, which is how a copy
# of a lost job is recognised.
#
# It waits instead of relying on `workflow_run` to fire for the attempt it
# started: events made with GITHUB_TOKEN may start no workflow.
#
# usage: REPO=owner/name RUN_ID=1 GH_TOKEN=... [MAX_ATTEMPTS=5] rerun-no-runner.sh
# exit:  0 there is nothing for it to re-run (the run may still be red);
#        1 the attempts ran out or the API failed; 2 bad invocation.
set -euo pipefail

max="${MAX_ATTEMPTS:-5}"
poll="${POLL_SECONDS:-60}"
lost_message="The job was not acquired by Runner of type hosted"

[ -n "${REPO:-}" ] || { echo "rerun-no-runner: REPO is required" >&2; exit 2; }
[[ "${RUN_ID:-}" =~ ^[0-9]+$ ]] || { echo "rerun-no-runner: RUN_ID must be a number" >&2; exit 2; }
[[ "$max" =~ ^[1-9][0-9]*$ ]] || { echo "rerun-no-runner: MAX_ATTEMPTS must be a positive number" >&2; exit 2; }

run="repos/$REPO/actions/runs/$RUN_ID"
fail() { echo "::error::rerun-no-runner: $1"; exit 1; }

read_api() { # gh api arguments; a read is retried, since one bad response would end the recovery
  local tries
  for tries in 1 2 3 4 5; do
    if gh api "$@"; then return 0; fi
    [ "$tries" -eq 5 ] || sleep "$poll"
  done
  return 1
}

# Prints the run's attempt and conclusion once that attempt is at least $1 and
# has completed.
completed_attempt() {
  local want="$1" state status attempt conclusion
  while true; do
    state="$(read_api "$run" --jq '"\(.status) \(.run_attempt) \(.conclusion)"')" || return 1
    read -r status attempt conclusion <<< "$state"
    if [ "$status" = completed ] && [ "$attempt" -ge "$want" ]; then
      echo "$attempt $conclusion"
      return 0
    fi
    sleep "$poll"
  done
}

# Each job cancelled in attempt $1, one a line: its id, its name, and the ids it
# has had in any attempt when it never started, else "-".
cancelled_jobs() {
  local jobs
  jobs="$(read_api --paginate "$run/jobs?filter=all&per_page=100" --jq '.jobs[]
    | {id, name, conclusion, run_attempt, completed_at,
       idle: ((.runner_id // 0) == 0 and (.steps // [] | length) == 0)}')" || return 1
  jq -rs --argjson attempt "$1" '. as $all | .[]
    | select(.run_attempt == $attempt and .conclusion == "cancelled") as $job
    | [ $job.id,
        ($job.name | gsub("[[:cntrl:]]"; " ") | gsub("##\\["; "# [")),
        (if $job.idle then
           [$all[] | select(.name == $job.name and .completed_at == $job.completed_at) | .id] | join(" ")
         else "-" end) ]
    | join("\t")' <<< "$jobs"
}

never_got_a_runner() { # job ids...; 0 yes, 1 no, 2 unreadable
  local id found
  for id in "$@"; do
    found="$(read_api --paginate "repos/$REPO/check-runs/$id/annotations" --jq '.[].message')" || return 2
    [[ "$found" != *"$lost_message"* ]] || return 0
  done
  return 1
}

want=1
while true; do
  state="$(completed_attempt "$want")" || fail "could not read run $RUN_ID"
  read -r attempt conclusion <<< "$state"
  if [ "$conclusion" = cancelled ]; then
    echo "attempt $attempt of run $RUN_ID was cancelled; re-running nothing"
    exit 0
  fi
  cancelled="$(cancelled_jobs "$attempt")" || fail "could not read the jobs of run $RUN_ID"
  lost_id="" lost_name=""
  while IFS=$'\t' read -r id name ids; do
    [ -n "$id" ] || continue
    rc=1
    if [ "$ids" != - ]; then
      read -r -a seen <<< "$ids"
      rc=0; never_got_a_runner "${seen[@]}" || rc=$?
    fi
    case "$rc" in
      0) [ -n "$lost_id" ] || { lost_id="$id"; lost_name="$name"; } ;;
      1) echo "attempt $attempt of run $RUN_ID: '$name' was cancelled for another reason; re-running nothing"
         exit 0 ;;
      *) fail "could not read the annotations of '$name'" ;;
    esac
  done <<< "$cancelled"
  if [ -z "$lost_id" ]; then
    echo "attempt $attempt of run $RUN_ID has no job that lacked a runner"
    exit 0
  fi
  [ "$attempt" -lt "$max" ] || fail "'$lost_name' got no runner by attempt $attempt of $max; re-run it by hand"
  echo "attempt $attempt: '$lost_name' got no runner; re-running it and the jobs that need it"
  gh api -X POST "repos/$REPO/actions/jobs/$lost_id/rerun" >/dev/null \
    || fail "GitHub refused to re-run '$lost_name'"
  want=$((attempt + 1))
done
