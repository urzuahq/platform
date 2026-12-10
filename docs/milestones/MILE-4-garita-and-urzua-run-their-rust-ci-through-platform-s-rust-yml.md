---
Stable-Id: 01M98CFBD2XDNP9RX2T6TJGBF9
Status: Done
Realized-by: code:.github/workflows/rust.yml, test:ci/scripts/rust-workflow.test.sh
Date: 2026-12-07
Author: beauwilliams
---
# 4 — garita and urzua run their Rust CI through platform's rust.yml


RFC-1 (Accepted) build step 7.

## Outcome

`.github/workflows/rust.yml` is a reusable workflow that runs R14's Rust profile in lint, build and
test jobs: `fmt --check`; `clippy --all-targets --locked -D warnings`; `cargo machete`;
`cargo deny check`; `build --locked`; nextest and doctests under the leak guard; and `rust-cache`,
written only on `main`. Tests run on a test matrix, and a `shards` input splits them (R13); the
shards report one result (R1). garita calls it in place of its own lint, build and test jobs, then
urzua does the same around its own acceptance and gate jobs.

## Done means

- `rust.yml` exists with its inputs, `shards` among them, documented in the workflow's header, and a
  test that every internal platform reference in it names one SHA (RFC-1 §3). Evidence: its pull
  request, with `make ci` and `workflow-lint` green.
- A test shows each R14 command in `rust.yml` and that `rust-cache` saves only on `main`. Evidence:
  the test in the same pull request.
- A platform tag carries it. Evidence: the tag.
- garita's `ci` calls `rust.yml` pinned by SHA, with its copied jobs removed. Evidence: garita's pull
  request with `ci` green on the pinned call.
- urzua's `ci` calls it through a patch prepared here and applied by the maintainer (RFC-1 §4.5),
  keeping its acceptance and gate jobs. Evidence: the urzua commit or pull request carrying the patch.

## Evidence

- `rust.yml` with its inputs, `shards` among them, and its R14 and `main`-only cache tests: #35 and #36.
- The tags: v0.8.0 (af47376) and v0.9.0 (206fff2).
- garita's `checks.yml` calls `urzuahq/platform/.github/workflows/rust.yml@af47376` (v0.8.0), with its
  own lint, build and test jobs removed.
- urzua's `checks.yml` calls `rust.yml@206fff2` (v0.9.0), keeping its acceptance and gate jobs: urzua#750.
