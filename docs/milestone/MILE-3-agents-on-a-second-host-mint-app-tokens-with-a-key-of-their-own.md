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
- The ssh route is gone from the repository: `mint-remote` and `mint-over-ssh` are removed.
  Evidence: platform PR 20.
- The ssh route is gone from the hosts. Evidence: `grep -c devbox2-mint ~/.ssh/authorized_keys`
  on the devbox prints 0, and devbox2 has no `mint_ed25519`.
