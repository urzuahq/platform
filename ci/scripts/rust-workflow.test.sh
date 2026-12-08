#!/usr/bin/env bash
# Checks .github/workflows/rust.yml against RFC-1 R14, R13, R1 and §3: every
# Rust profile command runs, rust-cache saves only on main, this repository's
# actions are referenced by full path at one SHA, a shards input exists, and
# the result job needs every other job. Then the same check over scratch
# copies with a planted violation, so a check that always passes fails here.
# PYTHON must be an interpreter with PyYAML installed.
set -uo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
wf="$root/.github/workflows/rust.yml"
py="${PYTHON:-python3}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

cat > "$tmp/check.py" <<'PY'
import re
import sys

import yaml

with open(sys.argv[1], encoding="utf-8") as f:
    doc = yaml.safe_load(f)
problems = []
jobs = doc.get("jobs") or {}
steps = [s for j in jobs.values() for s in (j.get("steps") or [])]
runs = [" ".join(str(s["run"]).split()) for s in steps if "run" in s]
uses = [str(s["uses"]) for s in steps if "uses" in s] + [
    str(j["uses"]) for j in jobs.values() if "uses" in j]

commands = {
    "cargo fmt --check": ("cargo fmt", "--check"),
    "cargo clippy --all-targets --locked -D warnings":
        ("cargo clippy", "--all-targets", "--locked", "-D warnings"),
    "cargo machete": ("cargo machete",),
    "cargo deny check": ("cargo deny check",),
    "cargo build --locked": ("cargo build", "--locked"),
}
for name, parts in commands.items():
    if not any(all(p in r for p in parts) for r in runs):
        problems.append(f"no run step does {name}")
if not any(u.split("@")[0].endswith("/ci/actions/install-cargo-tools") for u in uses):
    problems.append("the install-cargo-tools action is not used")
for name, job in jobs.items():
    if any(" ".join(str(s.get("run", "")).split()).startswith("cargo")
           for s in job.get("steps") or []) and not any(
               " ".join(str(s.get("run", "")).split()) == "rustup toolchain install"
               for s in job.get("steps") or []):
        problems.append(f"the {name} job runs cargo without rustup toolchain install")
test_steps = (jobs.get("test") or {}).get("steps") or []
def test_uses(action):
    return [s for s in test_steps
            if str(s.get("uses", "")).split("@")[0].endswith("/ci/actions/" + action)]
if not test_uses("install-nextest"):
    problems.append("the test job does not use the install-nextest action")
rt = test_uses("rust-tests")
if not rt:
    problems.append("the test job does not use the rust-tests action")
else:
    w = rt[0].get("with") or {}
    if w.get("leak-prefix") != "${{ inputs.leak-prefix }}":
        problems.append("rust-tests is not given the leak-prefix input")
    part = "".join(str(w.get("partition", "")).split())
    if "format('{0}/{1}',matrix.shard,inputs.shards)" not in part:
        problems.append(f"rust-tests partition is {part!r}, not shard/shards")

caches = [s for s in steps if str(s.get("uses", "")).startswith("Swatinem/rust-cache@")]
if not caches:
    problems.append("rust-cache is not used")
main_only = "${{ github.ref == 'refs/heads/main' }}"
for s in caches:
    got = " ".join(str((s.get("with") or {}).get("save-if", "")).split())
    if got != main_only:
        problems.append(f"rust-cache save-if is {got!r}, not {main_only}")

shas = set()
for u in uses:
    if u.startswith("./"):
        problems.append(f"{u}: a called workflow's ./ is the caller's checkout")
    elif u.startswith("urzuahq/platform/"):
        m = re.fullmatch(r"urzuahq/platform/ci/actions/[\w-]+@([0-9a-f]{40})", u)
        if not m:
            problems.append(f"{u}: not a full action path at a 40-hex SHA")
        else:
            shas.add(m.group(1))
if len(shas) > 1:
    problems.append("platform references name more than one SHA: " + ", ".join(sorted(shas)))

on = doc.get("on", doc.get(True)) or {}
inputs = ((on.get("workflow_call") or {}).get("inputs")) or {}
if "shards" not in inputs:
    problems.append("no shards input")

shards_env = {k: v for st in (jobs.get("shards") or {}).get("steps") or []
              for k, v in (st.get("env") or {}).items()}
if shards_env.get("OS") != "${{ inputs.os }}":
    problems.append("the shards job does not check the os input")

names = [str(st.get("name", st.get("uses", ""))) for st in test_steps]
def pos(pred):
    return next((i for i, st in enumerate(test_steps) if pred(st)), None)
i_install = pos(lambda st: st.get("name") == "cargo-install")
i_env = pos(lambda st: st.get("name") == "test-env")
if i_install is None or i_env is None:
    problems.append("the test job lacks the cargo-install or test-env step")
elif i_env < i_install:
    problems.append("test-env runs before cargo-install")
else:
    later = [i for i in (
        pos(lambda st: " ".join(str(st.get("run", "")).split()) == "rustup toolchain install"),
        pos(lambda st: str(st.get("uses", "")).startswith("Swatinem/rust-cache@"))) if i is not None]
    if any(i < i_env for i in later):
        problems.append("test-env runs after the toolchain install or rust-cache")
key_run = next((str(st.get("run", "")) for st in test_steps if st.get("id") == "tools"), "")
if "ImageOS" not in key_run:
    problems.append("the cargo-install cache key does not name the runner image")
saves = [st for st in test_steps if str(st.get("uses", "")).startswith("actions/cache/save@")]
if any(str(st.get("uses", "")).startswith("actions/cache@") for st in test_steps):
    problems.append("actions/cache saves on every ref; use restore and a main-only save")
if not saves or not all("github.ref == 'refs/heads/main'" in str(st.get("if", "")) for st in saves):
    problems.append("the cargo-install cache save is not main-only")

result = jobs.get("result")
if result is None:
    problems.append("no result job")
else:
    needs = result.get("needs") or []
    needs = [needs] if isinstance(needs, str) else needs
    missing = [j for j in jobs if j != "result" and j not in needs]
    if missing:
        problems.append("the result job does not need " + ", ".join(missing))
    if " ".join(str(result.get("if", "")).split()) not in ("always()", "${{ always() }}"):
        problems.append("the result job lacks if: always()")
    if not any(str(s.get("uses", "")).split("@")[0].endswith("/ci/actions/ci-gate")
               for s in result.get("steps") or []):
        problems.append("the result job does not run ci-gate")

for p in problems:
    print(p)
sys.exit(1 if problems else 0)
PY

expect() { # want-exit description file [text the output must hold]
  local want="$1" desc="$2" file="$3" text="${4:-}" out got
  out=$("$py" -I "$tmp/check.py" "$file" 2>&1); got=$?
  if [ "$got" -ne "$want" ] || ! grep -qF -- "$text" <<< "$out"; then
    echo "  FAIL  $desc (want exit $want${text:+ naming \"$text\"}, got $got)"
    [ -n "$out" ] && printf '          %s\n' "$out"
    fail=1
  else
    echo "  ok    $desc"
  fi
}

n=0
plant() { # description text-the-finding-holds sed-expression
  n=$((n + 1))
  sed "$3" "$wf" > "$tmp/plant-$n.yml"
  if cmp -s "$wf" "$tmp/plant-$n.yml"; then
    echo "  FAIL  $1 (the plant changed nothing)"; fail=1; return
  fi
  expect 1 "$1" "$tmp/plant-$n.yml" "$2"
}

expect 0 "rust.yml as committed" "$wf"

plant "fmt without --check" 'fmt --check' 's|cargo fmt --all -- --check|cargo fmt --all|'
plant "clippy without -D warnings" 'cargo clippy' 's|-- -D warnings||'
plant "clippy without --all-targets" 'cargo clippy' 's|clippy --workspace --all-targets|clippy --workspace|'
plant "clippy without --locked" 'cargo clippy' 's|clippy \(.*\) --locked|clippy \1|'
plant "machete removed" 'cargo machete' '/run: cargo machete/d'
plant "deny check removed" 'cargo deny check' '/run: cargo deny check/d'
plant "build without --locked" 'cargo build' 's|cargo build --workspace --locked|cargo build --workspace|'
plant "install-nextest removed" 'install-nextest action' '/ci\/actions\/install-nextest@/d'
plant "rust-tests removed" 'rust-tests action' 's|ci/actions/rust-tests@|ci/actions/other@|'
plant "rust-tests moved out of the test job" 'test job does not use the rust-tests' \
  '/^  test:$/,/^  result:$/s|ci/actions/rust-tests@|ci/actions/other@|'
# shellcheck disable=SC2016 # the sed pattern holds a literal ${{ inputs.leak-prefix }}, not a shell expansion
plant "rust-tests without the leak prefix" 'leak-prefix input' 's|leak-prefix: ${{ inputs.leak-prefix }}|leak-prefix: x-|'
plant "partition as the bare shard number" 'shard/shards' "s|partition: .*|partition: \${{ matrix.shard }}|"
plant "a job without rustup toolchain install" 'build job runs cargo' \
  '/^  build:$/,/^  shards:$/{/rustup toolchain install/d}'
plant "install-cargo-tools removed" 'install-cargo-tools' '/ci\/actions\/install-cargo-tools@/d'
plant "a rust-cache saving on every ref" 'save-if' '0,/save-if: .*/s||save-if: true|'
plant "the test job's rust-cache also saving on a pull request" 'save-if' \
  "/^  test:\$/,/^  result:\$/s#'refs/heads/main' }}#'refs/heads/main' || github.event_name == 'pull_request' }}#"
plant "rust-cache removed" 'rust-cache is not used' '/Swatinem\/rust-cache@/,/save-if:/d'
plant "a platform action at ./" "./ is the caller's" 's|urzuahq/platform/ci/actions/ci-gate@[0-9a-f]*|./ci/actions/ci-gate|'
plant "a platform action at a tag" '40-hex' 's|\(urzuahq/platform/ci/actions/install-nextest\)@[0-9a-f]*|\1@v0.7.0|'
plant "a platform action at a short SHA" '40-hex' 's|\(urzuahq/platform/ci/actions/rust-tests\)@\([0-9a-f]\{12\}\)[0-9a-f]*|\1@\2|'
plant "two platform SHAs" 'more than one SHA' 's|\(urzuahq/platform/ci/actions/ci-gate\)@[0-9a-f]*|\1@0000000000000000000000000000000000000000|'
plant "a platform workflow path" '40-hex' 's|urzuahq/platform/ci/actions/ci-gate@|urzuahq/platform/.github/workflows/x.yml@|'
plant "the os check removed" 'check the os input' '/^          OS: .*inputs\.os/d'
plant "test-env moved before cargo-install" 'test-env runs before cargo-install' \
  '/^      - name: cargo-install key$/i\      - name: test-env\n        run: "true"'
plant "test-env moved after rust-cache" 'after the toolchain install or rust-cache' \
  's|^      - name: test-env$|      - name: env-moved|
/^      - uses: urzuahq\/platform\/ci\/actions\/install-nextest@/i\      - name: test-env\n        run: "true"'
plant "actions/cache in place of restore" 'saves on every ref' 's|actions/cache/restore@|actions/cache@|'
plant "a cache key without the image" 'name the runner image' 's|ImageOS|IMAGE|g'
plant "a cache save on every ref" 'not main-only' "s#&& github.ref == 'refs/heads/main' ##"
plant "no shards input" 'no shards input' 's|^      shards:$|      partitions:|'
plant "result missing a job in needs" 'does not need build' 's|needs: \[lint, build, shards, test\]|needs: [lint, shards, test]|'
plant "result without if: always()" 'if: always()' "/^  result:\$/,\$s|if: always()|if: success()|"
plant "result without ci-gate" 'ci-gate' 's|ci/actions/ci-gate@|ci/actions/other-gate@|'

step_body() { # step-name-or-id
  "$py" -I -c '
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
for st in doc["jobs"]["test"]["steps"]:
    if st.get("name") == sys.argv[2] or st.get("id") == sys.argv[2]:
        print(st["run"])
' "$wf" "$1"
}
step_body test-env > "$tmp/test-env.sh"
step_body tools > "$tmp/tools.sh"

run_step() { # want-exit description script VAR value
  local want="$1" desc="$2" script="$3" got
  : > "$tmp/out"
  env "$4=$5" GITHUB_ENV="$tmp/out" GITHUB_OUTPUT="$tmp/out" RUNNER_TEMP="$tmp" \
    RUNNER_OS=Linux RUNNER_ARCH=X64 ImageOS=ubuntu24 bash "$script" > "$tmp/stdout" 2>&1; got=$?
  if [ "$got" -ne "$want" ]; then
    echo "  FAIL  $desc (want exit $want, got $got)"; fail=1
  elif [ "$want" -ne 0 ] && ! grep -q '^::error::' "$tmp/stdout"; then
    echo "  FAIL  $desc (exit $got without a ::error:: refusal)"; fail=1
  else
    echo "  ok    $desc"
  fi
}
run_step 0 "test-env accepts NAME=value lines" "$tmp/test-env.sh" TEST_ENV $'A=1\nB_2=x=y'
if grep -qx 'B_2=x=y' "$tmp/out"; then echo "  ok    test-env writes the line as given"; else echo "  FAIL  test-env writes the line as given"; fail=1; fi
for bad in 'GITHUB_PATH=/x' 'RUNNER_TEMP=/x' 'ACTIONS_CACHE_URL=x' 'LD_PRELOAD=x' 'DYLD_LIBRARY_PATH=x' \
  'PATH=/x' 'BASH_ENV=x' 'ENV=x' 'NODE_OPTIONS=x' 'A<<EOF' ' A=1' '1A=x'; do
  run_step 1 "test-env refuses '$bad'" "$tmp/test-env.sh" TEST_ENV "$bad"
done
run_step 0 "cargo-install accepts exact pins" "$tmp/tools.sh" TOOLS 'a@1.2.3 b_c@0.4.5-rc.1+b5'
if grep -qx 'key=cargo-install-ubuntu24-X64-a@1.2.3_b_c@0.4.5-rc.1+b5' "$tmp/out"; then echo "  ok    the key names the image"; else echo "  FAIL  the key names the image"; fail=1; fi
for bad in 'a@1.2' 'a@^1.2.3' 'a@1@x' '*@1.2.3' 'a' '--force@1.0.0' '-a@1.0.0'; do
  run_step 1 "cargo-install refuses '$bad'" "$tmp/tools.sh" TOOLS "$bad"
done

if [ "$fail" -eq 0 ]; then
  echo "rust-workflow: all cases passed"
else
  echo "rust-workflow: FAILURES"
fi
exit "$fail"
