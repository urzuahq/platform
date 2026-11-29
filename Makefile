SHELL := /bin/bash
.DEFAULT_GOAL := ci

export PYTHON ?= python3

.PHONY: ci scripts-test shellcheck

scripts-test:
	ci/scripts/ci-gate.test.sh
	ci/scripts/workflow-lint.test.sh
	ci/scripts/pyyaml-pin.test.sh
	ci/scripts/tool-pins.test.sh
	ci/scripts/contract-pin.test.sh
	ci/scripts/changeset.test.sh
	agents/identity/identity.test.sh

shellcheck:
	shellcheck ci/scripts/*.sh agents/identity/mint-token agents/identity/git-credential-urzuahq-agents agents/identity/gh-agent agents/identity/mint-remote agents/identity/mint-over-ssh agents/identity/identity.test.sh

ci: shellcheck scripts-test
