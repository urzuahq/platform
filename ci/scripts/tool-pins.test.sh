#!/usr/bin/env bash
# Each pinned tool is downloaded in one place, its install action, which also
# runs the one checksum check per download. This fails when a workflow carries
# a download of its own, an action downloads twice or skips the checksum, an
# action is missing, a checksum is not 64 hex characters or is all zeros, or a
# template pins an action to the all-zero SHA.
#
# A pin waiting on a release that does not exist yet, a checksum written
# `UNSET-...` or a template SHA of all zeros, is reported PENDING and never as
# ok. It fails the run when TOOL_PINS_FINAL=1, which release day sets once it
# fills them, so `make ci` stays green on everything else meanwhile.
#
# It checks the repository it sits in, then the same check over scratch copies
# with a planted violation, so a check that always passes fails here.
set -uo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
# tool|action|download URL prefix|checksum checks the action must run
tools=(
  "knope|ci/actions/install-knope/action.yml|knope-dev/knope/releases/download|1"
  "nextest|ci/actions/install-nextest/action.yml|nextest-rs/nextest/releases/download|1"
  "cargo-deny|ci/actions/install-cargo-tools/action.yml|EmbarkStudios/cargo-deny/releases/download|2"
  "cargo-machete|ci/actions/install-cargo-tools/action.yml|bnjbvr/cargo-machete/releases/download|2"
  "garita|ci/actions/install-garita/action.yml|urzuahq/garita/releases/download|1"
  "urzua|ci/actions/install-urzua/action.yml|urzuahq/urzua/releases/download|1"
)
actions=(ci/actions/install-knope ci/actions/install-nextest ci/actions/install-cargo-tools ci/actions/install-garita ci/actions/install-urzua)

# The lines of a file that are not comments, so a commented-out command never counts.
live() { grep -v '^[[:space:]]*#' "$1"; }

# Prints one line per problem found under $1 and returns 1 when there is one.
# A pending pin prints a line starting "pending" and is a problem only when
# TOOL_PINS_FINAL=1.
verify() {
  local dir="$1" bad=0 entry tool action url checks f sum line
  pending() {
    if [ "${TOOL_PINS_FINAL:-}" = 1 ]; then echo "$1"; bad=1; else echo "pending $1"; fi
  }
  for entry in "${tools[@]}"; do
    IFS='|' read -r tool action url checks <<< "$entry"
    if [ ! -f "$dir/$action" ]; then
      echo "missing $action"; bad=1; continue
    fi
    [ "$(live "$dir/$action" | grep -o "$url" | wc -l)" -eq 1 ] \
      || { echo "$action must name the $tool download exactly once"; bad=1; }
    while IFS= read -r f; do
      [ "$f" = "$dir/$action" ] || [ "$f" = "$dir/ci/scripts/tool-pins.test.sh" ] && continue
      echo "${f#"$dir"/} carries its own $tool download; use the $action action"
      bad=1
    done < <(git -C "$dir" ls-files -z 2>/dev/null | xargs -0 -I{} grep -l "$url" "$dir/{}" 2>/dev/null)
  done
  for f in "${actions[@]}"; do
    [ -f "$dir/$f/action.yml" ] || continue
    checks=1; [ "$f" = ci/actions/install-cargo-tools ] && checks=2
    [ "$(live "$dir/$f/action.yml" | grep -o 'shasum -a 256 -c' | wc -l)" -eq "$checks" ] \
      || { echo "$f/action.yml must run exactly $checks sha256 check(s)"; bad=1; }
    while IFS= read -r sum; do
      case "$sum" in
        UNSET-*) pending "$f/action.yml has an unset checksum ($sum)" ;;
        *) if ! [[ $sum =~ ^[0-9a-fA-F]{64}$ ]]; then
             echo "$f/action.yml checksum '$sum' is not 64 hex characters"; bad=1
           elif [[ $sum =~ ^0+$ ]]; then
             echo "$f/action.yml has an all-zero checksum"; bad=1
           fi ;;
      esac
    done < <(live "$dir/$f/action.yml" | grep -oE '[a-z_]*sha256=[^[:space:];]*' | sed 's/.*sha256=//')
  done
  while IFS= read -r line; do
    pending "${line%%:*} pins an action to the all-zero SHA: ${line#*:}"
  done < <(git -C "$dir" ls-files -z -- ci/templates 2>/dev/null \
    | (cd "$dir" && xargs -0 -r grep -HoE 'uses:[[:space:]]*[^[:space:]@]+@0+([[:space:]]|$)' 2>/dev/null) \
    | sed 's/[[:space:]]*$//')
  return "$bad"
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0
pending_cases=0

expect() {
  local want="$1" desc="$2" dir="$3" out got
  out=$(verify "$dir"); got=$?
  if [ "$got" -eq 0 ] && grep -q '^pending ' <<< "$out"; then
    echo "  PENDING  $desc, not passing until TOOL_PINS_FINAL=1 passes:"
    grep '^pending ' <<< "$out" | sed 's/^pending /             /'
    [ "$want" -eq 0 ] || fail=1
    pending_cases=$((pending_cases + 1))
    return
  fi
  if [ "$got" -ne "$want" ]; then
    echo "  FAIL  $desc (want exit $want, got $got)"
    [ -n "$out" ] && printf '          %s\n' "$out"
    fail=1
  else
    echo "  ok    $desc"
  fi
}

plant() { # a scratch git repository holding the files the check reads
  local dir="$1" a
  mkdir -p "$dir/.github/workflows"
  cp "$root"/.github/workflows/*.yml "$dir/.github/workflows/"
  for a in "${actions[@]}"; do
    mkdir -p "$dir/$a"
    cp "$root/$a/action.yml" "$dir/$a/action.yml"
  done
  mkdir -p "$dir/ci" && cp -R "$root/ci/templates" "$dir/ci/templates"
  git -C "$dir" init -q && git -C "$dir" add -A
}

expect 0 "the repository's own files" "$root"

copy=$tmp/copy; plant "$copy"
expect 0 "an unmodified copy" "$copy"

for pair in \
  "knope|https://github.com/knope-dev/knope/releases/download/knope/v0.0.1/knope.tgz" \
  "nextest|https://github.com/nextest-rs/nextest/releases/download/cargo-nextest-0.0.1/n.tgz" \
  "cargo-deny|https://github.com/EmbarkStudios/cargo-deny/releases/download/0.0.1/d.tgz" \
  "cargo-machete|https://github.com/bnjbvr/cargo-machete/releases/download/v0.0.1/m.tgz" \
  "garita|https://github.com/urzuahq/garita/releases/download/v0.0.1/g.tar.gz" \
  "urzua|https://github.com/urzuahq/urzua/releases/download/v0.0.1/u.tar.gz"; do
  name=${pair%%|*}; url=${pair#*|}
  d=$tmp/wf-$name; plant "$d"
  printf '      - run: curl -o x.tgz %s\n' "$url" >> "$d/.github/workflows/ci.yml"
  git -C "$d" add -A
  expect 1 "a workflow carrying its own $name download" "$d"
done

for a in "${actions[@]}"; do
  name=${a##*/}
  twice=$tmp/twice-$name; plant "$twice"
  url=$(grep -o 'github.com/[A-Za-z0-9_./-]*/releases/download' "$root/$a/action.yml" | head -n 1)
  printf '        curl -fsSL -o other.tgz "https://%s/v0.0.1/other.tgz"\n' "$url" >> "$twice/$a/action.yml"
  expect 1 "$name with a second download" "$twice"

  nosum=$tmp/nosum-$name; plant "$nosum"
  sed 's|shasum -a 256 -c|true|' "$nosum/$a/action.yml" > "$tmp/edit" && mv "$tmp/edit" "$nosum/$a/action.yml"
  expect 1 "$name missing its checksum check" "$nosum"

  oneline=$tmp/oneline-$name; plant "$oneline"
  sed "0,/curl -fsSL --retry/s||curl -fsSL -o same.tgz https://$url/v0.0.1/same.tgz; curl -fsSL --retry|" "$oneline/$a/action.yml" > "$tmp/edit" && mv "$tmp/edit" "$oneline/$a/action.yml"
  expect 1 "$name with two downloads on one line" "$oneline"

  commented=$tmp/commented-$name; plant "$commented"
  sed 's|^\([[:space:]]*\)echo \(.*shasum -a 256 -c\)|\1# echo \2|' "$commented/$a/action.yml" > "$tmp/edit" && mv "$tmp/edit" "$commented/$a/action.yml"
  expect 1 "$name with its checksum check commented out" "$commented"

  gone=$tmp/gone-$name; plant "$gone"; rm "$gone/$a/action.yml"
  expect 1 "$name action file deleted" "$gone"
done

onesum=$tmp/onesum; plant "$onesum"
sed '0,/shasum -a 256 -c/s|shasum -a 256 -c|true|' "$onesum/ci/actions/install-cargo-tools/action.yml" > "$tmp/edit" && mv "$tmp/edit" "$onesum/ci/actions/install-cargo-tools/action.yml"
expect 1 "install-cargo-tools checking only one of its two downloads" "$onesum"

# Planted pins that are filled, so each case shows one refusal alone.
fill() { # a copy whose unset checksums and zero template SHAs are real-looking
  local dir="$1" f
  plant "$dir"
  for f in "${actions[@]}"; do
    sed 's/sha256=UNSET-[^[:space:];]*/sha256=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' \
      "$dir/$f/action.yml" > "$tmp/edit" && mv "$tmp/edit" "$dir/$f/action.yml"
  done
  git -C "$dir" ls-files -z -- ci/templates | (cd "$dir" && xargs -0 -r sed -i -E \
    's/@0{40}([[:space:]]|$)/@bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\1/')
  git -C "$dir" add -A
}

filled=$tmp/filled; fill "$filled"
TOOL_PINS_FINAL=1 expect 0 "a copy with every pin filled, under TOOL_PINS_FINAL=1" "$filled"

final=$tmp/final; plant "$final"
if grep -rqE 'sha256=UNSET-|@0{40}' "$final/ci"; then
  TOOL_PINS_FINAL=1 expect 1 "the unfilled pins under TOOL_PINS_FINAL=1" "$final"
fi

short=$tmp/short; fill "$short"
sed '0,/sha256=[0-9a-f]\{64\}/s//sha256=abc123/' "$short/ci/actions/install-urzua/action.yml" > "$tmp/edit" \
  && mv "$tmp/edit" "$short/ci/actions/install-urzua/action.yml"
expect 1 "a checksum that is not 64 hex characters" "$short"

zsum=$tmp/zsum; fill "$zsum"
sed "0,/sha256=[0-9a-f]\{64\}/s//sha256=$(printf '0%.0s' {1..64})/" "$zsum/ci/actions/install-knope/action.yml" > "$tmp/edit" \
  && mv "$tmp/edit" "$zsum/ci/actions/install-knope/action.yml"
expect 1 "an all-zero checksum" "$zsum"

zdeny=$tmp/zdeny; fill "$zdeny"
sed "0,/deny_sha256=[0-9a-f]\{64\}/s//deny_sha256=$(printf '0%.0s' {1..64})/" "$zdeny/ci/actions/install-cargo-tools/action.yml" > "$tmp/edit" \
  && mv "$tmp/edit" "$zdeny/ci/actions/install-cargo-tools/action.yml"
expect 1 "an all-zero cargo-deny checksum" "$zdeny"

zsha=$tmp/zsha; fill "$zsha"
printf '      - uses: urzuahq/platform/ci/actions/ci-gate@%s # v0.0.1\n' "$(printf '0%.0s' {1..40})" \
  >> "$zsha/ci/templates/default/.github/workflows/ci.yml"
git -C "$zsha" add -A
TOOL_PINS_FINAL=1 expect 1 "a template action pinned to the all-zero SHA" "$zsha"

unset_sum=$tmp/unset; fill "$unset_sum"
sed '0,/sha256=[0-9a-f]\{64\}/s//sha256=UNSET-fill-later/' "$unset_sum/ci/actions/install-nextest/action.yml" > "$tmp/edit" \
  && mv "$tmp/edit" "$unset_sum/ci/actions/install-nextest/action.yml"
TOOL_PINS_FINAL=1 expect 1 "an unset checksum" "$unset_sum"

if [ "$fail" -eq 0 ] && [ "$pending_cases" -gt 0 ]; then
  echo "tool-pins: no failures; $pending_cases case(s) PENDING on unreleased pins, not passing"
elif [ "$fail" -eq 0 ]; then
  echo "tool-pins: all cases passed"
else
  echo "tool-pins: FAILURES"
fi
exit "$fail"
