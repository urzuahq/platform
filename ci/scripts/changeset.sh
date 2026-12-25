#!/usr/bin/env bash
# RFC-1 R6's gate: a pull request that touches a release path adds a changeset
# fragment or carries the opt-out label.
#
# Run from the caller's repository root, with full history.
#
# usage: PR_NUMBER=<n> REPO=<owner/name> GH_TOKEN=<token> \
#          changeset.sh <release-paths-file> <base-ref>
# env:   LABEL (default no-changeset), CHANGESET_DIR (default .changeset)
# exit:  0 no release path touched, label present or fragment added;
#        1 a fragment is needed; 2 bad invocation, unresolvable base or failed gh.
set -euo pipefail

die() { echo "changeset: $*" >&2; exit 2; }

[ "$#" -eq 2 ] || die "usage: changeset.sh <release-paths-file> <base-ref>"
paths_file="$1"
base="$2"
label="${LABEL:-no-changeset}"
dir="${CHANGESET_DIR:-.changeset}"
dir="${dir%/}"

[ -f "$paths_file" ] || die "no release-paths file at $paths_file"
[ -n "${PR_NUMBER:-}" ] || die "PR_NUMBER is required"
[ -n "${REPO:-}" ] || die "REPO is required"

if ! git rev-parse --verify --quiet "refs/remotes/origin/$base^{commit}" >/dev/null; then
  git fetch --quiet origin "$base" || die "cannot fetch origin $base"
  git rev-parse --verify --quiet "refs/remotes/origin/$base^{commit}" >/dev/null \
    || die "cannot resolve origin/$base"
fi
git merge-base "refs/remotes/origin/$base" HEAD >/dev/null \
  || die "origin/$base and HEAD share no history here, so the change cannot be listed; use actions/checkout with fetch-depth: 0"
# A full ref, since a tag or a branch can also be called origin/<base>.
range="refs/remotes/origin/$base...HEAD"

# --no-renames lists both sides of a rename, so a move out of a release path counts.
# A repository's settings can leave a submodule out of a diff, so ask for them.
changed=()
while IFS= read -r -d '' path; do
  changed+=("$path")
done < <(git diff --no-renames --ignore-submodules=none --name-only -z "$range")

touched=""
while IFS= read -r prefix || [ -n "$prefix" ]; do
  prefix="${prefix%$'\r'}"
  case "$prefix" in '' | \#*) continue ;; esac
  for path in "${changed[@]}"; do
    # A quoted pattern is matched literally, so `a.b/` never matches `axb/`.
    if [[ "$path" == "$prefix"* ]]; then
      touched="$prefix"
      break 2
    fi
  done
done < "$paths_file"

if [ -z "$touched" ]; then
  echo "changeset: no release path touched; no changeset needed"
  exit 0
fi

fragment=""
while IFS= read -r -d '' path; do
  case "$path" in
    "$dir"/*/*) ;;
    "$dir"/*.md) fragment="$path"; break ;;
  esac
done < <(git diff --no-renames --ignore-submodules=none --name-only --diff-filter=A -z "$range")

if [ -n "$fragment" ]; then
  echo "changeset: fragment added: $fragment"
  exit 0
fi

# Read live: the event payload is a snapshot from when the event fired.
labels=$(gh pr view "$PR_NUMBER" --repo "$REPO" --json labels --jq '.labels[].name') \
  || die "could not read the labels of $REPO#$PR_NUMBER"
if printf '%s\n' "$labels" | grep -Fxq -- "$label"; then
  echo "changeset: label $label present; no changeset needed"
  exit 0
fi

echo "changeset: this PR touches release path '$touched' but adds no $dir/*.md fragment." >&2
echo "changeset: run 'knope document-change', or apply the '$label' label if there is nothing to release." >&2
exit 1
