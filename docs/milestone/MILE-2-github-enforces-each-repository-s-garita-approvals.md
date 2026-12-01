---
Stable-Id: 01M8RC9NPK8VMQVH7E4812YPS6
Status: Planned
Date: 2026-12-01
Author: beauwilliams
---
# 2 — GitHub enforces each repository's garita approvals

Central's request of 2026-11-29 to enforce approvals, and the maintainer's decision 63 (platform's
risk classes).

## Outcome

In each of the five code repositories, GitHub requires the maintainer's approval exactly where
the repository's garita classes ask for one, and nowhere else.

## Done means

- Each repository has a `.github/CODEOWNERS` that owns exactly its guarded paths. Evidence:
  platform PR 15, agent-cli-kit PR 34, decision-agent-kit PR 72, garita PR 77, urzua PR 683.
- Each repository's `main` ruleset requires code-owner review, dismisses stale approvals and does
  not require last-push approval. Evidence: the ruleset read back.
- In each repository, a pull request the App opens in a class needing no approval merges with
  none, and one in the guarded class stays blocked until the maintainer approves. Evidence:
  platform PRs 16 and 17, agent-cli-kit PRs 36 and 37, and the same pair in the other three.
