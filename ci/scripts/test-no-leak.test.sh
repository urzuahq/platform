#!/usr/bin/env bash
# Planted cases for test-no-leak.sh: a command that leaves a prefixed entry in
# its TMPDIR fails even when the command passed or failed on its own; anything
# else exits with the command's status.
# shellcheck disable=SC2016  # the planted commands expand $TMPDIR in the guarded shell
set -uo pipefail

guard="$(cd "$(dirname "$0")" && pwd)/test-no-leak.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

indent() { sed "s/^/        /"; }

expect() { # want-exit description text [guard args...]
  local want="$1" desc="$2" text="$3" out got
  shift 3
  out=$(TMPDIR="$tmp" "$guard" "$@" 2>&1); got=$?
  if [ "$got" -ne "$want" ]; then
    echo "  FAIL  $desc (want exit $want, got $got)"; indent <<< "$out"; fail=1
  elif [ -n "$text" ] && ! grep -Fq -- "$text" <<< "$out"; then
    echo "  FAIL  $desc (output lacks '$text')"; indent <<< "$out"; fail=1
  else
    echo "  ok    $desc"
  fi
}

expect 1 "a leaked entry" "p-left" p- sh -c 'mkdir "$TMPDIR/p-left"'
expect 1 "a leak and a failing command" "p-left" p- sh -c 'touch "$TMPDIR/p-left"; exit 3'
expect 0 "a clean pass" "" p- true
expect 3 "a clean failure keeps the command's status" "" p- sh -c 'exit 3'
expect 0 "an entry without the prefix is ignored" "" p- sh -c 'mkdir "$TMPDIR/rustcXYZ" "$TMPDIR/xp-1"'
expect 1 "only the first 20 leaks are listed" "25 'p-*' entries" p- sh -c 'for i in $(seq 25); do touch "$TMPDIR/p-$i"; done'
expect 1 "a nested prefixed entry under a leak counts once" "1 'p-*'" p- sh -c 'mkdir -p "$TMPDIR/p-a/p-b"'
expect 0 "a prefixed entry below depth 1 is ignored" "" p- sh -c 'mkdir -p "$TMPDIR/scratch/p-b"'
expect 2 "no prefix" "usage" "" true
expect 2 "no command" "usage" p-
for bad in a/ '*' '[x]' 'p *'; do
  expect 2 "prefix '$bad' is refused" "must match" "$bad" true
done

listed=$(TMPDIR="$tmp" "$guard" p- sh -c 'for i in $(seq 25); do touch "$TMPDIR/p-$i"; done' 2>&1 | grep -c '^  p-')
if [ "$listed" -ne 20 ]; then echo "  FAIL  lists 20 of 25 leaks (listed $listed)"; fail=1; else echo "  ok    lists 20 of 25 leaks"; fi

left=$(find "$tmp" -mindepth 1 -maxdepth 1 -name 'leakguard.*' | wc -l)
if [ "$left" -ne 0 ]; then echo "  FAIL  the guard removes its TMPDIR ($left left)"; fail=1; else echo "  ok    the guard removes its TMPDIR"; fi

if [ "$fail" -eq 0 ]; then echo "test-no-leak: all cases passed"; else echo "test-no-leak: FAILURES"; fi
exit "$fail"
