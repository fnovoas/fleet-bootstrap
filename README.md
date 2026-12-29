# Fleet Bootstrap – Ansible Server Provisioning & Health Checks

[![CI](https://github.com/fnovoas/fleet-bootstrap/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/fnovoas/fleet-bootstrap/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Idempotent Ansible roles that take Ubuntu Server 24.04 hosts from a fresh install to a
production-ready baseline from one inventory (users and sudo, key-only SSH, UFW, chrony,
Nginx under systemd). The project also includes a health check packaged as a versioned
`.deb`, a CI pipeline with ansible-lint and Molecule, AWX on a single-node k3s cluster for
provisioning and scheduled health checks, and a role that registers a self-hosted
GitHub Actions runner.

> **Status:** work in progress. The repository scaffold is in place; roles,
> playbooks and pipelines are being added incrementally.

## Prerequisites

Ubuntu laptop with `git`, `gh`, `make`, `python3-venv`, `jq`, `shellcheck`, `bats`,
Docker Engine (for Molecule) and Multipass (for the lab VMs).

```bash
sudo apt install git make python3-venv jq shellcheck bats
sudo snap install multipass
```

## Getting started

```bash
git clone https://github.com/fnovoas/fleet-bootstrap.git
cd fleet-bootstrap
make venv deps keys   # Python tooling, Ansible collections, automation SSH key
make vault-pass       # random Ansible Vault password in ~/.config/fleet-bootstrap/vault-pass
make lint

make lab-up           # 4 Multipass VMs (fleet-01..03, awx-01) + inventories/lab/hosts.yml
make bootstrap        # first run as 'ubuntu' with your personal key: creates the accounts
make provision        # full baseline; a second run reports changed=0
```

`make bootstrap` uses `~/.ssh/id_ed25519` (override with `PERSONAL_SSH_KEY=...`). If that
key has a passphrase, load it into your agent first with `ssh-add`.

Run `make help` to list all targets. Laptop-only paths (SSH key, vault password file) are
passed to Ansible through environment variables exported by the `Makefile`, never through
`ansible.cfg` or the inventory, so AWX can run the same repository unchanged.

<!-- TODO: architecture, roles, quickstart for the lab, tests, releases, AWX, runner,
     teardown, troubleshooting, repository layout and known limitations. -->

## License

[MIT](LICENSE)
