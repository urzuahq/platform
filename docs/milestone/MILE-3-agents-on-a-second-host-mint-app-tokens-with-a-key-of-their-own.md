---
Stable-Id: 01M8RC9P3D79T1CDZZ28SPEVEJ
Status: Planned
Date: 2026-12-01
Author: beauwilliams
---
# 3 — Agents on a second host mint App tokens with a key of their own

The maintainer's decision 303, replaced on 2026-12-01 in central's thread: "we can just have a new
key for that one".

## Outcome

Agents on devbox2 act as the App with a private key of its own, which can be revoked without the
devbox's.

## Done means

- devbox2 holds its own App key and mints locally with `mint-token`. Evidence: `mint-token
  decision-agent-kit` there prints a token.
- The ssh route is gone: no mint key in the devbox's `authorized_keys`, and `mint-remote` and
  `mint-over-ssh` removed from the repository. Evidence: platform PR 20.
