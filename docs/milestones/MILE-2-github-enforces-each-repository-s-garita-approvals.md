---
Stable-Id: 01M8RC9NPK8VMQVH7E4812YPS6
Status: Done
Date: 2026-12-01
Author: beauwilliams
Realized-by: code:.github/CODEOWNERS, spec:docs/rfc/RFC-1-the-org-s-ci-and-release-standard.md
---
# 2 — GitHub enforces each repository's garita approvals

The maintainer's request of 2026-11-29 to enforce approvals, and decision 63 (platform's risk
classes).

## Outcome

In each of the five code repositories and the site (`urzuahq.github.io`), GitHub requires the maintainer's approval exactly where
the repository's garita classes ask for one, and nowhere else.

## Done means

- Each repository has a `.github/CODEOWNERS` that owns its guarded paths and nothing else.
  Evidence: platform PR 15, agent-cli-kit PR 34, decision-agent-kit PR 72, garita PR 77, urzua
  PR 683, urzuahq.github.io PR 18; and for a path of each class, `garita risk` on a throwaway commit touching it names a
  class that needs an approval exactly when CODEOWNERS gives the path an owner.
- Each repository's default-branch ruleset requires code-owner review, dismisses stale approvals
  and does not require last-push approval. Evidence: `gh api repos/urzuahq/<repo>/rulesets/<id>`
  shows `require_code_owner_review` and `dismiss_stale_reviews_on_push` true and
  `require_last_push_approval` false.
- In each repository, a pull request the App opens in a class needing no approval merges with
  none, and one in the guarded class cannot merge until the maintainer approves. Evidence: for
  each repository, the pair of pull requests, and on the guarded one a comment quoting the App's
  merge refused with "Waiting on code owner review" before the approval. For garita, the
  refusal's wording is gh's own check, "the base branch policy prohibits the merge".
- RFC-1 R9 requires code-owner review on guarded paths. Evidence: the RFC-1 revision-log row that
  amends R9, and its pull request.

> **Revision log**
>
> | Date | Change | Class |
> |---|---|---|
> | 2026-12-01 | The outcome and the CODEOWNERS item name the site, `urzuahq.github.io`, with its CODEOWNERS PR 18. **Why:** the maintainer put the site's evidence in this milestone rather than a record of its own (status-page decisions 615 and 648, "yes, as read"). | **substantive** |
> | 2026-12-01 | The pair item accepts garita's refusal in gh's wording, "the base branch policy prohibits the merge", not only "Waiting on code owner review". **Why:** the maintainer counted garita PR 82's refusal as it stands (status-page decision 686, "b: accept garita's, redo two"). | **substantive** |
> | 2026-12-01 | Realized-by: this repository's `.github/CODEOWNERS` (PR 15) and RFC-1 (R9, amended in PR 22). The other repositories' evidence: CODEOWNERS in agent-cli-kit PR 34, decision-agent-kit PR 72, garita PR 77, urzua PR 683, urzuahq.github.io PR 18. Every default-branch ruleset (platform 28195242, agent-cli-kit 28209690, decision-agent-kit 28274993, garita 27939281, urzua 27249299, urzuahq.github.io 28514608) is active with code-owner review and dismiss-stale on, and last-push approval off. Each repository's pair, with the App merging the routine half with no review and the guarded half's refusal quoted on it: platform 16 and 25, agent-cli-kit 36 and 37, decision-agent-kit 73 and 79, garita 80 and 82, urzua 688 and 689, urzuahq.github.io 20 and 21. Status computed by `urzua fix --apply`. | **evidence** |
> | 2026-12-01 | Tool-authored (by beauwilliams, identity: gh-verified, actor: agent): recomputed `Status` from `Realized-by computes to Implemented` -- stated `Planned` disagreed with the computed value `Done`. | **structural** |
> | 2026-12-07 | In platform, the guarded class now needs 0 approvals and a new `protected` class needs 1; `.github/CODEOWNERS` owns only the protected paths (including the added `.urzua/**`), in PR 30 (054b696). The first Done-means item's "its guarded paths and nothing else" and the third item's guarded-class refusal describe platform as verified on 2026-12-01 and no longer hold for it; the other five repositories are unchanged. **Why:** the maintainer chose "A" on decision 1064: guarded changes merge without a person, and only protected paths need the maintainer's approval. | **structural** |
> | 2026-12-10 | Decision 2607 (the maintainer on the status page, 2026-12-10: "a: extend 2401 to all domains, always-you list as written") narrows the protected class, CODEOWNERS and the urzua path gate in platform PR 52 to `.github/**`, the install, release, secret and records-gate CI paths; `.garita`, `.orch`, `.podio` and `.urzua` config merge after green CI and a second agent's review of the exact head. `Status` unchanged. **Why:** this record names which paths need the maintainer's review. | **structural** |
