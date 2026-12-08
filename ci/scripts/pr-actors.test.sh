#!/usr/bin/env bash
# Cases for pr-actors.sh over a stub gh: only a reviewer's latest decisive
# review on the head commit counts, and an unreadable API or a missing author
# writes no usable file and fails.
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/pr-actors.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *"/reviews"*) [ -f "$STUB_DIR/reviews.json" ] && cat "$STUB_DIR/reviews.json" || exit 1 ;;
  *) [ -f "$STUB_DIR/pull.json" ] && cat "$STUB_DIR/pull.json" || exit 1 ;;
esac
STUB
chmod +x "$tmp/bin/gh"
fail=0

run() { # writes pull.json and reviews.json (absent when "-"), runs the script
  rm -f "$tmp/pull.json" "$tmp/reviews.json" "$tmp/out.json"
  [ "$1" = - ] || printf '%s' "$1" > "$tmp/pull.json"
  [ "$2" = - ] || printf '%s' "$2" > "$tmp/reviews.json"
  PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" REPO=o/r PR_NUMBER=7 "$script" "$tmp/out.json" 2>/dev/null
}

expect() { # want-exit description want-json-or-empty
  local want="$1" desc="$2" json="$3" got="$4" have
  have=$(jq -cS . "$tmp/out.json" 2>/dev/null)
  if [ "$got" -ne "$want" ] || { [ -n "$json" ] && [ "$have" != "$(jq -cS . <<< "$json")" ]; }; then
    echo "  FAIL  $desc (want exit $want, got $got; file $have)"; fail=1
  else
    echo "  ok    $desc"
  fi
}

pull='{"user":{"login":"alice"},"head":{"sha":"h2"}}'
review() { printf '{"user":{"login":"%s"},"state":"%s","commit_id":"%s","submitted_at":"%s"}' "$@"; }

run "$pull" "[$(review bob APPROVED h2 2026-01-01T00:00:00Z)]"; got=$?
expect 0 "an approval on the head commit" '{"schema":1,"pr_author":"alice","head_sha":"h2","approvers":["bob"]}' "$got"

run "$pull" "[$(review bob APPROVED h1 2026-01-01T00:00:00Z)]"; got=$?
expect 0 "an approval before a later push is stale" '{"schema":1,"pr_author":"alice","head_sha":"h2","approvers":[]}' "$got"

run "$pull" "[$(review bob APPROVED h2 2026-01-01T00:00:00Z),$(review bob CHANGES_REQUESTED h2 2026-01-02T00:00:00Z)]"; got=$?
expect 0 "a later change request withdraws an approval" '{"schema":1,"pr_author":"alice","head_sha":"h2","approvers":[]}' "$got"

run "$pull" "[$(review bob CHANGES_REQUESTED h2 2026-01-02T00:00:00Z),$(review bob APPROVED h2 2026-01-01T00:00:00Z)]"; got=$?
expect 0 "the latest review by date counts, not the last listed" '{"schema":1,"pr_author":"alice","head_sha":"h2","approvers":[]}' "$got"

run "$pull" "[$(review bob APPROVED h2 2026-01-01T00:00:00Z),$(review bob COMMENTED h2 2026-01-02T00:00:00Z)]"; got=$?
expect 0 "a later comment leaves an approval standing" '{"schema":1,"pr_author":"alice","head_sha":"h2","approvers":["bob"]}' "$got"

run "$pull" "[$(review bob APPROVED h2 2026-01-01T00:00:00Z),$(review bob DISMISSED h2 2026-01-02T00:00:00Z)]"; got=$?
expect 0 "a dismissed approval does not count" '{"schema":1,"pr_author":"alice","head_sha":"h2","approvers":[]}' "$got"

run - "[]"; got=$?
expect 1 "an unreadable pull request" "" "$got"

run "$pull" -; got=$?
expect 1 "unreadable reviews" "" "$got"

run '{"user":null,"head":{"sha":"h2"}}' "[]"; got=$?
expect 1 "no author" "" "$got"

rm -f "$tmp/out.json"
PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" REPO=o/r "$script" "$tmp/out.json" 2>/dev/null; got=$?
expect 1 "no pull request number" "" "$got"

if [ "$fail" -eq 0 ]; then echo "pr-actors: all cases passed"; else echo "pr-actors: FAILURES"; fi
exit "$fail"
