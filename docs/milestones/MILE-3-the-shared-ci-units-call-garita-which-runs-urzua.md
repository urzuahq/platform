---
Stable-Id: 01M8STMWHV16FXGDWV6DWPX2SE
Status: Done
Realized-by: code:ci/actions/records/action.yml, code:.github/workflows/ci.yml, code:ci/templates/default/.github/workflows/ci.yml, spec:docs/rfc/RFC-1-the-org-s-ci-and-release-standard.md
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

> **Revision log**
>
> | Date | Change | Class |
> |---|---|---|
> | 2026-12-10 | Status moves from Planned to InProgress, with Target 2026-12-11 and Priority P1. Three of four Done-means items are met (garita v0.4.0's native urzua check; platform's records job and template call garita, PRs 38, 40, 41, 44; RFC-1 R10's 2026-12-08 row); the adopter item is left, with garita adopting the template's records job. **Why:** the org roadmap check-in of 2026-12-09 and central's push of 2026-12-10 asked each domain to bring Status and targets in line with reality; the move is agent-mergeable under decision 2607 (the maintainer on the status page, 2026-12-10: "a: extend 2401 to all domains, always-you list as written"), whose always-the-maintainer list names, of record Status changes, only "records' Status changes to Accepted"; every other change merges after green CI and a second agent's review. | **structural** |
> | 2026-12-15 | Realized-by: the records action, this repository's `.github/workflows/ci.yml` and the default template's `ci.yml`, which call garita for the records check (PRs 38, 40, 41, 44), and RFC-1 (R10, amended 2026-12-08). `grep -rn urzua-gate ci .github` prints nothing, and PR 61 planted a record error (MILE-1 `Status: Shipped`). Its `records` job failed with garita's report carrying `urzua/status.undeclared-value` at both triggers, and `ci` failed on it (run 49555014203). PR 61 was closed unmerged. The adopter item is met by garita PR 149 (47c9976), which runs the records gate through the template's job. Status computed by `urzua fix --apply`. | **evidence** |
> | 2026-12-15 | Tool-authored (by beauwilliams, identity: gh-verified, actor: agent): recomputed `Status` from `Realized-by, evidence tier Implemented` -- stated `InProgress` disagreed with the computed value `Done`. | **structural** |
