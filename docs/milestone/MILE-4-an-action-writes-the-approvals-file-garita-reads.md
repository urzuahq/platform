---
Stable-Id: 01M8RC9PG5SJYTZPTFG3H8SXDB
Status: Planned
Date: 2026-12-01
Author: beauwilliams
---
# 4 — An action writes the approvals file garita reads

Follows the maintainer's decisions 4 (approvals as evidence, a new garita RFC-5) and 5 (the shared
approvals-file schema in agent-cli-kit).

## Outcome

A shared action writes, from the forge's API, the approvals file garita reads, so garita can
report who approved a change rather than `approved: null`.

## Done means

- The action writes a file that validates against agent-cli-kit's approvals schema. Evidence: its
  planted-violation tests.
- garita, given the file, reports the approval on a pull request the maintainer approved.
  Evidence: a pull request's garita report.

Depends on garita RFC-5 reaching its first phase.
