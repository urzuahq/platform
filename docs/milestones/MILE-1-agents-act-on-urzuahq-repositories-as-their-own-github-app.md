---
Stable-Id: 01M8RC9N9T185H7JKTJ4EN68VF
Status: Shipped
Date: 2026-12-01
Author: beauwilliams
Realized-by: test:agents/identity/identity.test.sh
---
# 1 — Agents act on urzuahq repositories as their own GitHub App

The maintainer's decisions 140, 174 and 256: plan the agents' own identity, make it a GitHub App on
the five code repositories, and merge its token scripts.

## Outcome

Coding agents push, open, review and merge pull requests in urzuahq's five code repositories as
the `urzuahq-agents` GitHub App, never as the maintainer, so the maintainer's approval is a review
by someone other than the author.

## Done means

- The App is installed on every urzuahq repository.
  Evidence: `gh-agent api /installation/repositories --jq '.repositories[].name'`.
- `agents/identity` mints tokens, and its git credential helper and `gh-agent` act as the App.
  Evidence: `agents/identity/identity.test.sh` passes.
- A pull request opened through it is authored by `app/urzuahq-agents`, and the maintainer's
  approval is recorded on it. Evidence: platform PR 14.

> **Revision log**
>
> | Date | Change | Class |
> |---|---|---|
> | 2026-12-01 | The first Done-means item reads "installed on every urzuahq repository", not "on urzua, garita, platform, agent-cli-kit and decision-agent-kit only". **Why:** the maintainer added the App to the organization's remaining repositories (status-page todo 588) and kept it on all of them (status-page decision 664); the item now states that fact. | **substantive** |
> | 2026-12-01 | Realized-by: `agents/identity/identity.test.sh`, which passes. The App is on every urzuahq repository, and platform PR 14 was authored by `app/urzuahq-agents` and approved by the maintainer. Status computed by `urzua fix --apply`. | **evidence** |
> | 2026-12-01 | Tool-authored (by beauwilliams, identity: gh-verified, actor: agent): recomputed `Status` from `Realized-by computes to Verified` -- stated `Planned` disagreed with the computed value `Done`. | **structural** |
