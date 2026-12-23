#!/usr/bin/env bash
# Planted cases for rerun-no-runner.sh against a fake gh: only a job GitHub
# itself reports as never picked up is re-run, and only up to the limit.
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/rerun-no-runner.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
fail=0

# $STATE/attempt is the run's attempt, $STATE/jobs.json every attempt's jobs and
# $STATE/ann-ID.json a job's annotations. After a re-run the run reads once as
# still on the old attempt and once as in progress, and reading its jobs before
# it completes is an error. An unpaginated read gets the first job alone.
cat > "$tmp/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
path="" filter="." method=GET pages=first
shift
while [ "$#" -gt 0 ]; do
  case "$1" in
    --jq) filter="$2"; shift 2 ;;
    -X) method="$2"; shift 2 ;;
    --paginate) pages=all; shift ;;
    *) path="$1"; shift ;;
  esac
done
if [ "$method" = GET ] && [ -s "$STATE/flaky" ]; then
  left="$(cat "$STATE/flaky")"
  if [ "$left" -gt 0 ]; then echo $((left - 1)) > "$STATE/flaky"; exit 1; fi
fi
n="$(cat "$STATE/attempt")"
phase="$(cat "$STATE/phase")"
case "$method $path" in
  "POST repos/o/r/actions/jobs/"*/rerun)
    [ ! -e "$STATE/refuse" ] || exit 1
    id="${path%/rerun}"; echo "${id##*/}" >> "$STATE/reruns"
    echo $((n + 1)) > "$STATE/attempt"; echo stale > "$STATE/phase" ;;
  "GET repos/o/r/actions/runs/7")
    status=completed
    case "$phase" in
      stale) n=$((n - 1)); echo busy > "$STATE/phase" ;;
      busy) status=in_progress; echo ending > "$STATE/phase" ;;
      ending) echo "done" > "$STATE/phase" ;;
    esac
    jq -n --arg s "$status" --argjson n "$n" --arg c "$(cat "$STATE/conclusion-$n" 2>/dev/null || echo failure)" '{status: $s, run_attempt: $n, conclusion: $c}' | jq -r "$filter" ;;
  "GET repos/o/r/actions/runs/7/jobs?filter=all&per_page=100")
    [ "$phase" = done ] || { echo "fake gh: jobs read before the attempt completed" >&2; exit 98; }
    [ -e "$STATE/jobs.json" ] || exit 1
    jq -s --argjson n "$n" --arg pages "$pages" \
      '{jobs: (map(select(.run_attempt <= $n)) | if $pages == "all" then . else .[:1] end)}' "$STATE/jobs.json" | jq "$filter" ;;
  "GET repos/o/r/check-runs/"*/annotations)
    id="${path%/annotations}"; id="${id##*/}"
    if [ -e "$STATE/ann-$id.json" ]; then jq -r "$filter" "$STATE/ann-$id.json"; fi ;;
  *) echo "fake gh: unexpected $method $path" >&2; exit 99 ;;
esac
GH
chmod +x "$tmp/bin/gh"

# A copy keeps its completion time; one that never started gets a new start time.
job() { # attempt id name conclusion runner-id step-count [ran-in-attempt]
  jq -n --argjson a "$1" --argjson id "$2" --arg name "$3" --arg c "$4" --argjson r "$5" --argjson s "$6" --arg ran "${7:-$1}" \
    '{run_attempt: $a, id: $id, name: $name, conclusion: $c, runner_id: $r, steps: [range($s) | {}],
      started_at: (if $r == 0 or $r == null then "start-\($a)" else "start-\($ran)" end),
      completed_at: "end-\($ran)"}' >> "$STATE/jobs.json"
}
annotate() { # id message
  jq -n --arg m "$2" '[{message: $m}]' > "$STATE/ann-$1.json"
}
lost="The job was not acquired by Runner of type hosted even after multiple attempts"
lost_job() { job "$1" "$2" "$3" cancelled 0 0; annotate "$2" "$lost"; }

case_named() {
  desc="$1"
  STATE="$(mktemp -d "$tmp/state.XXXX")"; export STATE
  echo 1 > "$STATE/attempt"; echo "done" > "$STATE/phase"; : > "$STATE/reruns"
}
expect() { # want-exit want-reruns(space separated)
  local got reruns
  PATH="$tmp/bin:$PATH" REPO=o/r RUN_ID=7 POLL_SECONDS=0 MAX_ATTEMPTS="${MAX:-5}" "$script" >"$STATE/out" 2>&1
  got=$?
  reruns="$(paste -sd' ' "$STATE/reruns")"
  if [ "$got" -eq "$1" ] && [ "$reruns" = "$2" ]; then
    echo "  ok    $desc"
  else
    echo "  FAIL  $desc (want exit $1 re-running '$2', got $got re-running '$reruns')"
    sed 's/^/        /' "$STATE/out"
    fail=1
  fi
}

case_named "a lost job runs again and passes"
job 1 12 lint success 5 3; lost_job 1 11 'test (macos)'; job 1 13 ci failure 5 3
job 2 22 lint success 5 3 1; job 2 21 'test (macos)' success 6 4; job 2 23 ci success 7 3
expect 0 "11"

case_named "a job lost twice runs again twice"
lost_job 1 11 mac; lost_job 2 21 mac; job 3 31 mac success 6 4
expect 0 "11 21"

case_named "three lost jobs run again one after the other, though copies lose their annotations"
lost_job 1 11 a; lost_job 1 12 b; lost_job 1 13 c
job 2 21 a success 6 4; job 2 22 b cancelled 0 0 1; job 2 23 c cancelled 0 0 1
job 3 31 a success 6 4 2; job 3 32 b success 6 4; job 3 33 c cancelled 0 0 1
job 4 41 a success 6 4 2; job 4 42 b success 6 4 3; job 4 43 c success 6 4
expect 0 "11 22 33"

case_named "a re-run job a person then cancels is not taken for a copy"
lost_job 1 11 mac; job 2 21 mac cancelled 0 0
expect 0 "11"

case_named "the limit stops it and is red"
lost_job 1 11 mac; lost_job 2 21 mac
MAX=2 expect 1 "11"

case_named "a job that fails after getting a runner is not re-run"
lost_job 1 11 mac; job 2 21 mac failure 6 4
expect 0 "11"

case_named "a failed job is not re-run, whatever it annotates"
job 1 11 test failure 0 0; annotate 11 "$lost"
expect 0 ""

case_named "a cancelled job that had a runner is not re-run"
job 1 11 test cancelled 5 0; annotate 11 "$lost"
expect 0 ""

case_named "a cancelled job that ran a step is not re-run"
job 1 11 test cancelled 0 4; annotate 11 "$lost"
expect 0 ""

case_named "a queued job a person cancelled is not re-run"
job 1 11 mac cancelled 0 0; annotate 11 "The run was canceled by @someone."
expect 0 ""

case_named "a lost job stays put when another job was cancelled while running"
lost_job 1 11 mac; job 1 12 build cancelled 5 3
expect 0 ""

case_named "a lost job stays put when another queued job was cancelled"
lost_job 1 11 mac; job 1 12 build cancelled 0 0
expect 0 ""

case_named "a lost job stays put when the run itself was cancelled"
lost_job 1 11 mac; job 1 12 build failure 5 3; echo cancelled > "$STATE/conclusion-1"
expect 0 ""

case_named "a run cancelled during a re-run is not re-run again"
lost_job 1 11 mac; lost_job 2 21 mac; echo cancelled > "$STATE/conclusion-2"
expect 0 "11"

case_named "a skipped job is not re-run"
job 1 11 release skipped null 0; annotate 11 "$lost"
expect 0 ""

case_named "a newline in a job name does not name another job"
lost_job 1 11 $'mac\n99\tx'; job 2 21 $'mac\n99\tx' success 6 4
expect 0 "11"

case_named "a few bad responses are retried"
lost_job 1 11 mac; job 2 21 mac success 6 4; echo 3 > "$STATE/flaky"
expect 0 "11"

case_named "a refused re-run is red and not retried"
lost_job 1 11 mac; touch "$STATE/refuse"
expect 1 ""

case_named "unreadable jobs are red"
expect 1 ""

for bad in "RUN_ID=" "RUN_ID=7/../8" "REPO=" "MAX_ATTEMPTS=0"; do
  env REPO=o/r RUN_ID=7 "$bad" "$script" >/dev/null 2>&1; got=$?
  if [ "$got" -eq 2 ]; then echo "  ok    refuses $bad"; else echo "  FAIL  refuses $bad (got $got)"; fail=1; fi
done

if [ "$fail" -eq 0 ]; then echo "rerun-no-runner: all cases passed"; else echo "rerun-no-runner: FAILURES"; fi
exit "$fail"
