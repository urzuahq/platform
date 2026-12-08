#!/usr/bin/env bash
# Cases for records.sh over a stub garita: the right two runs, the actors file
# only when asked and readable, a shallow checkout or a missing base refused,
# and a gate that fails on blocking findings or a run that could not run.
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/records.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
cat > "$tmp/bin/garita" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$STUB_DIR/calls"
echo '{"status":"stub"}'
case "$*" in
  *"--trigger push"*) exit "${BASE_EXIT:-0}" ;;
  *) exit "${ALL_EXIT:-0}" ;;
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
run "$tmp/full"; got=$?
expect 0 "a push checks every record only" "$got" "$all"

run "$tmp/full" BASE_REF=main; got=$?
expect 0 "a pull request also checks the change against its base" "$got" "$all|run --trigger push --base origin/main records"

run "$tmp/full" BASE_REF=main ACTORS=true PR_NUMBER=7; got=$?
expect 0 "actors are written and passed on a base run" "$got" "$all|run --trigger push --base origin/main --actors $tmp/out/actors.json records"
jq -e '.pr_author == "alice"' "$tmp/out/actors.json" >/dev/null || { echo "  FAIL  the actors file names the author"; fail=1; }

run "$tmp/full" BASE_REF=main ACTORS=true PR_NUMBER=7 GH_DOWN=1; got=$?
expect 0 "an unreadable API runs without actors, for urzua to judge" "$got" "$all|run --trigger push --base origin/main records"

run "$tmp/full" BASE_REF=main ACTORS=true; got=$?
expect 0 "a merge-queue run has no pull request and writes no actors" "$got" "$all|run --trigger push --base origin/main records"

run "$tmp/full" BASE_REF=main CHECK=urzua; got=$?
expect 0 "the check name is passed through" "$got" "run --trigger ci urzua|run --trigger push --base origin/main urzua"

run "$tmp/full" BASE_REF=main BASE_EXIT=1; got=$?
expect 1 "blocking findings on the change fail the gate" "$got" "$all|run --trigger push --base origin/main records"

run "$tmp/full" BASE_REF=main ALL_EXIT=1; got=$?
expect 1 "blocking findings over every record fail the gate, and the base run still runs" "$got" "$all|run --trigger push --base origin/main records"

run "$tmp/full" BASE_REF=main ALL_EXIT=2 BASE_EXIT=1; got=$?
expect 2 "a run that could not run outranks blocking findings" "$got" "$all|run --trigger push --base origin/main records"

run "$tmp/full" ALL_EXIT=3; got=$?
expect 2 "an unexpected exit is not a pass" "$got" "$all"

run "$tmp/shallow" BASE_REF=main; got=$?
expect 2 "a shallow checkout is refused before garita runs" "$got" ""

run "$tmp/full" BASE_REF=nope; got=$?
expect 2 "a base branch missing from the checkout is refused" "$got" ""

run "$tmp" BASE_REF=main; got=$?
expect 2 "outside a git checkout" "$got" ""

if [ "$fail" -eq 0 ]; then echo "records: all cases passed"; else echo "records: FAILURES"; fi
exit "$fail"
