---
Stable-Id: 01M8RC9NPK8VMQVH7E4812YPS6
Status: Planned
Date: 2026-12-01
Author: beauwilliams
---
# 2 — GitHub enforces each repository's garita approvals

The maintainer's request of 2026-11-29 to enforce approvals, and decision 63 (platform's risk
classes).

## Outcome

In each of the five code repositories, GitHub requires the maintainer's approval exactly where
the repository's garita classes ask for one, and nowhere else.

## Done means

- Each repository has a `.github/CODEOWNERS` that owns its guarded paths and nothing else.
  Evidence: platform PR 15, agent-cli-kit PR 34, decision-agent-kit PR 72, garita PR 77, urzua
  PR 683; and for a path of each class, `garita risk` on a throwaway commit touching it names a
  class that needs an approval exactly when CODEOWNERS gives the path an owner.
- Each repository's default-branch ruleset requires code-owner review, dismisses stale approvals
  and does not require last-push approval. Evidence: `gh api repos/urzuahq/<repo>/rulesets/<id>`
  shows `require_code_owner_review` and `dismiss_stale_reviews_on_push` true and
  `require_last_push_approval` false.
- In each repository, a pull request the App opens in a class needing no approval merges with
  none, and one in the guarded class cannot merge until the maintainer approves. Evidence: for
  each repository, the pair of pull requests, and on the guarded one a comment quoting the App's
  `gh pr merge` refused with "Waiting on code owner review" before the approval.
- RFC-1 R9 requires code-owner review on guarded paths. Evidence: the RFC-1 revision-log row that
  amends R9, and its pull request.
