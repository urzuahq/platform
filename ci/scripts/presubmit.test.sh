#!/usr/bin/env bash
# Cases for presubmit.sh over a scratch repository and a stub cargo: every named
# check runs and a failing one fails, the touched packages' dependents are
# tested without doctests, a fallback tests everything, an untouched workspace
# tests nothing, and a base that is missing cannot be judged.
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/presubmit.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

mkdir -p "$tmp/bin"
cat > "$tmp/bin/cargo" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  metadata) cat "$METADATA" ;;
  *) echo "$PWD $*" >> "$STUB_DIR/test-calls"; exit "${TESTS_EXIT:-0}" ;;
esac
STUB
printf '#!/bin/sh\n' > "$tmp/bin/cargo-nextest"
chmod +x "$tmp/bin/cargo" "$tmp/bin/cargo-nextest"
jq -n '{
  workspace_root: "/ws", workspace_members: ["a", "b", "c"],
  packages: [
    {id: "a", name: "a", manifest_path: "/ws/crates/a/Cargo.toml", dependencies: []},
    {id: "b", name: "b", manifest_path: "/ws/crates/b/Cargo.toml", dependencies: []},
    {id: "c", name: "c", manifest_path: "/ws/crates/c/Cargo.toml", dependencies: []}
  ]}' > "$tmp/metadata.json"

g() { git -C "$repo" -c user.name=t -c user.email=t@t "$@"; }

new_repo() {
  repo="$tmp/repo-$RANDOM$RANDOM"
  git init -q -b main "$repo"
  mkdir -p "$repo/rust/crates/a/src" "$repo/rust/crates/b/src" "$repo/rust/crates/c/src" "$repo/docs"
  for f in rust/Cargo.toml rust/Cargo.lock rust/crates/a/src/lib.rs rust/crates/b/src/lib.rs \
    rust/crates/c/src/lib.rs docs/readme.md; do
    echo x > "$repo/$f"
  done
  g add -A
  g commit -q -m base
  g update-ref refs/remotes/origin/main HEAD
  g checkout -q -b work
}

change() { # commit these paths
  local p
  for p in "$@"; do echo "$RANDOM" >> "$repo/$p"; done
  g add -A
  g commit -q -m change
}

run() { # presubmit args, then env assignments after --env
  rm -f "$tmp/test-calls" "$tmp/checks"
  local args=() envs=()
  while [ "$#" -gt 0 ] && [ "$1" != --env ]; do args+=("$1"); shift; done
  [ "$#" -gt 0 ] && { shift; envs=("$@"); }
  (cd "$repo" && env PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" METADATA="$tmp/metadata.json" \
    ${envs[@]+"${envs[@]}"} "$script" "${args[@]}" > "$tmp/stdout" 2>&1)
}

expect() { # description got want [want-test-call-substring or "none"]
  local desc="$1" got="$2" want="$3" calls
  calls=$(cat "$tmp/test-calls" 2>/dev/null)
  if [ "$got" -ne "$want" ]; then
    echo "  FAIL  $desc (want exit $want, got $got)"; sed 's/^/          /' "$tmp/stdout"; fail=1; return
  fi
  if [ "${4:-}" = none ] && [ -n "$calls" ]; then
    echo "  FAIL  $desc (tests ran: $calls)"; fail=1; return
  fi
  if [ -n "${4:-}" ] && [ "$4" != none ] && ! grep -qF -- "$4" <<< "$calls"; then
    echo "  FAIL  $desc (want a test call with '$4', got: ${calls:-none})"; fail=1; return
  fi
  echo "  ok    $desc"
}

rust=(--workspace rust --leak-prefix t-)
check() { echo "--check"; echo "echo $1 >> $tmp/checks${2:+; exit $2}"; }

new_repo
change rust/crates/a/src/lib.rs
run "${rust[@]}"; expect "a touched package's dependents are tested" $? 0 "nextest run --workspace --locked --no-fail-fast -E rdeps(=a)"
if grep -q -- '--doc' "$tmp/test-calls"; then echo "  FAIL  presubmit runs no doctests"; fail=1; else echo "  ok    presubmit runs no doctests"; fi
if grep -q "^$repo/rust " "$tmp/test-calls"; then echo "  ok    the tests run in the workspace"; else echo "  FAIL  the tests run in the workspace"; fail=1; fi

echo y >> "$repo/rust/crates/c/src/lib.rs"
run "${rust[@]}"; expect "an uncommitted change counts" $? 0 "rdeps(=a) | rdeps(=c)"

new_repo
change rust/Cargo.lock
run "${rust[@]}"; expect "a fallback tests every package" $? 0 "nextest run --workspace --locked --no-fail-fast"
if grep -q -- ' -E ' "$tmp/test-calls"; then echo "  FAIL  a fallback runs no filter"; fail=1; else echo "  ok    a fallback runs no filter"; fi

new_repo
change docs/readme.md
run "${rust[@]}"; expect "a change in no package runs no tests" $? 0 none

new_repo
change rust/crates/b/src/lib.rs
run "${rust[@]}" --env TESTS_EXIT=100; expect "a failing test fails presubmit" $? 1

mapfile -t ok1 < <(check one)
mapfile -t bad < <(check two 3)
mapfile -t ok3 < <(check three)
run "${ok1[@]}" "${bad[@]}" "${ok3[@]}"; expect "a failing check fails presubmit" $? 1 none
if [ "$(paste -sd' ' "$tmp/checks")" = "one two three" ]; then echo "  ok    every check runs, in order"; else echo "  FAIL  every check runs, in order ($(paste -sd' ' "$tmp/checks" 2>/dev/null))"; fail=1; fi
run "${ok1[@]}" "${ok3[@]}"; expect "passing checks without a workspace pass" $? 0 none

new_repo
change rust/crates/c/src/lib.rs
g tag origin/main HEAD
run --check true
if grep -q 'files=1 ' "$tmp/stdout"; then
  echo "  ok    a tag that takes origin/main's name does not hide the change"
else
  echo "  FAIL  a tag that takes origin/main's name hides the change"; sed 's/^/          /' "$tmp/stdout"; fail=1
fi
run --base origin/nope; expect "a missing base cannot be judged" $? 2
run --workspace rust; expect "a workspace without a leak prefix is refused" $? 2
run --bogus x; expect "an unknown argument is refused" $? 2
run --check; expect "an option without its value is refused" $? 2
g checkout -q --orphan lone; g rm -rq --cached . >/dev/null; g commit -q --allow-empty -m lone
run; expect "a base with no shared history cannot be judged" $? 2

if [ "$fail" -eq 0 ]; then echo "presubmit: all cases passed"; else echo "presubmit: FAILURES"; fi
exit "$fail"
