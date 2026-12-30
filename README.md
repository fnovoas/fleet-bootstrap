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

## Ansible collections source

**Decision (2026-12-30):** collections are installed from their upstream Git
repositories, each pinned to the commit of its release tag, instead of from
[Ansible Galaxy](https://galaxy.ansible.com). The pins live in
[`collections/requirements.yml`](collections/requirements.yml), which `make deps`, CI,
Molecule and AWX all read.

**Why:**

- **Availability.** Galaxy has returned HTTP 503 on every endpoint since 2026-12-26,
  with no announced date for its return. Any install that needs Galaxy fails, so CI
  could not run.
- **Integrity.** The outage was publicly reported as a security incident, with Galaxy
  taken offline for containment. Pinning a commit SHA from the project's own
  repository removes the registry from the supply chain. A pinned commit cannot be
  changed by re-uploading a package or moving a tag.

**Verification of the copies already in use:** the collections installed on the
controller from Galaxy on 2026-12-10 were compared, file by file (SHA-256), with the
source of their release tags on GitHub:

| Collection | Version | Result |
|---|---|---|
| `community.general` | 14.1.0 | 3387 files identical |
| `ansible.posix` | 2.2.2 | 215 files identical |
| `community.docker` | 5.4.1 | 646 files identical |
| `community.library_inventory_filtering_v1` | 1.1.5 | 66 files identical |
| `awx.awx` | 24.6.1 | 150 files identical. 1 file differs only in the version string the build writes into it (`0.0.1-devel` → `24.6.1`) |

The only other files present in the installed copies were `MANIFEST.json` and
`FILES.json`, which `ansible-galaxy` generates when it builds a collection. No changes
to the code were found.

**Trade-offs:**

- **Dependencies.** `community.library_inventory_filtering_v1` (a dependency of
  `community.docker`) is listed explicitly, so the resolver never falls back to Galaxy.
- **`awx.awx`.** Its Git repository has to be built before it can be installed, so it
  is not installed from Git yet. It is only needed by the AWX configuration playbook
  and will be added together with that playbook.
- **Updates.** Updating a collection means looking up the commit of the new release tag
  (for example
  `gh api repos/ansible-collections/community.general/git/ref/tags/<version>`) and
  updating both the SHA and the version comment.

This decision can be revisited once Galaxy is back and its incident report is
published.

<!-- TODO: architecture, roles, quickstart for the lab, tests, releases, AWX, runner,
     teardown, troubleshooting, repository layout and known limitations. -->

## License

[MIT](LICENSE)
