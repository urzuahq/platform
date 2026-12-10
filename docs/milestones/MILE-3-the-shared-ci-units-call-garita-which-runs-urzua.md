---
Stable-Id: 01M8STMWHV16FXGDWV6DWPX2SE
Status: InProgress
Target: 2026-12-11
Priority: P1
Date: 2026-12-01
Author: beauwilliams
---
# 3 — The shared CI units call garita, which runs urzua

The maintainer approved the org plan on 2026-12-01, in their words: "in terms of the plan, I think
everything looks good ... Yeah, I'm happy with the direction of everything." In that plan, garita
gives the one verdict, and CI, pre-commit hooks and the agent harness all call garita, which runs
urzua and the other tools.

## Outcome

The records job in platform's CI template, and in this repository's own `ci.yml`, runs garita, and
garita runs urzua. No shared CI unit calls the `urzua-gate` action directly, so a pull request gets
its records verdict from the same garita run as its other checks.

## Done means

- garita Phase 1 has shipped, with urzua as a check garita runs. Evidence: the garita release that
  ships it.
- `ci/templates/default/.github/workflows/ci.yml` and `.github/workflows/ci.yml` call garita for the
  records check and do not use `urzua-gate`. Evidence: `grep -rn urzua-gate ci .github` prints
  nothing, and a pull request with a planted record error fails `ci` through garita's report.
- RFC-1 R10 names garita as the caller of the records gate. Evidence: the RFC-1 revision-log row
  that amends R10, and its pull request.
- One adopter runs the template's garita records job. Evidence: that repository's pull request.
