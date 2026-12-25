#!/usr/bin/env bash
# Change detection for RFC-1 R13's lanes: which lane a run takes, the files a
# change touches and the Cargo workspace packages they fall in.
#
# Read from the environment:
#   EVENT              the event name; pull_request is fast, any other is full
#   BASE_SHA           the commit the change is measured from; empty or all
#                      zeros means there is none, which is full
#   WORKING_DIRECTORY  the Cargo workspace root, relative to the repository
#                      root; empty when the repository is not Rust
#   FULL_PATHS         newline-separated globs that also force full
#   WORKTREE           "true" measures the working tree, untracked files
#                      included, from the merge base, for presubmit.sh
#   GITHUB_OUTPUT      where the outputs go; stdout when unset
#
# Outputs: mode (fast or full), full ("true" when mode is full or a fallback
# hits), files (newline-separated changed paths) and packages (space-separated
# touched package names, empty when full).
#
# A glob's `**/` matches any number of leading directories, none included,
# `**` anything, `*` and `?` anything but `/`.
#
# exit: 0 outputs written; 2 a run that cannot judge the change.
set -uo pipefail

# Paths whose change can reach any test, so the change runs everything.
FULL_FALLBACK_GLOBS=(
  '**/Cargo.lock'
  '**/rust-toolchain'
  '**/rust-toolchain.toml'
  '.github/**'
  'ci/**'
  '**/deny.toml'
  '**/clippy.toml'
  '**/.clippy.toml'
  '**/rustfmt.toml'
  '**/.rustfmt.toml'
  '**/.cargo/**'
  'Makefile'
  '**/tests/common/**'
  '**/*.schema.json'
)
MAX_FILES=30

die() { echo "changes: $*" >&2; exit 2; }

glob_re() {
  local g="$1" re="" c i=0
  while [ "$i" -lt "${#g}" ]; do
    if [ "${g:i:3}" = "**/" ]; then re+="(.*/)?"; i=$((i + 3)); continue; fi
    if [ "${g:i:2}" = "**" ]; then re+=".*"; i=$((i + 2)); continue; fi
    c="${g:i:1}"
    case "$c" in
      '*') re+="[^/]*" ;;
      '?') re+="[^/]" ;;
      '.' | '^' | '$' | '+' | '(' | ')' | '{' | '}' | '|' | '[' | ']' | "\\") re+="\\$c" ;;
      *) re+="$c" ;;
    esac
    i=$((i + 1))
  done
  printf '^%s$' "$re"
}

event="${EVENT:-}"
base="${BASE_SHA:-}"
wd="${WORKING_DIRECTORY:-}"
[ -n "$event" ] || die "EVENT (the event name) is required"

top=$(git rev-parse --show-toplevel 2>/dev/null) || die "not a git checkout"
cd "$top" || die "cannot enter $top"

wd="${wd#./}"
wd="${wd%/}"
[ "$wd" = . ] && wd=""
if [ -n "${WORKING_DIRECTORY:-}" ] && [ ! -f "${wd:-.}/Cargo.toml" ]; then
  die "working-directory '${WORKING_DIRECTORY}' has no Cargo.toml"
fi

if [ "$event" = pull_request ]; then mode=fast; else mode=full; fi
reasons=()
[ "$mode" = full ] && reasons+=("a $event event runs everything")

files=()
deleted=0
submodule=0
if [ -z "$base" ] || [[ "$base" =~ ^0+$ ]]; then
  [ "$mode" = fast ] && die "a pull_request event needs BASE_SHA, the pull request's base commit"
  reasons+=("no base commit to measure the change from")
else
  # A shallow checkout or a missing base cannot list the change, and a guess would read as fast.
  if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
    die "the checkout is shallow, so the change cannot be listed; use actions/checkout with fetch-depth: 0"
  fi
  git rev-parse --verify --quiet "$base^{commit}" >/dev/null \
    || die "base commit $base is not in the checkout; use actions/checkout with fetch-depth: 0"
  if [ "${WORKTREE:-}" = true ]; then
    from=$(git merge-base "$base" HEAD) || die "$base and HEAD share no history"
    diff_args=("$from")
  else
    git merge-base "$base" HEAD >/dev/null || die "$base and HEAD share no history"
    diff_args=("$base...HEAD")
  fi
  # --no-renames shows a rename as a deletion and an addition, so both count.
  # A repository's settings can leave a submodule out of a diff, so ask for them.
  diff_out=$(git diff --no-renames --ignore-submodules=none --raw -z "${diff_args[@]}" | tr '\0' '\n') \
    || die "git diff against $base failed"
  # Each entry is ":<old mode> <new mode> <old id> <new id> <status>", then its path.
  while read -r old_mode new_mode _ _ status && IFS= read -r path; do
    [ "${status:0:1}" = D ] && deleted=1
    if [ "$old_mode" = :160000 ] || [ "$new_mode" = 160000 ]; then submodule=1; fi
    files+=("$path")
  done <<< "$diff_out"
  if [ "${WORKTREE:-}" = true ]; then
    while IFS= read -r -d '' path; do
      files+=("$path")
    done < <(git ls-files --others --exclude-standard -z)
  fi
fi

[ "$deleted" -eq 1 ] && reasons+=("a file is deleted or renamed")
[ "$submodule" -eq 1 ] && reasons+=("a submodule changed")
[ "${#files[@]}" -gt "$MAX_FILES" ] && reasons+=("${#files[@]} files changed, more than $MAX_FILES")

globs=("${FULL_FALLBACK_GLOBS[@]}")
[ -n "${WORKING_DIRECTORY:-}" ] && globs+=("${wd:+$wd/}Cargo.toml")
while IFS= read -r line; do
  line="${line%$'\r'}"
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  case "$line" in '' | \#*) continue ;; esac
  globs+=("$line")
done <<< "${FULL_PATHS:-}"
for g in "${globs[@]}"; do
  re=$(glob_re "$g")
  for path in "${files[@]}"; do
    if [[ "$path" =~ $re ]]; then
      reasons+=("$path matches $g")
      break
    fi
  done
done

packages=""
if [ "${#reasons[@]}" -eq 0 ] && [ -n "${WORKING_DIRECTORY:-}" ]; then
  meta=$(cd "${wd:-.}" && cargo metadata --no-deps --offline --format-version 1) \
    || die "cargo metadata failed in ${wd:-.}"
  # One line per workspace member: its directory relative to the workspace root, name, and whether another member depends on it.
  members=$(jq -r '
    .workspace_root as $root
    | .workspace_members as $ids
    | [.packages[] | select(.id as $id | $ids | index($id))] as $m
    | $m[]
    | (.manifest_path | sub("/Cargo.toml$"; "")) as $dir
    | .name as $name
    | .id as $id
    | ([$m[] | select(.id != $id) | .dependencies[]?
        | select(.path == $dir or (.path == null and .source == null and .name == $name))] | length > 0) as $shared
    | [(if $dir == $root then "" else ($dir | ltrimstr($root + "/")) end), $name, $shared]
    | @tsv' <<< "$meta") || die "cargo metadata printed no workspace"
  declare -A touched=()
  for path in "${files[@]}"; do
    rel="$path"
    if [ -n "$wd" ]; then
      [[ "$path" == "$wd/"* ]] || continue
      rel="${path#"$wd/"}"
    fi
    best="" best_len=-1 best_shared=""
    while IFS=$'\t' read -r dir name shared; do
      if [ -z "$dir" ] || [[ "$rel" == "$dir/"* ]]; then
        if [ "${#dir}" -gt "$best_len" ]; then
          best="$name" best_len="${#dir}" best_shared="$shared"
        fi
      fi
    done <<< "$members"
    [ -n "$best" ] || continue
    touched[$best]=1
    [ "$best_shared" = true ] && reasons+=("$path is in $best, which other workspace members depend on")
  done
  if [ "${#reasons[@]}" -eq 0 ] && [ "${#touched[@]}" -gt 0 ]; then
    packages=$(printf '%s\n' "${!touched[@]}" | sort | paste -sd' ' -)
  fi
fi

full=false
if [ "${#reasons[@]}" -gt 0 ]; then
  full=true
  packages=""
fi

echo "changes: mode=$mode full=$full files=${#files[@]} packages=${packages:-none}"
for r in "${reasons[@]+"${reasons[@]}"}"; do
  echo "changes: full because $r"
done

delim="changes_files_$RANDOM$RANDOM"
{
  echo "mode=$mode"
  echo "full=$full"
  echo "packages=$packages"
  echo "files<<$delim"
  [ "${#files[@]}" -eq 0 ] || printf '%s\n' "${files[@]}"
  echo "$delim"
} >> "${GITHUB_OUTPUT:-/dev/stdout}"
