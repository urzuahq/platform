---
Stable-Id: 01M98CFBD2XDNP9RX2T6TJGBF9
Status: Planned
Date: 2026-12-07
Author: beauwilliams
---
# 4 — garita and urzua run their Rust CI through platform's rust.yml

RFC-1 (Accepted) build step 7, which the maintainer accepted with the record. On 2026-12-07 the
maintainer asked for focus on "delivering all the items so this blog can be finished with all the
functionality and features in".

## Outcome

`.github/workflows/rust.yml` is a reusable workflow that runs R14's Rust profile: `fmt --check`;
`clippy --all-targets --locked -D warnings`; `cargo machete`; `cargo deny check`; `build --locked`;
nextest and doctests under the leak guard; and `rust-cache`, written only on `main`. A `shards`
input splits the tests (R13). garita calls it in place of its own lint, build and test jobs, then
urzua does the same around its own acceptance and gate jobs.

## Done means

- `rust.yml` exists with its inputs and a test that every internal platform reference in it names
  one SHA (RFC-1 §3). Evidence: its pull request, with `make ci` and `workflow-lint` green.
- A platform tag carries it. Evidence: the tag.
- garita's `ci` calls `rust.yml` pinned by SHA, with its copied jobs removed, and stays green.
  Evidence: garita's pull request.
- urzua's `ci` does the same, keeping its acceptance and gate jobs. Evidence: urzua's pull request.
