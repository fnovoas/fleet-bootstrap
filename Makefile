# fleet-bootstrap: developer entry points.
# Run `make help` to list the targets.

SHELL := /usr/bin/env bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help
MAKEFLAGS += --no-print-directory

# --- Tooling -----------------------------------------------------------------
PYTHON ?= python3
VENV   ?= .venv
VENV_STAMP := $(VENV)/.installed

# Prefer the tools from the project venv when it exists (CI installs them globally).
export PATH := $(CURDIR)/$(VENV)/bin:$(PATH)

# --- Laptop-only paths ---------------------------------------------------------
# These never go in ansible.cfg or the inventory: AWX runs the same repo inside an
# execution environment where they do not exist. Override them on the command line.
ANSIBLE_PRIVATE_KEY_FILE    ?= $(HOME)/.ssh/fleet_ansible_ed25519
ANSIBLE_VAULT_PASSWORD_FILE ?= $(HOME)/.config/fleet-bootstrap/vault-pass
export ANSIBLE_PRIVATE_KEY_FILE
# Only export the vault password file when it exists, so lint and tests still run
# on machines without it (CI).
ifneq ($(wildcard $(ANSIBLE_VAULT_PASSWORD_FILE)),)
export ANSIBLE_VAULT_PASSWORD_FILE
endif

# Personal key that cloud-init authorizes for the default 'ubuntu' user (bootstrap only).
PERSONAL_SSH_KEY ?= $(HOME)/.ssh/id_ed25519

# Extra arguments for every ansible-playbook call, e.g. ANSIBLE_ARGS="--check --diff -l fleet-01".
ANSIBLE_ARGS ?=
PLAYBOOK := ansible-playbook $(ANSIBLE_ARGS)

ROLES_WITH_MOLECULE = $(patsubst roles/%/molecule/default/,%,$(wildcard roles/*/molecule/default/))
SHELL_SCRIPTS = $(shell find scripts healthcheck packaging -type f \( -name '*.sh' -o -name '*.bash' -o -name '*.bats' \) 2>/dev/null | sort)

.PHONY: help venv deps keys vault-pass \
	lab-up lab-down lab-inventory \
	bootstrap provision healthcheck runner awx-deploy awx-configure \
	lint test test-role test-healthcheck deb clean

help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

# --- Setup -------------------------------------------------------------------
venv: $(VENV_STAMP) ## Create .venv and install requirements-dev.txt

$(VENV_STAMP): requirements-dev.txt
	$(PYTHON) -m venv $(VENV)
	$(VENV)/bin/pip install --quiet --upgrade pip
	$(VENV)/bin/pip install --quiet -r requirements-dev.txt
	@touch $@

deps: $(VENV_STAMP) ## Install Ansible collections from collections/requirements.yml
	ansible-galaxy collection install -r collections/requirements.yml

keys: ## Generate the automation SSH key pair if it does not exist
	@if [[ -f "$(ANSIBLE_PRIVATE_KEY_FILE)" ]]; then \
		echo "Key already exists: $(ANSIBLE_PRIVATE_KEY_FILE)"; \
	else \
		install -d -m 700 "$(dir $(ANSIBLE_PRIVATE_KEY_FILE))"; \
		ssh-keygen -t ed25519 -N "" -C "ansible@fleet-bootstrap" -f "$(ANSIBLE_PRIVATE_KEY_FILE)"; \
	fi

vault-pass: ## Generate a random vault password file if it does not exist (mode 600)
	@if [[ -f "$(ANSIBLE_VAULT_PASSWORD_FILE)" ]]; then \
		echo "Vault password file already exists: $(ANSIBLE_VAULT_PASSWORD_FILE)"; \
	else \
		install -d -m 700 "$(dir $(ANSIBLE_VAULT_PASSWORD_FILE))"; \
		( umask 077; $(PYTHON) -c 'import secrets; print(secrets.token_urlsafe(32))' > "$(ANSIBLE_VAULT_PASSWORD_FILE)" ); \
		echo "Created $(ANSIBLE_VAULT_PASSWORD_FILE). Back it up somewhere safe."; \
	fi

# --- Lab (Multipass) -----------------------------------------------------------
lab-up: ## Launch the 4 lab VMs and regenerate the inventory
	scripts/lab-up.sh

lab-down: ## Delete and purge the lab VMs (asks for confirmation; ARGS=-y to skip)
	scripts/lab-down.sh $(ARGS)

lab-inventory: ## Regenerate inventories/lab/hosts.yml from Multipass
	scripts/lab-inventory.sh

# --- Playbooks ---------------------------------------------------------------
bootstrap: ## First run as 'ubuntu' with the personal key: create users only
	$(PLAYBOOK) playbooks/bootstrap.yml -e ansible_user=ubuntu --private-key "$(PERSONAL_SSH_KEY)"

provision: ## Apply the full baseline (playbooks/site.yml)
	$(PLAYBOOK) playbooks/site.yml

healthcheck: ## Install the health check and write a report to reports/
	$(PLAYBOOK) playbooks/healthcheck.yml

runner: ## Register the self-hosted GitHub Actions runner
	$(PLAYBOOK) playbooks/runner.yml

awx-deploy: ## Install k3s, the AWX Operator and AWX on awx-01
	$(PLAYBOOK) playbooks/awx-deploy.yml

awx-configure: ## Configure AWX objects (configuration as code)
	$(PLAYBOOK) playbooks/awx-configure.yml

# --- Quality -----------------------------------------------------------------
lint: ## Run yamllint, ansible-lint, shellcheck and the vault check
	yamllint .
	ansible-lint
	@if [[ -n "$(SHELL_SCRIPTS)" ]]; then \
		echo "shellcheck $(SHELL_SCRIPTS)"; \
		shellcheck $(SHELL_SCRIPTS); \
	fi
	scripts/check-vault-encrypted.sh

test-role: ## Run Molecule for one role: make test-role ROLE=ufw
	@[[ -n "$(ROLE)" ]] || { echo "Usage: make test-role ROLE=<role>" >&2; exit 2; }
	@[[ -d "roles/$(ROLE)/molecule/default" ]] || { echo "No Molecule scenario in roles/$(ROLE)" >&2; exit 2; }
	cd roles/$(ROLE) && molecule test

test: ## Run Molecule for every role that has a scenario
	@if [[ -z "$(ROLES_WITH_MOLECULE)" ]]; then \
		echo "No roles with a Molecule scenario yet."; \
	else \
		for role in $(ROLES_WITH_MOLECULE); do \
			$(MAKE) test-role ROLE=$$role; \
		done; \
	fi

test-healthcheck: ## Run the bats tests of healthcheck.sh
	bats healthcheck/tests

deb: ## Build the .deb package: make deb VERSION=x.y.z
	@[[ -n "$(VERSION)" ]] || { echo "Usage: make deb VERSION=x.y.z" >&2; exit 2; }
	packaging/build-deb.sh "$(VERSION)"

clean: ## Remove build artifacts (build/, dist/)
	rm -rf build dist
