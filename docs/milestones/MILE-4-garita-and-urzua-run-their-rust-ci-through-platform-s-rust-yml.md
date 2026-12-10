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

> **Revision log**
>
> | Date | Change | Class |
> |---|---|---|
> | 2026-12-10 | Realized-by: `rust.yml` with its inputs and its R14 and `main`-only cache test (`ci/scripts/rust-workflow.test.sh`), platform PRs 35 and 36, tagged v0.8.0 (af47376) and v0.9.0 (206fff2). garita PR 123 (merged 2026-12-08) calls `rust.yml@af47376` with its copied lint, build and test jobs removed, `ci` green on the pinned call. urzua PR 750 (merged 2026-12-08 as 1c98a27) calls `rust.yml@206fff2`, keeping its acceptance and gate jobs. Status computed by `urzua fix --apply`. **Why:** every Done-means item has its evidence; the move is agent-mergeable under decision 2607 (the maintainer on the status page, 2026-12-10: "a: extend 2401 to all domains, always-you list as written"), whose always-the-maintainer list names, of record Status changes, only "records' Status changes to Accepted"; every other change merges after green CI and a second agent's review. | **evidence** |
> | 2026-12-10 | Tool-authored (by beauwilliams, identity: gh-verified, actor: agent): recomputed `Status` from `Realized-by computes to Verified` -- stated `Planned` disagreed with the computed value `Done`. | **structural** |
