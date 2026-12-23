SHELL := /bin/bash
.DEFAULT_GOAL := ci

export PYTHON ?= python3

.PHONY: ci presubmit scripts-test shellcheck

scripts-test:
	ci/scripts/ci-gate.test.sh
	ci/scripts/rerun-no-runner.test.sh
	ci/scripts/workflow-lint.test.sh
	ci/scripts/pyyaml-pin.test.sh
	ci/scripts/tool-pins.test.sh
	ci/scripts/pr-actors.test.sh
	ci/scripts/records.test.sh
	ci/scripts/contract-pin.test.sh
	ci/scripts/changeset.test.sh
	ci/scripts/test-no-leak.test.sh
	ci/scripts/rust-tests.test.sh
	ci/scripts/rust-workflow.test.sh
	ci/scripts/changes.test.sh
	ci/scripts/presubmit.test.sh
	agents/identity/identity.test.sh

shellcheck:
	shellcheck ci/scripts/*.sh agents/identity/mint-token agents/identity/git-credential-urzuahq-agents agents/identity/gh-agent agents/identity/identity.test.sh

ci: shellcheck scripts-test

# This repository has no Cargo workspace and its suite runs in seconds, so the fast path runs every check.
presubmit:
	ci/scripts/presubmit.sh --check '$(MAKE) shellcheck' --check '$(MAKE) scripts-test'
