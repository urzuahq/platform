#!/usr/bin/env bash
# Cases for changes.sh over scratch repositories and a stub cargo: the lane per
# event, every fallback to full, the touched packages, a shared package, and a
# checkout or base that cannot be judged.
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/changes.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

mkdir -p "$tmp/bin"
cat > "$tmp/bin/cargo" <<'STUB'
#!/usr/bin/env bash
echo "$PWD $*" >> "$STUB_DIR/cargo-calls"
[ -n "${CARGO_DOWN:-}" ] && exit 101
cat "$METADATA"
STUB
chmod +x "$tmp/bin/cargo"

g() { git -C "$repo" -c user.name=t -c user.email=t@t "$@"; }

# A workspace at $1 (relative, "" for the root): a depends on b; c and d stand
# alone, d nested inside c's directory.
new_repo() {
  local ws="$1" root
  repo="$tmp/repo-$RANDOM$RANDOM"
  git init -q -b main "$repo"
  root="$repo${ws:+/$ws}"
  mkdir -p "$root/crates/a/src" "$root/crates/b/src" "$root/crates/c/sub/d/src" "$root/crates/c/src" \
    "$repo/docs" "$repo/schemas"
  for f in Cargo.toml Cargo.lock crates/a/Cargo.toml crates/a/src/lib.rs crates/b/Cargo.toml \
    crates/b/src/lib.rs crates/c/Cargo.toml crates/c/src/lib.rs crates/c/sub/d/Cargo.toml \
    crates/c/sub/d/src/lib.rs; do
    echo x > "$root/$f"
  done
  echo x > "$repo/docs/readme.md"
  echo x > "$repo/schemas/s.schema.json"
  jq -n --arg r "/ws" '{
    workspace_root: $r,
    workspace_members: ["a", "b", "c", "d"],
    packages: [
      {id: "a", name: "a", manifest_path: ($r + "/crates/a/Cargo.toml"),
       dependencies: [{name: "b", source: null, path: ($r + "/crates/b")}, {name: "serde", source: "registry"}]},
      {id: "b", name: "b", manifest_path: ($r + "/crates/b/Cargo.toml"), dependencies: []},
      {id: "c", name: "c", manifest_path: ($r + "/crates/c/Cargo.toml"), dependencies: []},
      {id: "d", name: "d", manifest_path: ($r + "/crates/c/sub/d/Cargo.toml"), dependencies: []}
    ]}' > "$tmp/metadata.json"
  g add -A
  g commit -q -m base
  base=$(g rev-parse HEAD)
}

change() { # paths to write, as a new commit
  local p
  for p in "$@"; do mkdir -p "$(dirname "$repo/$p")"; echo "$RANDOM" >> "$repo/$p"; done
  g add -A
  g commit -q -m change
}

run() { # env assignments
  rm -f "$tmp/cargo-calls" "$tmp/out"
  (cd "$repo" && env PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" METADATA="$tmp/metadata.json" \
    GITHUB_OUTPUT="$tmp/out" "$@" "$script" > "$tmp/stdout" 2>&1)
}

out() { # name: a single-line output's value
  sed -n "s/^$1=//p" "$tmp/out"
}

expect() { # description got-exit want-exit [mode full packages]
  local desc="$1" got="$2" want="$3" have
  if [ "$got" -ne "$want" ]; then
    echo "  FAIL  $desc (want exit $want, got $got)"; sed 's/^/          /' "$tmp/stdout"; fail=1; return
  fi
  if [ "$#" -gt 3 ]; then
    have="$(out mode) $(out full) [$(out packages)]"
    if [ "$have" != "$4 $5 [$6]" ]; then
      echo "  FAIL  $desc (want $4 $5 [$6], got $have)"; sed 's/^/          /' "$tmp/stdout"; fail=1; return
    fi
  fi
  echo "  ok    $desc"
}

ws() { run EVENT=pull_request BASE_SHA="$base" WORKING_DIRECTORY=. "$@"; }

new_repo ""
change crates/a/src/lib.rs
ws; expect "a pull request touching one package is fast, with that package" $? 0 fast false a
if sed -n '/^files<</,$p' "$tmp/out" | grep -qx 'crates/a/src/lib.rs'; then echo "  ok    files lists the change"; else echo "  FAIL  files lists the change"; fail=1; fi
if grep -q -- '--no-deps' "$tmp/cargo-calls" && grep -q -- '--offline' "$tmp/cargo-calls"; then echo "  ok    cargo metadata runs offline without dependencies"; else echo "  FAIL  cargo metadata runs offline without dependencies"; fail=1; fi

run EVENT=merge_group BASE_SHA="$base" WORKING_DIRECTORY=.; expect "a merge-group run is full" $? 0 full true ""
if [ ! -e "$tmp/cargo-calls" ]; then echo "  ok    a full run never reads cargo metadata"; else echo "  FAIL  a full run never reads cargo metadata"; fail=1; fi
if sed -n '/^files<</,$p' "$tmp/out" | grep -qx 'crates/a/src/lib.rs'; then echo "  ok    a full run still lists the files"; else echo "  FAIL  a full run still lists the files"; fail=1; fi
run EVENT=push BASE_SHA="$base" WORKING_DIRECTORY=.; expect "a push is full" $? 0 full true ""
run EVENT=push BASE_SHA=0000000000000000000000000000000000000000; expect "a push with an all-zero before is full" $? 0 full true ""
run EVENT=schedule; expect "a scheduled run is full" $? 0 full true ""
run EVENT=workflow_dispatch; expect "a manual run is full" $? 0 full true ""
run EVENT=pull_request; expect "a pull request without a base cannot be judged" $? 2

for p in Cargo.lock rust-toolchain.toml rust-toolchain .github/workflows/ci.yml ci/scripts/x.sh \
  Cargo.toml deny.toml clippy.toml rustfmt.toml .rustfmt.toml .cargo/config.toml Makefile \
  crates/a/tests/common/mod.rs tests/common/mod.rs schemas/s.schema.json crates/a/s.schema.json; do
  new_repo ""
  change "$p"
  ws; expect "touching $p falls back to full" $? 0 fast true ""
done

new_repo ""
change crates/a/Cargo.toml
ws; expect "a member's own Cargo.toml is that member" $? 0 fast false a
new_repo ""
change crates/a/testdata/x.json
ws; expect "testdata is not a harness" $? 0 fast false a
new_repo ""
change crates/a/src/lib.rs crates/c/src/lib.rs
ws; expect "two packages are listed sorted" $? 0 fast false "a c"
new_repo ""
change crates/c/sub/d/src/lib.rs
ws; expect "a nested package is itself, not its parent" $? 0 fast false d
new_repo ""
change crates/b/src/lib.rs
ws; expect "a package another member depends on is shared and full" $? 0 fast true ""
new_repo ""
change docs/readme.md
ws; expect "a file in no package touches none" $? 0 fast false ""

new_repo ""
g rm -q crates/c/src/lib.rs; g commit -q -m del
ws; expect "a deletion falls back to full" $? 0 fast true ""
new_repo ""
g mv crates/c/src/lib.rs crates/c/src/main.rs; g commit -q -m mv
ws; expect "a rename falls back to full" $? 0 fast true ""

new_repo ""
mapfile -t many < <(seq -f 'crates/a/src/f%g.rs' 1 30)
change "${many[@]}"
ws; expect "thirty files stay fast" $? 0 fast false a
new_repo ""
mapfile -t many < <(seq -f 'crates/a/src/f%g.rs' 1 31)
change "${many[@]}"
ws; expect "thirty-one files fall back to full" $? 0 fast true ""

new_repo ""
change crates/c/src/lib.rs
ws FULL_PATHS=$'# comment\n\n  crates/c/**  \n'; expect "a full-paths glob forces full" $? 0 fast true ""
ws FULL_PATHS='crates/a/**'; expect "a full-paths glob that misses stays fast" $? 0 fast false c
ws FULL_PATHS='crates/*.rs'; expect "a single * stops at /" $? 0 fast false c

new_repo ""
change crates/a/src/lib.rs
run EVENT=pull_request BASE_SHA="$base"; expect "without a workspace no package is read" $? 0 fast false ""
if [ ! -e "$tmp/cargo-calls" ]; then echo "  ok    a repository that is not Rust never runs cargo"; else echo "  FAIL  a repository that is not Rust never runs cargo"; fail=1; fi
ws CARGO_DOWN=1; expect "cargo metadata failing cannot judge" $? 2
run EVENT=pull_request BASE_SHA="$base" WORKING_DIRECTORY=nope; expect "a workspace without Cargo.toml is refused" $? 2

new_repo rust
change rust/crates/c/src/lib.rs
run EVENT=pull_request BASE_SHA="$base" WORKING_DIRECTORY=rust/; expect "a workspace in a subdirectory maps its packages" $? 0 fast false c
if grep -q "^$repo/rust " "$tmp/cargo-calls"; then echo "  ok    cargo metadata runs in the workspace"; else echo "  FAIL  cargo metadata runs in the workspace"; fail=1; fi
new_repo rust
change rust/Cargo.toml
run EVENT=pull_request BASE_SHA="$base" WORKING_DIRECTORY=rust; expect "the workspace's root Cargo.toml falls back to full" $? 0 fast true ""
new_repo rust
change Cargo.toml docs/readme.md
run EVENT=pull_request BASE_SHA="$base" WORKING_DIRECTORY=rust; expect "a Cargo.toml outside the workspace is not its root" $? 0 fast false ""

submodule() { # path, commit id: a submodule at that commit, which the repository's settings ignore
  printf '[submodule "s"]\n\tpath = %s\n\turl = ./s\n\tignore = all\n' "$1" > "$repo/.gitmodules"
  g add .gitmodules
  g update-index --add --cacheinfo "160000,$2,$1"
  g commit -q -m submodule
}
old_id=1111111111111111111111111111111111111111
new_id=2222222222222222222222222222222222222222
for at in vendor/s crates/a/s; do
  new_repo ""
  submodule "$at" "$old_id"
  base=$(g rev-parse HEAD)
  submodule "$at" "$new_id"
  ws; expect "a moved submodule at $at that the settings ignore falls back to full" $? 0 fast true ""
  grep -qx "$at" "$tmp/out" || { echo "  FAIL  the moved submodule at $at is listed"; fail=1; }
done

new_repo ""
echo y >> "$repo/crates/a/src/lib.rs"
echo y > "$repo/crates/c/src/new.rs"
ws WORKTREE=true; expect "the working tree and untracked files count for presubmit" $? 0 fast false "a c"
ws; expect "without WORKTREE only commits count" $? 0 fast false ""

new_repo ""
change crates/a/src/lib.rs
git clone -q --depth 1 "file://$repo" "$tmp/shallow"
repo="$tmp/shallow"
ws; expect "a shallow checkout cannot judge" $? 2
grep -q 'fetch-depth: 0' "$tmp/stdout" || { echo "  FAIL  the shallow refusal names fetch-depth: 0"; fail=1; }
new_repo ""
run EVENT=pull_request BASE_SHA=1234567890123456789012345678901234567890; expect "a base missing from the checkout cannot judge" $? 2
(cd "$tmp" && env EVENT=pull_request BASE_SHA=x GITHUB_OUTPUT="$tmp/out" "$script" >/dev/null 2>&1); expect "outside a git checkout" $? 2
run BASE_SHA="$base"; expect "no event cannot judge" $? 2

if [ "$fail" -eq 0 ]; then echo "changes: all cases passed"; else echo "changes: FAILURES"; fi
exit "$fail"
