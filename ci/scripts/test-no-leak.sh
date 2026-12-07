#!/usr/bin/env bash
# Runs a command under a fresh TMPDIR and fails when it leaves an entry named
# <prefix>* there, even if the command itself failed. Other entries, such as
# compiler scratch, are ignored. Otherwise exits with the command's status.
# usage: test-no-leak.sh <prefix> <command> [args...]
set -uo pipefail

if [ $# -lt 2 ] || [ -z "$1" ]; then
  echo "usage: test-no-leak.sh <prefix> <command> [args...]" >&2
  exit 2
fi
prefix="$1"
# find -name treats the prefix as a pattern; a / or glob character would not match the prefix literally.
if ! [[ "$prefix" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "test-no-leak: the prefix must match [A-Za-z0-9._-]+, not '$prefix'" >&2
  exit 2
fi
shift

guard=$(mktemp -d "${TMPDIR:-/tmp}/leakguard.XXXXXX") || exit 2
trap 'rm -rf "$guard"' EXIT

TMPDIR="$guard" "$@"
status=$?

leaked=$(find "$guard" -mindepth 1 -maxdepth 1 -name "$prefix*" | sort)
if [ -n "$leaked" ]; then
  echo "test-no-leak: the command left $(wc -l <<< "$leaked" | tr -d ' ') '$prefix*' entries in its TMPDIR (first 20):" >&2
  head -n 20 <<< "$leaked" | while IFS= read -r e; do echo "  ${e##*/}"; done >&2
  exit 1
fi
exit "$status"
