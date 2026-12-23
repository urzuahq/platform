---
Stable-Id: 01MAHM9EC3CTXTZ2QVCYGC4BD7
Status: Planned
Date: 2026-12-23
Author: beauwilliams
---
# 6 — A job that never got a runner is re-run automatically

Decision 4731, on a request from decision 4716. GitHub cancels a job that no hosted macOS runner
picks up within about 15 minutes, which has stalled releases in urzua, garita and this repository.
urzua's v0.5.0 was the latest release with no files attached.

## Outcome

When a release run, a `ci` run on `main` or a `full` run ends with a job that never got a runner, the
job and the jobs that need it run again on the same commit, up to five attempts in total, with no
person involved. Each attempt recovers one job. After the fifth, the run stays red and the helper is red too.

A release checks as much as before. The helper never marks a job passed or skipped. It re-runs only a
job that was cancelled with no runner and no steps and carries GitHub's own "not acquired by Runner"
annotation, and with it the jobs that need it. A run in which anything was cancelled for another
reason, by a person or a timeout, is left alone.

The helper waits for each attempt to finish rather than relying on `workflow_run` to fire again,
because events made with `GITHUB_TOKEN` may start no workflow. A repository whose own workflows start
from `publish release`, as urzua's Homebrew tap does, must check that they still start after a re-run.

Reusing a macOS pass from an earlier commit was considered and refused: a release's merge commit has no
earlier pass of its own, so that would weaken the check.

## Done means

- `ci/actions/rerun-no-runner` exists, with planted cases for a lost job, a real failure, a person's
  cancellation and the attempt limit. Evidence: its pull request with `ci` green.
- This repository calls it, with `actions: write` on that one job alone, and it has re-run a job that
  got no runner. Evidence: the helper's run and the attempt it started.
- A platform tag carries it. Evidence: the tag.
- garita and urzua call it for `publish release`, `ci` on `main` and `full`, pinned by SHA. Evidence:
  their pull requests.
