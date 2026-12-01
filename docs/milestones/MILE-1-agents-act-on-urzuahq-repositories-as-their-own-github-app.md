---
Stable-Id: 01M8RC9N9T185H7JKTJ4EN68VF
Status: Planned
Date: 2026-12-01
Author: beauwilliams
---
# 1 — Agents act on urzuahq repositories as their own GitHub App

The maintainer's decisions 140, 174 and 256: plan the agents' own identity, make it a GitHub App on
the five code repositories, and merge its token scripts.

## Outcome

Coding agents push, open, review and merge pull requests in urzuahq's five code repositories as
the `urzuahq-agents` GitHub App, never as the maintainer, so the maintainer's approval is a review
by someone other than the author.

## Done means

- The App is installed on urzua, garita, platform, agent-cli-kit and decision-agent-kit only.
  Evidence: `gh-agent api /installation/repositories --jq '.repositories[].name'`.
- `agents/identity` mints tokens, and its git credential helper and `gh-agent` act as the App.
  Evidence: `agents/identity/identity.test.sh` passes.
- A pull request opened through it is authored by `app/urzuahq-agents`, and the maintainer's
  approval is recorded on it. Evidence: platform PR 14.
