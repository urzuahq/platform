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
- Each repository's default-branch ruleset requires code-owner review, dismisses stale approvals
  and does not require last-push approval. Evidence: `gh api repos/urzuahq/<repo>/rulesets/<id>`
  shows `require_code_owner_review` and `dismiss_stale_reviews_on_push` true and
  `require_last_push_approval` false.
- In each repository, a pull request the App opens in a class needing no approval merges with
  none, and one in the guarded class is refused a merge until the maintainer approves. Evidence:
  platform PRs 16 and 17, agent-cli-kit PRs 36 and 37, decision-agent-kit PRs 73 and 76, and a
  pair each in garita and urzua; for each guarded one, the App's merge refused with "Waiting on
  code owner review" before the approval.
- RFC-1 R9 asks for a ruleset with no code-owner review. It is amended to this one, which is the
  maintainer's to accept.
