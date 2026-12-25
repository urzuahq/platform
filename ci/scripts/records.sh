#!/usr/bin/env bash
# The records gate (RFC-1 R10): garita runs the repository's urzua check twice,
# as `urzua check` over every record and, with a base branch, as
# `urzua check --base refs/remotes/origin/<base>` over the change, with the pull request's
# actors when asked. Both reports are printed; either failing fails the gate.
# A merge-group run checks the queued pull request's change against its parent
# in the group, the commit holding `main` and every pull request ahead of it, so
# the diff rules, status.transition-allowed among them, judge it as it will land.
# The approval rule needs one pull request's actors and is judged on each pull
# request at its head, so there its findings alone do not fail the gate.
#
#   EVENT     the event name
#   BASE_REF  the base branch name, empty on a push; a merge-group run ignores it
#   DEFAULT_BRANCH  the repository's default branch, the base of a run with no
#             base branch of its own
#   QUEUE_BASE  merge_group.base_sha, which must be an ancestor of that parent
#   CHECK     the garita check that runs urzua (default records)
#   ACTORS    "true" writes the actors file for diff.decider-required
#   OUT       where the reports and the actors file go, outside the checkout
#   REPO, PR_NUMBER, GH_TOKEN  for the actors file
#
# Exit codes: 0 pass, 1 blocking findings, 2 a run that could not run.
#
# A change that touches no record leaves the diff run nothing to examine, and
# garita fails a required check that examined nothing. That alone is accepted
# when the run over every record passed having examined some: any urzua
# finding, or urzua exiting non-zero, still fails the gate.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
queue=""
base_arg=""
if [ "${EVENT:-}" = merge_group ]; then
  queue=1
  [ -n "${QUEUE_BASE:-}" ] || { echo "records: a merge-group run needs QUEUE_BASE, the queue's base commit" >&2; exit 2; }
  base_arg="HEAD^1"
elif [ -n "${BASE_REF:-}" ]; then
  # A full ref, since a tag or a branch can also be called origin/<base>.
  base_arg="refs/remotes/origin/$BASE_REF"
fi
check="${CHECK:-records}"
out="${OUT:?OUT is required}"
mkdir -p "$out" || exit 2

git rev-parse --git-dir >/dev/null 2>&1 || { echo "records: not a git checkout" >&2; exit 2; }
# A shallow checkout lets drift read as clean, and a missing base makes garita
# widen the scope and skip the diff rules, so either is a run that cannot judge.
if [ "$(git rev-parse --is-shallow-repository)" = "true" ]; then
  echo "records: the checkout is shallow, so drift cannot see history; use actions/checkout with fetch-depth: 0" >&2
  exit 2
fi
if [ -n "$queue" ]; then
  if ! parent=$(git rev-parse --verify --quiet "HEAD^1^{commit}") \
    || ! git rev-parse --verify --quiet "$QUEUE_BASE^{commit}" >/dev/null \
    || ! git merge-base --is-ancestor "$QUEUE_BASE" "$parent"; then
    echo "records: the queue's base commit $QUEUE_BASE is not an ancestor of HEAD^1 in the checkout; use actions/checkout with fetch-depth: 0" >&2
    exit 2
  fi
  base_arg="$parent"
fi
if [ -z "$queue" ] && [ -n "$base_arg" ] && ! git rev-parse --verify --quiet "$base_arg^{commit}" >/dev/null; then
  echo "records: base branch $base_arg is not in the checkout; use actions/checkout with fetch-depth: 0" >&2
  exit 2
fi

# garita picks a base for the run over every record too, to judge the change's
# class, and stops when it finds both origin/main and origin/master, so the
# branch is always named when it is known.
ci_args=()
if [ -z "$queue" ] && [ -n "$base_arg" ]; then
  ci_args=(--base "$base_arg")
elif [ -n "${DEFAULT_BRANCH:-}" ] && git rev-parse --verify --quiet "refs/remotes/origin/$DEFAULT_BRANCH^{commit}" >/dev/null; then
  ci_args=(--base "refs/remotes/origin/$DEFAULT_BRANCH")
fi

# Exits 0 when every blocking finding in the report is garita's zero-exit no-op,
# or its verdict that the class went unmet because this check examined nothing.
only_empty() {
  jq -e --arg check "$check" '[.findings[]? | select(.severity == "error")]
    | length > 0 and any(.rule == "no-op")
      and all((.rule == "no-op" and (.message | endswith("examined nothing")) and (.message | contains("exited with code") | not))
        or (.rule == "risk" and (.message | test("requires `" + $check + "`, which examined nothing, so the class is not met$"))))' "$1" >/dev/null 2>&1
}

# Exits 0 when the report's blocking findings are only the approval rule's, and
# garita's verdict that the class went unmet because this check failed.
only_approval() {
  jq -e --arg check "$check" '[.findings[]? | select(.severity == "error")]
    | length > 0 and any(.rule == "urzua/diff.decider-required")
      and all(.rule == "urzua/diff.decider-required"
        or (.rule == "risk" and (.message | test("requires `" + $check + "`, which failed, so the class is not met$"))))' "$1" >/dev/null 2>&1
}

codes=()
garita run --trigger ci ${ci_args[@]+"${ci_args[@]}"} "$check" >"$out/all.json"
all_code=$?
codes+=("garita run --trigger ci:$all_code")
cat "$out/all.json"

if [ -n "$base_arg" ]; then
  actors_args=()
  if [ -z "$queue" ] && [ "${ACTORS:-false}" = "true" ]; then
    if [ -z "${PR_NUMBER:-}" ]; then
      echo "::warning::records: actors is true but there is no pull request number, so no actors file was written"
    elif "$here/pr-actors.sh" "$out/actors.json"; then
      actors_args=(--actors "$out/actors.json")
    else
      echo "::warning::records: the actors file could not be written, so gated changes are judged without it"
    fi
  fi
  # The push trigger's scope is the change against --base, so urzua gets --base and --actors.
  garita run --trigger push --base "$base_arg" ${actors_args[@]+"${actors_args[@]}"} "$check" >"$out/base.json"
  base_code=$?
  cat "$out/base.json"
  if [ "$base_code" -eq 1 ] && [ "$all_code" -eq 0 ] && only_empty "$out/base.json" \
    && jq -e '(.examined.files // 0) > 0' "$out/all.json" >/dev/null 2>&1; then
    echo "::notice::records: the change touches no record, so the run against $base_arg examined nothing; the run over every record passed"
    base_code=0
  elif [ -n "$queue" ] && [ "$base_code" -eq 1 ] && only_approval "$out/base.json"; then
    echo "::notice::records: in the merge queue only the approval rule failed; it is judged on each pull request at its head"
    base_code=0
  fi
  codes+=("garita run --base $base_arg:$base_code")
fi

verdict=0
for entry in "${codes[@]}"; do
  name="${entry%:*}" code="${entry##*:}"
  case "$code" in
    0) ;;
    1) echo "::error::records: $name reported blocking findings"; [ "$verdict" -eq 2 ] || verdict=1 ;;
    *) echo "::error::records: $name could not run (exit $code); a gate that did not run is not a pass"; verdict=2 ;;
  esac
done
exit "$verdict"
