#!/usr/bin/env bash
# Planted-violation cases for ci-gate.sh: the gate must fail closed on a
# failure, a cancellation, a skip nobody allowed, a missing result and an empty
# or malformed input, and pass only when everything it needs succeeded.
set -uo pipefail

gate="$(cd "$(dirname "$0")" && pwd)/ci-gate.sh"
fail=0

expect() { # want-exit description needs-json [gate args...]
  local want="$1" desc="$2" needs="$3" got
  shift 3
  EVENT="${EVENT-push}" NEEDS="$needs" "$gate" "$@" >/dev/null 2>&1
  got=$?
  if [ "$got" -ne "$want" ]; then
    echo "  FAIL  $desc (want exit $want, got $got)"
    fail=1
  else
    echo "  ok    $desc"
  fi
}

expect 0 "every job succeeded" '{"a":{"result":"success"},"b":{"result":"success"}}'
expect 1 "a failed job" '{"a":{"result":"success"},"b":{"result":"failure"}}'
expect 1 "a cancelled job" '{"a":{"result":"cancelled"},"b":{"result":"success"}}'
expect 1 "a skipped job nobody allowed" '{"a":{"result":"success"},"b":{"result":"skipped"}}'
expect 0 "a skipped job the caller allowed" '{"a":{"result":"success"},"b":{"result":"skipped"}}' --allow-skipped b
expect 1 "an allowed name does not excuse a different skipped job" '{"a":{"result":"skipped"},"b":{"result":"success"}}' --allow-skipped b
expect 1 "an allowed job that failed" '{"a":{"result":"success"},"b":{"result":"failure"}}' --allow-skipped b
expect 1 "a job with no result" '{"a":{"result":"success"},"b":{}}'
expect 2 "an empty needs object" '{}'
expect 2 "malformed needs" 'not json'
expect 2 "needs that is not an object" '["a"]'
expect 2 "an unknown argument" '{"a":{"result":"success"}}' --bogus

green='{"a":{"result":"success"}}'
red='{"a":{"result":"failure"}}'
on() { # event base default want description [needs]
  EVENT="$1" BASE_REF="$2" DEFAULT_BRANCH="$3" expect "$4" "$5" "${6:-$green}"
}
on pull_request main main 0 "a pull request into the default branch"
on pull_request trunk trunk 0 "a default branch that is not called main"
on pull_request main trunk 1 "a pull request into main where the default is another branch"
on pull_request feature main 1 "a pull request into another branch, though every job succeeded"
on pull_request Main main 1 "a base whose name differs only in case"
on pull_request main main 1 "a failed job on a pull request into the default branch" "$red"
on pull_request_target feature main 1 "a pull_request_target into another branch"
on pull_request "" main 2 "a pull request with no base"
on pull_request main "" 2 "a pull request with no default branch"
on "" main main 2 "no event name"
on push "" main 0 "a push, which has no base"
on push "" "" 0 "a push without a default branch"
on merge_group "" main 0 "a merge-queue run, which has no base branch of its own"
on schedule "" main 0 "a scheduled run"
on workflow_dispatch "" main 0 "a manual run"
on push "" main 1 "a failed job on a push" "$red"
said="$(EVENT=pull_request BASE_REF=feature DEFAULT_BRANCH=main NEEDS="$green" "$gate" 2>/dev/null)"
if grep -q '^::error::.*targets feature, not main: retarget it, then push or reopen it' <<< "$said" && grep -q 'ok       a' <<< "$said"; then
  echo "  ok    the message says what to do, and the jobs are still listed"
else
  echo "  FAIL  the message for another base ($said)"; fail=1
fi

unset NEEDS
EVENT=push "$gate" >/dev/null 2>&1; got=$?
if [ "$got" -ne 2 ]; then echo "  FAIL  NEEDS unset (want exit 2, got $got)"; fail=1; else echo "  ok    NEEDS unset"; fi

if [ "$fail" -eq 0 ]; then echo "ci-gate: all cases passed"; else echo "ci-gate: FAILURES"; fi
exit "$fail"
