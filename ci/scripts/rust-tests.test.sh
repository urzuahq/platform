#!/usr/bin/env bash
# Planted cases for rust-tests.sh, the rust-tests action's body: a stub cargo
# records each call, so these check the arguments nextest and doctests get, the
# refusal of a bad partition or doctests value, and that a missing
# cargo-nextest fails instead of falling back.
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/rust-tests.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

indent() { sed "s/^/        /"; }

mkdir "$tmp/bin" "$tmp/nonextest"
cat > "$tmp/bin/cargo" <<'STUB'
#!/usr/bin/env bash
echo "cargo $*" >> "$CALLS"
case "$*" in
  *--doc*) [ "${LEAK_DOC:-}" != 1 ] || touch "$TMPDIR/p-doc" ;;
  *nextest*) [ "${LEAK_NX:-}" != 1 ] || touch "$TMPDIR/p-nx" ;;
esac
exit "${CARGO_EXIT:-0}"
STUB
printf '#!/bin/sh\n' > "$tmp/bin/cargo-nextest"
chmod +x "$tmp/bin/cargo" "$tmp/bin/cargo-nextest"
cp "$tmp/bin/cargo" "$tmp/nonextest/cargo"
sysbin=$(dirname "$(command -v find)"):/usr/bin:/bin

# usage: VAR=... expect want desc calls-text [path]
expect() {
  local want="$1" desc="$2" calls="$3" path="${4:-$tmp/bin}" out got
  : > "$tmp/calls"
  out=$(CALLS="$tmp/calls" TMPDIR="$tmp" PATH="$path:$sysbin" "$script" 2>&1); got=$?
  out+=$'\n'$(cat "$tmp/calls")
  if [ "$got" -ne "$want" ]; then
    echo "  FAIL  $desc (want exit $want, got $got)"; indent <<< "$out"; fail=1
  elif [ "$(cat "$tmp/calls")" != "$(printf '%b' "$calls")" ]; then
    echo "  FAIL  $desc (calls differ; want:)"; printf '%b\n' "$calls" | indent
    echo "        got:"; indent < "$tmp/calls"; fail=1
  else
    echo "  ok    $desc"
  fi
}

nx="cargo nextest run --workspace --locked --no-fail-fast"
doc="cargo test --doc --workspace --locked"
export LEAK_PREFIX=p-

PARTITION='' FILTER='' DOCTESTS=true expect 0 "one job runs nextest then doctests" "$nx\n$doc"
DOCTESTS=false expect 0 "doctests off" "$nx"
FILTER='not binary(acceptance)' expect 0 "a filter is passed as -E" "$nx -E not binary(acceptance)\n$doc"
PARTITION=1/3 expect 0 "shard 1 runs the doctests" "$nx --partition count:1/3\n$doc"
PARTITION=3/3 expect 0 "a later shard skips the doctests" "$nx --partition count:3/3"
PARTITION=2/12 FILTER='kind(lib)' expect 0 "filter and partition together" "$nx -E kind(lib) --partition count:2/12"
CARGO_EXIT=4 expect 4 "a nextest failure stops before doctests" "$nx"
LEAK_DOC=1 expect 1 "a doctest leak fails" "$nx\n$doc"
LEAK_NX=1 expect 1 "a nextest leak fails before doctests" "$nx"
LEAK_NX=1 CARGO_EXIT=4 expect 1 "a nextest leak with a failing nextest gives 1" "$nx"
for bad in 0/3 4/3 3 a/b 1/0 01/3 -1/3 1/3/5 ' 1/3' 'count:1/3'; do
  PARTITION="$bad" expect 2 "partition '$bad' is refused" ""
done
DOCTESTS=yes expect 2 "doctests must be true or false" ""
LEAK_PREFIX='' expect 2 "the leak prefix is required" ""
expect 2 "a missing cargo-nextest fails" "" "$tmp/nonextest"

if [ "$fail" -eq 0 ]; then echo "rust-tests: all cases passed"; else echo "rust-tests: FAILURES"; fi
exit "$fail"
