#!/usr/bin/env bash
# Runs a Rust workspace's nextest suite, then its doctests, each under
# test-no-leak.sh. Read from the environment:
#   LEAK_PREFIX  required; the TMPDIR entry prefix a test must clean up
#   PARTITION    empty, or i/n for nextest's --partition count:i/n
#   FILTER       empty, or a nextest filterset passed as -E
#   DOCTESTS     true or false; when sharded only shard 1 runs them
set -uo pipefail

guard="$(cd "$(dirname "$0")" && pwd)/test-no-leak.sh"
partition="${PARTITION:-}"
filter="${FILTER:-}"
doctests="${DOCTESTS:-true}"

die() { echo "rust-tests: $*" >&2; exit 2; }

[ -n "${LEAK_PREFIX:-}" ] || die "LEAK_PREFIX is required"
case "$doctests" in true|false) ;; *) die "doctests must be true or false, not '$doctests'" ;; esac

shard=1
if [ -n "$partition" ]; then
  [[ "$partition" =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ ]] \
    || die "partition must be i/n with 1 <= i <= n, not '$partition'"
  shard=${BASH_REMATCH[1]}
  [ "$shard" -le "${BASH_REMATCH[2]}" ] \
    || die "partition must be i/n with 1 <= i <= n, not '$partition'"
fi

command -v cargo-nextest >/dev/null \
  || die "cargo-nextest is not on PATH; install it with ci/actions/install-nextest"

args=(cargo nextest run --workspace --locked --no-fail-fast)
[ -z "$filter" ] || args+=(-E "$filter")
[ -z "$partition" ] || args+=(--partition "count:$partition")
"$guard" "$LEAK_PREFIX" "${args[@]}" || exit $?

if [ "$doctests" = true ] && [ "$shard" -eq 1 ]; then
  "$guard" "$LEAK_PREFIX" cargo test --doc --workspace --locked || exit $?
fi
