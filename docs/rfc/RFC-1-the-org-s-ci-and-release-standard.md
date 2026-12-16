---
Stable-Id: 01M864XDQ0WW6FX6T2BRJ9Q1BW
Status: Accepted
Date: 2026-11-24
Author: beauwilliams
---
# 1 — The org's CI and release standard

## Summary

One standard for how every urzuahq repository is checked, released and protected, written here and
shared from here. Each rule says what a project must do, the evidence for it in the org's repositories,
and whether this repository ships it as a reusable workflow or composite action (**shared**) or only
states it (**stated**), because GitHub gives a reusable workflow no say over the caller's triggers,
concurrency or job names. Projects call shared units at a full commit SHA. This record also lists what
to build, in order, with the project that adopts each unit first, and the questions only the maintainer
can settle.

## Motivation

**The same CI is maintained twice and has already drifted.** garita's `.github/scripts` started as a
copy of urzua's. Of the eleven scripts both carry, ten now differ (`ci-tests.sh` by 61 lines,
`release-invariants.sh` by 48, `release-invariants.test.sh` by 32); only `ci-gate.test.sh` is
identical. Both `install-knope` and `install-nextest` actions differ, and the two `scripts/install.sh`
differ by 135 lines out of about 260.

**A fix lands once per repository, or not at all.** urzua BUG-222 (a second event on the same commit
cancels a correct run, leaving a failed required `ci`) and BUG-223 (a manual run posts a green `ci`
beside a failed changeset gate) were fixed in garita PR #18 and separately in urzua PR #651. The
other two repositories still carry the defects: decision-agent-kit's `ci.yml` has `workflow_dispatch`
and `cancel-in-progress: true`, and agent-cli-kit's cancels on every non-push event.

**The contract check exists in one tool only.** garita runs `scripts/contract-check.sh --release`
(vendored schemas match `SHA256SUMS`, and `SHA256SUMS` matches the kit commit named in `VERSION`) and
`scripts/conform.sh` (the kit's `conform.py --require-run` against the built binary). urzua checks its
vendored schemas against their own checksums in `agent_cli_contract_integration.rs` and never against
the release `VERSION` names. agent-cli-kit's README asks every tool to do both.

**Protection and pins are uneven.** urzua and garita protect the default branch with a ruleset that
requires a pull request and the `ci` check, blocks force pushes and deletion, and has no bypass actor.
agent-cli-kit, decision-agent-kit and this repository have no ruleset. The records gate is pinned at
three versions: `v0.4.7` (urzua's own pinned-release job), `v0.4.13` (agent-cli-kit,
decision-agent-kit) and `v0.4.14` (garita), with no stated way to move them.

**This repository becomes the release path.** Once projects call its release workflows, a change here
runs with their release secrets. It needs protection at least as strict as theirs, and callers must pin
what they run.

## Proposal

### 1. What the standard covers

The required check, workflow triggers and concurrency, least privilege, pinning, the changeset gate,
the two-step release, what a release publishes, branch protection, the records gate, the agent CLI
contract check, local hooks, and a profile per language (Rust, TypeScript). It does not cover what a
project tests: each project's own checks stay its own, called from the shared shape.

A rule applies to every repository unless marked **release** (applies once a repository publishes an
artifact) or **contract** (applies to a tool that implements the agent CLI contract).

### 2. The rules

Evidence cites urzua records as `urzua ADR-n` / `urzua BUG-n` and garita's as `garita RFC-4 §n`.

**R1. One required check, named `ci`, that fails closed.** The last job of `ci.yml` is `ci`. It needs
every other job and fails unless each succeeded: a failure, a cancellation, a skip and a missing result
are all red, except a job declared skippable off pull requests (`changeset`). A job that runs only in
the merge queue or on `main` is declared skippable on `pull_request` events only, so the same `ci`
reports the fast set on a pull request and the full set in the merge queue. Branch protection requires
`ci` and nothing else, and no queue-only job is ever a required check: the status page reads checks
only from the pull request, where such a check never reports. *Evidence:* urzua ADR-98, urzua ADR-95 §4, garita RFC-4 §1, `ci-gate.sh` in
both. *How:* **shared** action `ci-gate`. The job itself stays in the caller: a job that calls a
reusable workflow reports as `<caller job> / <called job>`, so a reusable `ci` would rename the
required check.

**R2. Triggers and concurrency.** `ci.yml` runs on `pull_request` with types
`[opened, synchronize, reopened]`, `merge_group`, and `push` with `branches: [main]`. No
`workflow_dispatch`, no `edited`, no label types, and no `branches:` or `paths:` filter on
`pull_request` or `merge_group`. No workflow-level concurrency. A job may set its own group, in which
the job id stands as its own literal piece between two expressions, for a job `build`
`${{ github.workflow }}-build-${{ strategy.job-index }}-${{ github.event.pull_request.number || github.sha }}`,
with `cancel-in-progress: ${{ github.event_name == 'pull_request' }}`; the `ci` job sets none.
`github.job` is empty inside a job's `concurrency`, so a group built from it is shared by every job in
the workflow, and GitHub cancels all but one pending job in a group; no job in any workflow, reusable ones
included, names `github.job` in its group. The
matrix index keeps shards of one job from cancelling each other, and the commit SHA gives every push to
`main` and every merge-group entry its own run: GitHub keeps one pending run per group and cancels the
pending run it replaces, so a shared group skips commits merged in quick succession, and a group shared
by a whole workflow can hold the gate job behind another run. A manual or scheduled full run lives in
`full.yml` (`workflow_dispatch` and `schedule`), whose aggregate job is named `full`, so it never
satisfies `ci`. No label decides which jobs run, since a merge-group run carries none. A check may read
a label live from the API to change its own verdict (the `no-changeset` opt-out); the label takes
effect on the next run, which a push or a re-run starts. *Evidence:* urzua BUG-222, BUG-223, garita
RFC-4 §1; urzua `ci.yml` header on why a filtered required check deadlocks a merge; status-page
decisions 1902 and 1906. *How:* **stated** (triggers and concurrency belong to
the calling workflow), and checked by the **shared** `workflow-lint` action.

**R3. One definition of the checks, run by CI and by the release.** A project's checks live in a
`workflow_call` workflow (`checks.yml`) that `ci.yml` calls and the publish workflow calls again on the
commit it tags. *Evidence:* urzua ADR-47, garita RFC-4 §1 and §4. *How:* **stated**; the shared
language workflows (R14) are what `checks.yml` calls.

**R4. Least privilege and hygiene.** Workflow-level `permissions: contents: read`, wider grants per
job. `actions/checkout` with `persist-credentials: false` unless the job pushes. `timeout-minutes` on
every job. Event data (`github.event.*`, `github.base_ref`, matrix values) reaches a `run:` script
through `env:`, never as `${{ }}` inside the script. Secrets pass to a reusable workflow by name,
never `secrets: inherit`. *Evidence:* urzua and garita follow the first two; decision-agent-kit has
neither timeouts nor `persist-credentials: false`; garita moved event data into `env:` in its release
and changeset jobs where urzua still inlines `base.ref` and `matrix.target`. *How:* **stated**,
checked by `workflow-lint`.

**R5. Pins.** Every third-party action is pinned by full commit SHA with the version in a comment.
Every tool CI downloads is pinned by version and checksum in one place, and a test fails when a
workflow carries its own copy. *Evidence:* garita RFC-4 §6, urzua ADR-98 (nextest), urzua
`knope-pin.test.sh`; all four repositories already SHA-pin actions. *How:* **shared** actions
`install-knope`, `install-nextest`, `install-cargo-tools` (cargo-deny, cargo-machete), each with its
pin test.

**R6. Changesets are the only release trigger** (**release**). A pull request touching a path listed
in `.github/release-paths` adds a `.changeset/*.md` fragment or carries the `no-changeset` label, read
live from the API. Commit messages never decide a version (`ignore_conventional_commits = true`).
*Evidence:* urzua ADR-48, ADR-49, BUG-34, garita RFC-4 §3. *How:* **shared** action
`changeset`; `release-paths` stays in each project.

**R7. A release is a pull request, and merging it publishes** (**release**). On each push to `main`,
`prepare-release` opens or updates one PR from `release`, using a GitHub App installation token
narrowed to `contents: write` and `pull-requests: write`, with no fallback to `GITHUB_TOKEN`. Merging
it runs `publish-release`, which runs `checks.yml` on `merge_commit_sha`, then tags with
`GITHUB_TOKEN`, creates the release and builds and attaches the artifacts in the same workflow.
knope's `releases::no_release` is the only tolerated failure. *Evidence:* urzua ADR-45, ADR-47,
ADR-95, BUG-28, BUG-27, BUG-33, garita RFC-4 §4. *How:* **shared** reusable workflows
`prepare-release.yml` and `publish-release.yml`, the App secrets passed by name.

**R8. What a release publishes** (**release**). Artifacts are built in CI from the tag with
`--locked` and the pinned toolchain, carry a build provenance attestation (blocking), and the run
checks that each binary reports the tagged version and that the release carries exactly the expected
assets. Every platform released is also tested. *Evidence:* urzua ADR-13 and its 2026-11-23
amendment (attestation is blocking); garita RFC-4 §2 and §5, and garita's `publish-release.yml`
(version check, exact asset set). *How:* **shared** inside `publish-release.yml`.

**R9. Branch protection.** A ruleset on the default branch: pull request required (0 approvals for a
sole maintainer), code-owner review required, stale approvals dismissed on push, last-push approval not
required, `ci` required (GitHub Actions source), force pushes and deletion blocked. The default-branch
ruleset's only bypass actor is the organization-admin role, in `pull_request` mode only, and every
repository carries it. Code-owner review means a change to a
guarded or protected path that `CODEOWNERS` assigns to the maintainer needs their approval. GitHub does
not let an author approve their own pull request, so the bypass is how the maintainer merges their own
change to such a path. In `pull_request` mode it lets an organization admin merge a pull request that
has not met the ruleset's rules, including `ci`; it does not let anyone push to the branch directly.
Anything holding an organization-admin account can therefore merge without review, a risk the
maintainer accepted. A repository whose release workflow pushes a `release` branch protects it with a
ruleset that blocks its creation, update, deletion and force pushes, with the release App as the only
bypass actor (mode `always`), so only that App writes it. A tag ruleset on `v*` may block update and
deletion but never creation, which `publish-release` needs to push its tag. The default-branch ruleset
also carries GitHub's merge queue: squash merges, `HEADGREEN` grouping, one entry built at a time, up
to five merged at once after a five-minute minimum wait, and a sixty-minute check timeout. Auto-merge
is on, so an approved pull request joins the queue once its fast path is green. The organization-admin
bypass merges without the queue, and the full suite then first runs on `main`. *Evidence:* urzua
ADR-95 §4; status-page decisions 547, 559, 1612, 1873, 1902 and 1905; the live default-branch rulesets on urzua (named
`release`) and on garita, agent-cli-kit, decision-agent-kit, urzuahq.github.io and this repository
(each named `main`) all carry the bypass, and garita's and urzua's `release branch` rulesets name the
urzua-release App. *How:* **stated**; a repository setting the maintainer applies (§5).

**R10. The records gate.** A repository with records runs them through garita. Its
`.garita/config.yaml` declares a check `records` with `native: urzua` and `on: [push, ci]`, and its
CI checks out with `fetch-depth: 0` and calls garita through the `records` action, after
`install-garita` and `install-urzua`. garita runs `urzua check` over every record and, on a pull
request, `urzua check --base origin/<base>` over the change, with the pull request's author and
current approvers as `--actors` where the repository declares `authority`. On a merge-queue run the
change is the queued pull request's against its parent in the group (`main` and every pull request
ahead of it), with no actors; there the approval rule's findings alone do not fail the job, since it
is judged on the pull request at its head. Either run failing, or not running, fails the job. *Evidence:* urzua ADR-71, MILE-180; garita RFC-2
§6 (urzua as a native check) and `garita run --actors`, both from garita `v0.4.0`; MILE-3. *How:*
**shared** actions `install-garita`, `install-urzua` and `records`; the two install actions pin each
release by version and checksum (R5). `urzua-gate` stays in urzua as the product's adopter-facing
unit; no shared unit calls it.

**R11. The agent CLI contract check** (**contract**). A tool vendors the kit's schemas at a release
tag, checks them against `SHA256SUMS` and checks `SHA256SUMS` against the kit commit in `VERSION`, and
runs the kit's `conform.py --require-run` against its built binary at that commit. *Evidence:*
agent-cli-kit README ("In CI, it must also match the release it claims to be") and RFC-1; garita
`contract` and `conform` jobs. *How:* **shared** action `agent-cli-contract`; the tool
supplies its binary build and the fixture setup the runner needs.

**R12. Local checks mirror CI; CI is the guarantee.** `make ci` runs every check that can run without
the GitHub API. `make presubmit` runs the fast path over the files changed against `origin/main`:
format, lint, generated-file drift and the touched packages' tests; each repository's agent
instructions name it, and agents run it before they push. Hooks are versioned and wired by a make
target; a hook that cannot run says so and never reads as a pass. *Evidence:* urzua ADR-71 and `.git-hooks/`, garita `Makefile` (`ci` is the
default target), decision-agent-kit RFC-2 ("Every task runs through `make`"). *How:* **stated**.

**R13. Tests are split by wall-clock, not by habit.** One test job until it is the slowest part of
`ci` by a clear margin; then shard it and aggregate under R1. *Evidence:* urzua ADR-98 (sharded after
a 15-minute job kept timing out), garita RFC-4 §2 (one job while the suite runs in seconds). *How:*
**shared** as a `shards` input on the Rust workflow.

Tests also split by lane. A pull request runs the fast set: change detection, format, lint, the
repository's own checks, and build and tests for the packages a change touches, falling back to
everything when it touches `Cargo.lock`, the toolchain, CI files, shared configuration, test
harnesses, schemas or a shared package, deletes a file, or changes more than thirty files. The merge
queue and `main` run everything except macOS. macOS runs on `main`, nightly and at release only,
since a runner shortage cancels the job and in a queue every cancellation ejects the pull request.
The nightly `full.yml` also runs checks that fail on the world rather than the change, such as
dependency advisories. Caches are saved only on `main`; pull-request and queue runs restore them and
never save. A flaky test is never retried: it is fixed or removed once it is shown to fail when run
alone. *Evidence:* status-page decisions 1902, 1903, 1904 and 1908. *How:* **shared** as the `changes`
action and a `mode` input on `rust.yml`.

**R14. Language profiles.** The standard assumes `make`, not a language.

- **Rust.** `rust-toolchain.toml` pins `1.87.0` with rustfmt and clippy; `rust-version = "1.87"`;
  `publish = false` on every crate; `[workspace.lints]` with `unsafe_code = "forbid"`,
  `clippy::all = deny`, `too_many_lines = deny` and `too-many-lines-threshold = 100`; edition 2024.
  CI runs `fmt --check`, `clippy --all-targets --locked -D warnings`, `cargo machete`,
  `cargo deny check`, `build --locked`, nextest and doctests under the leak guard, with
  `rust-cache` written only on `main`. *Evidence:* garita `rust/Cargo.toml` and `clippy.toml`; urzua
  and garita `checks.yml`. *How:* **shared** reusable workflow `rust.yml`.
- **TypeScript.** Node from `.nvmrc`, pnpm from `packageManager`, and `make install fmt-check lint
  check test`. *Evidence:* decision-agent-kit `ci.yml`, `package.json`, RFC-2. *How:* **shared**
  reusable workflow `node.yml`.

### 3. How this repository is versioned and pinned

- A version is an annotated tag `vMAJOR.MINOR.PATCH` on `main`. A breaking change to a unit's inputs,
  outputs, required permissions or required secrets is a major.
- Tags never move: a tag ruleset on `refs/tags/v*` blocks update and deletion, with no bypass actor.
  No moving `v1` tag.
- A caller pins the full commit SHA of a tag, with the tag in a comment:
  `uses: urzuahq/platform/ci/actions/changeset@<40-hex-sha> # v1.2.0`. Never a branch, never
  a bare tag. `workflow-lint` fails on any other form.
- A shared workflow cannot use `./` to reach this repository's actions or scripts: in a called
  workflow `./` is the caller's checkout. Each shared workflow therefore references this repository's
  actions by full path and SHA, and the release PR updates those internal pins, guarded by a test that
  every internal reference names the same SHA.
- Bumps arrive as pull requests from a dependency bot that understands SHA pins with version
  comments, so a project moves when its own `ci` passes on the new pin. The records gate pin follows
  the same policy.

### 4. How a project adopts it

1. Apply the ruleset (R9) if missing. It requires `ci`, so it goes on once `ci.yml` reports `ci`.
2. Replace the project's copies with calls, one unit per pull request in the build order below, each
   pinned per §3. A unit replaces a local copy only when the project's `ci` passes on the call.
3. Delete the replaced scripts, actions and their pin tests in the same pull request.
4. For a released artifact, keep the release App and secrets (`RELEASE_APP_CLIENT_ID`,
   `RELEASE_APP_PRIVATE_KEY`) as they are; the shared workflow receives them by name.
5. urzua's workflow and hook files are blocked for agents, so urzua adopts each unit as a patch this
   repository's thread prepares and the maintainer applies by hand.

### 5. Settings the maintainer applies

Not in this pull request: the `ci` check does not exist here until build step 1 lands, and a ruleset
requiring it would block every merge. After step 1:

```sh
gh api -X POST repos/urzuahq/platform/rulesets --input - <<'EOF'
{"name":"main","target":"branch","enforcement":"active",
 "bypass_actors":[{"actor_id":null,"actor_type":"OrganizationAdmin","bypass_mode":"pull_request"}],
 "conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},
 "rules":[{"type":"deletion"},{"type":"non_fast_forward"},
  {"type":"pull_request","parameters":{"required_approving_review_count":0,
   "dismiss_stale_reviews_on_push":true,"require_code_owner_review":true,
   "require_last_push_approval":false,"required_review_thread_resolution":false}},
  {"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":false,
   "required_status_checks":[{"context":"ci","integration_id":15368}]}},
  {"type":"merge_queue","parameters":{"merge_method":"SQUASH","grouping_strategy":"HEADGREEN",
   "max_entries_to_build":1,"min_entries_to_merge":1,"max_entries_to_merge":5,
   "min_entries_to_merge_wait_minutes":5,"check_response_timeout_minutes":60}}]}
EOF
gh api -X PATCH repos/urzuahq/platform -F allow_auto_merge=true
gh api -X POST repos/urzuahq/platform/rulesets --input - <<'EOF'
{"name":"version tags","target":"tag","enforcement":"active","bypass_actors":[],
 "conditions":{"ref_name":{"include":["refs/tags/v*"],"exclude":[]}},
 "rules":[{"type":"deletion"},{"type":"update"}]}
EOF
```

`integration_id` 15368 is GitHub Actions, as in urzua's and garita's rulesets.

### 6. Where urzua and garita differ

| | urzua | garita | Recommendation |
|---|---|---|---|
| Release App secrets unset | `prepare-release` fails red on every push (urzua ADR-95 §2) | both unset: a notice and no-op; one set: error | urzua's: the release path is not silent (ADR-71). A new adopter sets the secrets before calling the workflow. |
| Platforms tested | Linux only; releases macOS arm64 too | Linux and macOS; a platform is released only with a test job (RFC-4 §2) | garita's (R8). |
| Release asserts | archive count `>= 2` | binary reports the tag version; asset set equals the expected list | garita's (R8). |
| Event data in scripts | inlined `${{ }}` in some `run:` | through `env:` | garita's (R4). |
| Job timeouts on release build and upload | none | 30 and 10 minutes | garita's (R4). |
| Contract check | vendored checksums only, at `v1.0.0` | checksums, release `VERSION`, conformance runner | garita's (R11). |
| knope config check | `knope-closes-compat.test.sh` | `knope --validate` | both: they catch different faults. |
| Test sharding | 3 nextest + 4 acceptance shards (ADR-98) | one job | R13: both are right for their suite size. |
| Rust edition | 2021 | 2024 | 2024 (R14); urzua migrates in its own pull request. |
| Lints | `#![forbid(unsafe_code)]` per crate, `-D warnings` in CI | `[workspace.lints]`, `too_many_lines` at 100 | garita's (R14). |

## Repository layout

```
.github/workflows/      reusable workflows (GitHub only runs them from here) and this repo's ci.yml
ci/actions/<name>/      composite actions
ci/scripts/             scripts the actions run, each with a planted-violation test
ci/templates/           a caller ci.yml per language, kept passing by this repo's own ci
docs/rfc/               the platform record
.urzua/config.yaml      the records gate config
```

## Build order

Each unit lands with its tests and is adopted by one project before the next starts.

| # | Unit | Kind | First adopter | Risk |
|---|---|---|---|---|
| 1 | This repo's `ci.yml`: records gate, `ci-gate`, script tests; then the rulesets (§5) and tag `v0.1.0` | workflow, action | platform | low |
| 2 | `workflow-lint`: R1, R2, R4 and R5 over a caller's workflow files | action | decision-agent-kit (fixes its BUG-222/223 class) | low |
| 3 | `ci-gate` for callers | action | agent-cli-kit (has no aggregate gate) | low |
| 4 | `install-knope`, `install-nextest`, `install-cargo-tools` with pin tests | actions | garita | medium |
| 5 | `agent-cli-contract` | action | garita, then urzua (its open contract fix) | medium |
| 6 | `changeset` | action | garita | medium |
| 7 | `rust.yml` (lint, build, test matrix, shards) | reusable workflow | garita, then urzua around its own acceptance and gate jobs | medium |
| 8 | `node.yml` | reusable workflow | decision-agent-kit | low |
| 9 | `prepare-release.yml` | reusable workflow, App secrets | garita | high: line-by-line review |
| 10 | `publish-release.yml` (verify, tag, build, attest, upload, assert) | reusable workflow, write tokens | garita, then urzua by hand patch | high: line-by-line review |
| 11 | a shared `install.sh` for released binaries | script | garita | medium |
| 12 | the merge-queue lanes: `changes`, a `mode` input on `rust.yml`, merge-group `records`, amended R2 lint, and `full.yml` and `presubmit` in the template | action, workflow | this repository, then garita, urzua by hand patch, and the rest | medium |

## Open questions

1. **The differences in §6.** Recommendation: as the table says. Accepting the record accepts them
   unless the maintainer marks one.
2. **How this repository cuts its own versions.** Recommendation: tags by hand until unit 10 exists,
   then changesets and its own `prepare-release` and `publish-release`, so the release path is used
   here first.
3. **Which bot proposes pin bumps.** decision-agent-kit has a Renovate config; nothing else does.
   Recommendation: Renovate org-wide, with digest pinning for actions and reusable workflows.
4. **Release Apps: one per repository or one for the org.** urzua ADR-95 installs its App on urzua
   only. Recommendation: one per repository, so one key opens release PRs in one repository.
5. **Release rules for agent-cli-kit.** Its RFC-1 defines a release as a tag on `main`, cut by hand.
   Recommendation: it keeps hand-cut tags and adopts every rule except R6–R8, plus the tag ruleset of
   §5, since tools vendor its schemas by tag and commit.
6. **When urzua moves to edition 2024.** Recommendation: after its contract `v1.1.0` work, in its own
   pull request; not a precondition for adopting anything here.

## Non-goals

- Moving `urzua-gate` out of urzua.
- Deciding package registries (crates.io, npm); garita RFC-4 §5 defers that to an org decision.
- A release cadence.

> **Revision log**
>
> | Date | Change | Class |
> |---|---|---|
> | 2026-11-25 | R2 states that `push` carries `branches: [main]` and the banned filters are those on `pull_request` and `merge_group`; R9 states that a tag ruleset blocks update and deletion but never creation, as §3 and §5 already do. **Why:** review found each rule could be read against another part of this record; neither changes what a project must do. | **structural** |
> | 2026-11-25 | `Status` set to `Accepted`. **Why:** the maintainer accepted the record. Their words, relayed from the URZUAHQ thread: "in terms of the platform PR 1, that is acceptable. Let's go merge that in and get started with the next steps." No row of §6 was marked, so its recommendations stand. Open questions 2 to 6 are accepted as recommended: hand-cut tags until `publish-release.yml` exists; Renovate org-wide; one release App per repository; agent-cli-kit keeps hand-cut tags and skips R6–R8; urzua moves to edition 2024 after its `v1.1.0` work, in its own pull request. | **substantive** |
> | 2026-11-28 | R2's concurrency group takes the commit SHA on a `push`, so every commit pushed to `main` gets its own run; `workflow-lint` and this repository's `ci.yml` follow, and the caller template follows once it pins the tag that carries this linter. **Why:** with one group per ref, a third push to `main` while a run is in progress cancels the pending run of the second, so that commit is never checked on `main`. The maintainer approved the change. Their words, relayed from the URZUAHQ thread: "Yes to all five", answering "Change the CI standard so every commit pushed to main gets its own run". An adopter changes its `ci.yml` group when it bumps to the tag that carries this. | **substantive** |
> | 2026-11-25 | Build step 2's `workflow-lint` is a composite action, not a reusable workflow, and checks R1 as well. **Why:** an action finds its own script through `github.action_path`, while a reusable workflow would have to pin this repository's SHA from inside the commit that creates it (§3). The rules it checks are unchanged. | **structural** |
> | 2026-11-28 | Build step 6's `changeset` is a composite action, not a reusable workflow. **Why:** an action finds its own script through `github.action_path`, so the logic has planted tests, and the caller's job keeps the name `changeset` that R1 exempts off pull requests. What a project must do is unchanged. The maintainer chose it. Their answer: "action" (status-page decision 89). | **structural** |
> | 2026-11-29 | R11's *How* and build step 5 name the `agent-cli-contract` composite action, not a reusable workflow `agent-cli-contract.yml`. **Why:** the unit has been an action since `v0.4.0` (pull request #7, merged with the maintainer's approval), for the reason the 2026-11-25 `workflow-lint` row gives; the record now says what was built. What a project must do is unchanged. | **structural** |
> | 2026-12-01 | R9 requires code-owner review, so a change to a guarded or protected path that `CODEOWNERS` assigns to the maintainer needs their approval, with stale approvals dismissed on push and last-push approval not required. A repository may give the organization-admin role a bypass in `pull_request` mode only, which never allows a direct push; decision-agent-kit and urzua do. R9's evidence names the live rulesets on all five repositories. §5's ruleset example sets the same values and keeps no bypass actor, which R9 still allows. **Why:** with 0 required approvals and no code-owner review, a pull request that changed a guarded or protected path could merge without the maintainer's approval. GitHub does not let an author approve their own pull request, so without the bypass the maintainer could not merge their own change to such a path. The maintainer approved both. Their answers: "amend it" (status-page decision 547) and "b: bypass for me" (status-page decision 559). The rulesets on all five repositories already carry the required settings, and decision-agent-kit's and urzua's carry the bypass, so no repository has to change. | **substantive** |
> | 2026-12-08 | R10 names garita as the caller of the records gate: a repository declares urzua as the garita check `records` and calls garita through the `records` action, after `install-garita` (garita `v0.4.0`) and `install-urzua` (urzua `v0.4.20`, up from `v0.4.15`; garita passes `--actors` only to a urzua whose `describe` declares it, as from `v0.4.17`), in place of `urzua-gate`. The action keeps what `urzua-gate` did for this repository: the history check, both urzua runs, the actors file and the failing verdict. It drops the pull request comment and the inline annotations, since garita's JSON report in the job log is the verdict, and so needs `pull-requests: read`, not `write`. **Why:** MILE-3, from the org plan in which CI calls garita and garita runs urzua; garita `v0.4.0` ships urzua as a native check and forwards the actors file. The maintainer approved the plan on 2026-12-01, in their words as MILE-3 quotes them: "in terms of the plan, I think everything looks good ... Yeah, I'm happy with the direction of everything." They chose to wait for garita's native urzua check over wrapping urzua in a plain check. Their answer: "a: wait for native urzua" (status-page decision 967). An adopter adds the check to its `.garita/config.yaml` and swaps `urzua-gate` for the three actions when it bumps to the tag that carries them. | **substantive** |
> | 2026-12-09 | R9: every repository's default-branch ruleset carries the organization-admin bypass in `pull_request` mode, and §5's example sets it; a repository whose release workflow pushes a `release` branch protects it with a ruleset only the release App bypasses. **Why:** the maintainer asked for the bypass on every repository and accepted that anything holding an organization-admin account can merge without review (status-page decision 1873, and their words: "Orgadmin merge bypass actually enable for all repos", "I accept risk"). It was added to garita's, agent-cli-kit's, decision-agent-kit's, urzuahq.github.io's and this repository's `main` rulesets, as urzua's already had it. The `release branch` rulesets on garita and urzua came with decision 1612, and R9 still said no rule applied to that branch. | **substantive** |
> | 2026-12-09 | R1, R2, R9, R12 and R13 move CI to a fast pull-request path with the full suite in GitHub's merge queue. R1: queue-only jobs are skippable on pull requests, and no queue-only job is a required check. R2: no label triggers, per-job concurrency only, and `full.yml` for manual and nightly runs. R9: the merge queue's settings and auto-merge, with §5's example to match. R12: `make presubmit`. R13: the lanes, including macOS off the queue, `main`-only caches and no retries. Build step 12 adds the shared units. **Why:** the maintainer chose the model and its settings: "a: adopt, amend RFC-1 as planned" (decision 1902), macOS "on main, nightly and at release only, not in the queue" (1903), the approval rule judged "on the PR only; the queue checks every record" (1904), queue settings "as proposed" (1905), the agents App may re-run jobs (1906), and the queue in every repository (1908). | **substantive** |
> | 2026-12-10 | R2's per-job concurrency group spells out the job id as text instead of `${{ github.job }}`, and `workflow-lint` rejects a job group in any workflow that uses `github.job` (`R2.no-github-job`, which covers reusable workflows such as `rust.yml`), and a `ci.yml` group that lacks the job id as text or repeats another job's group. **Why:** `github.job` is empty when a job's `concurrency` is evaluated, so every job in a workflow shared one group and GitHub cancelled all but one pending job; on agent-cli-kit pull request 69 the cancelled `schemas` and `records` runs report the group `ci--0-69`, and `ci` went red. The intent (one group per job, shard and commit) is unchanged, but an adopter whose `ci.yml` copies the old group must replace `${{ github.job }}` with the job id when it bumps to the tag that carries this. | **substantive** |
> | 2026-12-15 | R10: a merge-queue run checks the queued pull request's change against its parent in the group, with no actors, and the approval rule's findings alone do not fail it there. Before this, the `records` action ran only the check over every record in the queue, so `status.transition-allowed` and the other diff rules never saw a pull request on top of the ones ahead of it. **Why:** found by CodeRabbit on garita PR 192. The maintainer's decision 3867 (chat, 2026-12-15) has platform close the gap before any repository turns on its merge queue, and decision 1904 keeps the approval rule "on the PR only". Platform PR 62. | **substantive** |
