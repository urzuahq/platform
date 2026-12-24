#!/usr/bin/env bash
# Planted cases for changeset.sh: each builds a repository with a bare origin
# and a PR branch, and runs the script with a stub `gh` first on PATH.
# shellcheck disable=SC2329  # the edit functions run through a variable
set -uo pipefail

script="$(cd "$(dirname "$0")" && pwd)/changeset.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0
n=0

mkdir "$tmp/bin"
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
[ "${GH_FAIL:-}" != 1 ] || { echo "gh: boom" >&2; exit 1; }
[ "$1 $2 $3 $4" = "pr view $PR_NUMBER --repo" ] && [ "$5" = "$REPO" ] || { echo "gh: unexpected args: $*" >&2; exit 1; }
printf '%s' "${GH_LABELS:-}"
STUB
chmod +x "$tmp/bin/gh"

indent() { sed "s/^/        /"; }

# Runs a case: main holds the base files; $edit changes them on a PR branch.
# usage: expect want desc text edit paths-text [labels] [gh-fail] [setup]
expect() {
  local want="$1" desc="$2" text="$3" edit="$4" paths="$5" labels="${6:-}" ghfail="${7:-}" setup="${8:-}" dir out got
  n=$((n + 1))
  dir="$tmp/case$n"
  mkdir -p "$dir/seed"
  git init -q --bare "$dir/origin.git"
  git -C "$dir/seed" init -q -b main
  git -C "$dir/seed" config user.name t
  git -C "$dir/seed" config user.email t@example.com
  (
    cd "$dir/seed" || exit
    mkdir -p src docs a.b axb .changeset
    echo 1 > src/app.rs; echo 1 > docs/guide.md; echo 1 > a.b/f; echo 1 > axb/f
    echo 1 > .changeset/old.md
    git add -A && git commit -q -m base
    git remote add origin "$dir/origin.git"
    git push -q origin main
    git checkout -q -b pr
    $edit
    git add -A && git commit -q -m change
  )
  printf '%b' "$paths" > "$dir/paths"
  [ -z "$setup" ] || (cd "$dir/seed" && $setup)
  out=$(cd "$dir/seed" && PATH="$tmp/bin:$PATH" PR_NUMBER=7 REPO=o/r GH_LABELS="$labels" GH_FAIL="$ghfail" \
    "$script" "${PATHS_FILE:-$dir/paths}" "${BASE:-main}" 2>&1)
  got=$?
  if [ "$got" -ne "$want" ]; then
    echo "  FAIL  $desc (want exit $want, got $got)"; indent <<< "$out"
    fail=1
  elif [ -n "$text" ] && ! grep -Fq -- "$text" <<< "$out"; then
    echo "  FAIL  $desc (output lacks '$text')"; indent <<< "$out"
    fail=1
  else
    echo "  ok    $desc"
  fi
}

touch_src() { echo 2 >> src/app.rs; }
touch_docs() { echo 2 >> docs/guide.md; }
touch_src_add_fragment() { echo 2 >> src/app.rs; echo x > .changeset/new.md; }
touch_src_nested_md() { echo 2 >> src/app.rs; mkdir -p .changeset/sub; echo x > .changeset/sub/new.md; }
touch_src_modify_fragment() { echo 2 >> src/app.rs; echo 2 >> .changeset/old.md; }
move_out() { mkdir -p elsewhere && git mv src/app.rs elsewhere/app.rs; }
touch_axb() { echo 2 >> axb/f; }
touch_ab() { echo 2 >> a.b/f; }
move_submodule() {
  printf '[submodule "s"]\n\tpath = src/s\n\turl = ./s\n\tignore = all\n' > .gitmodules
  git add .gitmodules
  git update-index --add --cacheinfo 160000,1111111111111111111111111111111111111111,src/s
  git commit -q -m submodule
  git push -q origin pr:main
  git update-index --cacheinfo 160000,2222222222222222222222222222222222222222,src/s
  git commit -q -m move
  mkdir -p src/s
}
shadow_base() { git tag origin/main pr; }
cut_history() { git checkout -q --orphan alone && git commit -q -m alone; }
drop_origin_ref() { git update-ref -d refs/remotes/origin/main; }

rp=$'src/\n'
expect 0 "no release path touched" "no release path touched" touch_docs "$rp"
expect 0 "touched, a fragment added" "fragment added: .changeset/new.md" touch_src_add_fragment "$rp"
expect 0 "touched, the label present" "label no-changeset present" touch_src "$rp" $'bug\nno-changeset\n'
expect 1 "touched, neither fragment nor label" "knope document-change" touch_src "$rp" $'bug\n'
expect 1 "the message names the release path" "touches release path 'src/'" touch_src "$rp"
expect 1 "a rename out of a release path, neither" "src/" move_out "$rp"
expect 0 "a regex metacharacter in a prefix is literal" "no release path touched" touch_axb 'a.b/\n'
expect 1 "the same prefix matches its own path" "a.b/" touch_ab 'a.b/\n'
expect 0 "comment and blank lines ignored" "no release path touched" touch_src '# src/\n\n\n'
expect 1 "a modified fragment is not an added one" "knope document-change" touch_src_modify_fragment "$rp"
expect 1 "a fragment in a subdirectory does not count" "knope document-change" touch_src_nested_md "$rp"
expect 1 "a comment line is not a prefix, a real one still is" "src/" touch_src '# docs/\n\nsrc/\n'
expect 1 "a moved submodule in a release path that the settings ignore" "src/" move_submodule "$rp"
expect 1 "a tag that takes the base branch's name does not hide the change" "src/" touch_src "$rp" "" "" shadow_base
expect 2 "gh failing" "could not read the labels" touch_src "$rp" "" 1
expect 0 "gh is not called when no release path is touched" "no release path touched" touch_docs "$rp" "" 1
expect 0 "origin/<base> missing is fetched" "no release path touched" touch_docs "$rp" "" "" drop_origin_ref
expect 2 "a checkout without the shared history, as a shallow one" "fetch-depth: 0" touch_src "$rp" "" "" cut_history
PATHS_FILE="$tmp/missing" expect 2 "a missing release-paths file" "no release-paths file" touch_src "$rp"
BASE=nope expect 2 "a base ref that cannot be resolved" "cannot" touch_src "$rp"

if [ "$fail" -eq 0 ]; then echo "changeset: all cases passed"; else echo "changeset: FAILURES"; fi
exit "$fail"
