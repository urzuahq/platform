---
Stable-Id: 01M9DBR291KJ0ZJ98RXG727795
Status: Paused
Date: 2026-12-09
Author: beauwilliams
---
# 5 — Every repository runs a fast pull-request path and its full suite in the merge queue


RFC-1 (Accepted) R1, R2, R9, R12 and R13 as amended on 2026-12-09, and build step 12.

## Outcome

A pull request in urzua, garita, agent-cli-kit, decision-agent-kit, podio, this repository and
urzuahq.github.io runs a fast path: change detection, format, lint, repository checks, and build and
tests for the touched packages. Merging puts it in GitHub's merge queue, which runs the full suite
against `main` plus the queued pull requests, merging on green and ejecting on red. `main` runs the
full suite again, and a nightly `full.yml` runs the extras. The one required check, `ci`, reports in
both the pull request and the queue. macOS runs on `main`, nightly and at release, never in the queue.

## Done means

- Platform ships a `changes` action, a `mode` input on `rust.yml`, merge-group handling in the
  `records` action, workflow-lint's amended R2 rules, a `full.yml` template and a `presubmit` script,
  each with planted-violation tests. Evidence: the pull requests, with `make ci` green.
- A platform tag carries them. Evidence: the tag.
- This repository runs on them, and its `main` ruleset carries the merge queue with auto-merge on.
  Evidence: a pull request merged through the queue.
- garita, then urzua (by maintainer patch, RFC-1 §4.5), then agent-cli-kit, decision-agent-kit, podio and
  urzuahq.github.io do the same. Evidence: one pull request merged through each queue.
- A status-page Merge card takes a pull request through a queue end to end. Evidence: the card and
  the merged pull request.

> **Revision log**
>
> | Date | Change | Class |
> |---|---|---|
> | 2026-12-10 | Status moves from Planned to InProgress, with Target 2026-12-18 and Priority P1. Platform's part has shipped: RFC-1's amendment (PR 43), the shared units (PR 45), tag v0.11.0 at 736dd7e, the template re-pin (PR 50), and platform's merge queue and auto-merge on its main ruleset (todo 2897); the other repositories' rollout is left, urzua's first (urzua PR 800). **Why:** the org roadmap check-in of 2026-12-09 and central's push of 2026-12-10 asked each domain to bring Status and targets in line with reality, and the target dates are the ones that check-in reported; the move is agent-mergeable under decision 2607 (the maintainer on the status page, 2026-12-10: "a: extend 2401 to all domains, always-you list as written"), whose always-the-maintainer list names, of record Status changes, only "records' Status changes to Accepted"; every other change merges after green CI and a second agent's review. | **structural** |
> | 2026-12-15 | Priority moves from P1 to P0, the repository's headline; Target stays 2026-12-18. The rollout pull requests have merged in every repository (garita 171, urzua 800, agent-cli-kit 69, decision-agent-kit 109, podio 94, urzuahq.github.io 77), and platform PR 59 went through its queue from a status-page Merge card. Left: the merge queue on the other six repositories' `main` rulesets, which only the maintainer changes, then one pull request through each queue. **Why:** central's roadmap convention of 2026-12-15 (P0 = this week, at most three per repository, the first the headline). | **structural** |
> | 2026-12-24 | Status moves from InProgress to Paused; Target 2026-12-18 and Priority P0 are removed. The fast pull-request path runs in every repository; the merge queue runs in none. This repository's queue was taken off its `main` ruleset on 2026-12-16 at 15:53 UTC, with no reason recorded. Left if it resumes: the queue on all seven `main` rulesets, then one pull request through each. **Why:** the maintainer answered "(A) Not now" to "Do you still want GitHub merge queues?" on the status page on 2026-12-24 (decision 5097), whose option A is that platform pauses this milestone. Merges work without a queue, and a queue makes each one slower. | **structural** |
