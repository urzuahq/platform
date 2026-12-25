#!/usr/bin/env bash
# RFC-1 R12's `make presubmit`: the fast path over the change against a base,
# origin/main unless --base names another, the working tree and untracked files
# included. changes.sh lists the change and its touched packages, the checks
# the repository names run, and then, for a Rust workspace, the touched
# packages' tests and their dependents' tests under rust-tests.sh, every test
# when the change falls back to full, without doctests.
#
# usage: presubmit.sh [--base REF] [--workspace DIR --leak-prefix PREFIX]
#                     [--check COMMAND]...
#   --check      a format, lint or drift hook, run with bash -c from the
#                repository root; repeatable, and every one runs
#   --workspace  the Cargo workspace root, relative to the repository root
#   FULL_PATHS   newline-separated globs that also force full, as in changes.sh
#
# exit: 0 every check and test passed; 1 one failed; 2 bad invocation or a
#       change that cannot be listed.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
die() { echo "presubmit: $*" >&2; exit 2; }

base=refs/remotes/origin/main
workspace=""
leak_prefix=""
checks=()
while [ "$#" -gt 0 ]; do
  [ "$#" -ge 2 ] || die "$1 needs a value"
  case "$1" in
    --base) base="$2" ;;
    --workspace) workspace="$2" ;;
    --leak-prefix) leak_prefix="$2" ;;
    --check) checks+=("$2") ;;
    *) die "unknown argument $1" ;;
  esac
  shift 2
done
[ -z "$workspace" ] || [ -n "$leak_prefix" ] || die "--workspace needs --leak-prefix, the TMPDIR prefix its tests clean up"

top=$(git rev-parse --show-toplevel 2>/dev/null) || die "not a git checkout"
cd "$top" || die "cannot enter $top"
git rev-parse --verify --quiet "$base^{commit}" >/dev/null \
  || die "$base is not in the checkout; run git fetch origin"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
EVENT=pull_request BASE_SHA="$base" WORKTREE=true WORKING_DIRECTORY="$workspace" \
  GITHUB_OUTPUT="$tmp/out" "$here/changes.sh" || exit 2
full=$(sed -n 's/^full=//p' "$tmp/out")
packages=$(sed -n 's/^packages=//p' "$tmp/out")

failed=()
for check in "${checks[@]+"${checks[@]}"}"; do
  echo "presubmit: $check"
  bash -c "$check" || failed+=("$check")
done

if [ -n "$workspace" ]; then
  filter=""
  for p in $packages; do filter+="${filter:+ | }rdeps(=$p)"; done
  if [ "$full" != true ] && [ -z "$filter" ]; then
    echo "presubmit: the change touches no package, so no tests run"
  else
    echo "presubmit: tests over ${filter:-every package}"
    (cd "$workspace" && LEAK_PREFIX="$leak_prefix" FILTER="$filter" DOCTESTS=false "$here/rust-tests.sh") \
      || failed+=("the tests")
  fi
fi

if [ "${#failed[@]}" -gt 0 ]; then
  printf 'presubmit: FAILED: %s\n' "${failed[@]}" >&2
  exit 1
fi
echo "presubmit: passed"
