#!/usr/bin/env bash
# The records gate (RFC-1 R10): garita runs the repository's urzua check twice,
# as `urzua check` over every record and, with a base branch, as
# `urzua check --base origin/<base>` over the change, with the pull request's
# actors when asked. Both reports are printed; either failing fails the gate.
# A merge-group run checks every record only: the approval rule is judged on
# the pull request, and the queue checks every record.
#
#   EVENT     the event name; merge_group skips the run over the change
#   BASE_REF  the base branch name, empty on a push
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
base="${BASE_REF:-}"
[ "${EVENT:-}" = merge_group ] && base=""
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
if [ -n "$base" ] && ! git rev-parse --verify --quiet "refs/remotes/origin/$base^{commit}" >/dev/null; then
  echo "records: base branch origin/$base is not in the checkout; use actions/checkout with fetch-depth: 0" >&2
  exit 2
fi

# Exits 0 when every blocking finding in the report is garita's zero-exit no-op.
only_empty() {
  jq -e '[.findings[]? | select(.severity == "error")]
    | length > 0 and all(.rule == "no-op" and (.message | endswith("examined nothing")) and (.message | contains("exited with code") | not))' "$1" >/dev/null 2>&1
}

codes=()
garita run --trigger ci "$check" >"$out/all.json"
all_code=$?
codes+=("garita run --trigger ci:$all_code")
cat "$out/all.json"

if [ -n "$base" ]; then
  actors_args=()
  if [ "${ACTORS:-false}" = "true" ]; then
    if [ -z "${PR_NUMBER:-}" ]; then
      echo "::warning::records: actors is true but there is no pull request number, so no actors file was written"
    elif "$here/pr-actors.sh" "$out/actors.json"; then
      actors_args=(--actors "$out/actors.json")
    else
      echo "::warning::records: the actors file could not be written, so gated changes are judged without it"
    fi
  fi
  # The push trigger's scope is the change against --base, so urzua gets --base and --actors.
  garita run --trigger push --base "origin/$base" ${actors_args[@]+"${actors_args[@]}"} "$check" >"$out/base.json"
  base_code=$?
  cat "$out/base.json"
  if [ "$base_code" -eq 1 ] && [ "$all_code" -eq 0 ] && only_empty "$out/base.json" \
    && jq -e '(.examined.files // 0) > 0' "$out/all.json" >/dev/null 2>&1; then
    echo "::notice::records: the change touches no record, so the run against origin/$base examined nothing; the run over every record passed"
    base_code=0
  fi
  codes+=("garita run --base origin/$base:$base_code")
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
