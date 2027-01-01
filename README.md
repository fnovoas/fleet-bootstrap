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

## Health check

[`healthcheck/healthcheck.sh`](healthcheck/healthcheck.sh) is installed on every host as
`/usr/bin/fleet-healthcheck` by the `fleet-healthcheck` Debian package. It checks disk
usage, available memory, systemd services, DNS resolution (`getent` and `dig`) and
ping reachability. It prints one PASS/FAIL line per check, then a summary.

```text
$ fleet-healthcheck
PASS disk:/ used=42% max=85%
PASS memory available=71% (1398/1967 MiB) min=10%
PASS service:ssh active
FAIL service:nginx state=inactive
PASS dns:github.com getent=140.82.112.4 dig_answers=1
PASS ping:1.1.1.1 reachable count=2
RESULT: FAIL (5/6)
```

```text
fleet-healthcheck [-c FILE] [--json] [-o FILE] [-q] [-V] [-h]
  -c FILE   configuration file (default: /etc/fleet-healthcheck/healthcheck.conf)
  --json    print the result as JSON instead of text
  -o FILE   also write the result to FILE
  -q        quiet: print only the summary line (text output only)
  -V        print the version and exit
```

| Exit code | Meaning |
|---|---|
| 0 | every check passed |
| 1 | at least one check failed |
| 2 | invalid usage or configuration |
| 3 | a required command is missing |

The configuration file holds `KEY=value` lines (see
[`healthcheck.conf.example`](healthcheck/healthcheck.conf.example)). It is parsed, not
sourced, so it can never run commands. Unknown keys and invalid values make
`fleet-healthcheck` exit with code 2. The package marks it as a conffile, so local edits
survive upgrades.

### Fleet health report

```bash
make healthcheck
```

[`playbooks/healthcheck.yml`](playbooks/healthcheck.yml) uses the
[`healthcheck`](roles/healthcheck/README.md) role to install the package from the GitHub
release and configure it on every host. It then runs `fleet-healthcheck --json` on each
host and writes an aggregated report:

- **Report files:** `reports/healthcheck-<UTC time>.md` (a table of checks × hosts,
  plus the failures) and the same data as `.json`.
- **Console:** a one-line summary per host.
- **AWX:** the report is published with `set_stats`, so it appears in the job's
  artifacts.

If any host fails a check, or `fleet-healthcheck` cannot run on it, the report marks
that host and the playbook fails at the end. A scheduled run then shows the problem as
a failed job.

Tests use [bats](https://github.com/bats-core/bats-core) with stubbed `df`, `free`,
`systemctl`, `getent`, `dig` and `ping`, so they run anywhere without touching the host:

```bash
make test-healthcheck
```

## Releases

Pushing an annotated tag `vX.Y.Z` runs [`release.yml`](.github/workflows/release.yml).
It runs shellcheck and the bats tests, builds `fleet-healthcheck_X.Y.Z_all.deb` with
`dpkg-deb`, and publishes it with a `SHA256SUMS` file as a GitHub release. The package
version is the tag without the `v`. A tag with a SemVer pre-release suffix
(`vX.Y.Z-rc.1`) is published as a pre-release.

```bash
git tag -a v0.1.0 -m "v0.1.0" && git push origin v0.1.0
```

To build the package locally (output in `dist/`), or to install a released package by hand:

```bash
make deb VERSION=0.1.0
sudo apt install ./fleet-healthcheck_0.1.0_all.deb
```

Builds are reproducible: file timestamps come from the last commit
(`SOURCE_DATE_EPOCH`), so the same commit and version always produce the same `.deb`.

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
