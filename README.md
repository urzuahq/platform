# platform

Shared CI, release and platform standards for urzuahq.

The standard is [RFC-1](docs/rfc/RFC-1-the-org-s-ci-and-release-standard.md): what every project
must do, what is shared from here, and how a project adopts it.

## Shared units

| Unit | Kind | What it does |
|---|---|---|
| `ci/actions/ci-gate` | action | The one required check, `ci`: red unless every job it needs succeeded (R1) and a pull request targets the default branch |
| `ci/actions/workflow-lint` | action | Holds a repository's workflows to R1, R2, R4 and R5 |
| `ci/actions/changes` | action | Which lane a run takes, fast on a pull request and full in the merge queue and on `main`, with the changed files and touched Cargo packages (R13) |
| `ci/actions/changeset` | action | A pull request touching a release path adds a changeset or carries `no-changeset` (R6) |
| `ci/actions/agent-cli-contract` | action | Checks a tool against the agent CLI contract and its conformance runner (R11) |
| `ci/actions/rerun-no-runner` | action | Re-runs a job GitHub cancelled because no hosted runner picked it up, up to five attempts; a run in which anything was cancelled for another reason is left alone (MILE-6) |
| `ci/actions/rust-tests` | action | A Rust workspace's nextest suite and doctests under the leak guard, one shard or all (R13, R14) |
| `.github/workflows/rust.yml` | reusable workflow | A Rust workspace's lint, build and test jobs with `shards`, `mode` and `packages` inputs, under one `result` job (R1, R13, R14) |
| `.github/workflows/claude-review.yml` | reusable workflow | A pull-request review by Claude, posted as `claude[bot]` for orch's `claude` gates; needs the `CLAUDE_CODE_OAUTH_TOKEN` secret |
| `ci/actions/install-knope`, `install-nextest`, `install-cargo-tools` | actions | Pinned, checksummed tool installers |
| `ci/templates/default` | template | A caller `ci.yml` that runs `make presubmit` on a pull request and `make ci` in the merge queue and on `main`, and a `full.yml` for manual and nightly runs |

Call a unit at the full commit SHA of a tag, with the tag in a comment:

```yaml
- uses: urzuahq/platform/ci/actions/ci-gate@<40-hex-sha> # v0.11.8
```

Never a branch or a bare tag. Tags never move.

### Claude review

A repository gets a Claude review on every pull request with a `review.yml` beside its `ci.yml`,
and orch's `claude` gates in `.orch/config.yml` read it. It is never a required check.

```yaml
name: review
on:
  pull_request:
    types: [opened, synchronize, reopened]
permissions:
  contents: read
concurrency:
  group: review-${{ github.event.pull_request.number }}
  cancel-in-progress: true
jobs:
  claude:
    permissions:
      contents: read
      pull-requests: write
      id-token: write
    uses: urzuahq/platform/.github/workflows/claude-review.yml@<40-hex-sha> # v0.11.0
    secrets:
      CLAUDE_CODE_OAUTH_TOKEN: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
```

The secret is the organization's. When a review fails, "Re-run with debug logging" prints
Claude's output.

### Re-running a job that got no runner

GitHub cancels a job that no hosted macOS runner picks up, which leaves a run red with nothing
wrong, or a release without its files. A repository with macOS jobs adds
`.github/workflows/rerun-no-runner.yml`:

```yaml
name: re-run jobs that got no runner
on:
  workflow_run:
    workflows: [ci, full, publish release]
    types: [completed]
permissions:
  contents: read
jobs:
  rerun:
    if: >-
      github.event.workflow_run.conclusion == 'failure' &&
      github.event.workflow_run.head_repository.full_name == github.repository &&
      (contains(fromJSON('["push","schedule","workflow_dispatch"]'), github.event.workflow_run.event) ||
      (github.event.workflow_run.name == 'publish release' &&
      github.event.workflow_run.event == 'pull_request' &&
      github.event.workflow_run.head_branch == 'release'))
    runs-on: ubuntu-latest
    timeout-minutes: 240
    concurrency:
      group: rerun-no-runner-${{ github.event.workflow_run.id }}
      cancel-in-progress: false
    permissions:
      actions: write
      checks: read
    steps:
      - uses: urzuahq/platform/ci/actions/rerun-no-runner@31187667b4e3c769b1559b33d738f410adb7f0ea # v0.11.5
        with:
          run-id: ${{ github.event.workflow_run.id }}
          max-attempts: "10"
```

- `workflows` lists the repository's own workflow names. Leave out any without a macOS job.
- The `publish release` lines fit a release that is published by merging a pull request from the
  `release` branch (R7). They have not recovered a real release yet, so check the first one.
- The file takes effect once it is on the default branch.
- Merge queue runs are left out on purpose: a failed run has already put its pull request out of the
  queue, so a re-run can't bring it back. Keep macOS jobs out of the queue (R13).
- Each attempt recovers one job, so a run that lost several needs an attempt for each.
- Give pull requests that aren't releases a concurrency group of their own in `publish release`.
  GitHub keeps one waiting run per group, so a long recovery could otherwise drop a waiting release.

## Working here

`make ci` runs shellcheck and every planted-violation test. `make presubmit` runs the fast path
over the change against `origin/main` (R12) through `ci/scripts/presubmit.sh`, which takes the
format, lint and drift hooks a repository names and, for Rust, its workspace. The caller template
runs `make presubmit` on a pull request, so a repository on it defines that target. Risk classes are
in `.garita/config.yaml`.
