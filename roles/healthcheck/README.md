# healthcheck

Installs the `fleet-healthcheck` Debian package and writes its configuration,
`/etc/fleet-healthcheck/healthcheck.conf`.

## What it does

- Downloads `fleet-healthcheck_<version>_all.deb` from the GitHub release of
  `healthcheck_repo` and checks it against the release's `SHA256SUMS`
  (`healthcheck_install_source: release`). The alternative is to copy a `.deb` from
  the controller (`healthcheck_install_source: local`, used by Molecule and CI).
- Installs it with `apt`, which also installs its dependencies. Running the role again
  with the same version changes nothing. A new `healthcheck_version` upgrades the package.
- Templates the configuration from the variables below. When
  `healthcheck_ping_targets` is empty, the host pings its default gateway and every
  other host of `healthcheck_ping_peer_groups`, using their `ansible_host`.

The `release` source needs the release tag `v<healthcheck_version>` to exist and the
repository to be public, because the download is not authenticated.

## Variables

| Variable | Default | Description |
|---|---|---|
| `healthcheck_version` | `"0.1.0"` | Package version (release tag without `v`) |
| `healthcheck_repo` | `fnovoas/fleet-bootstrap` | Repository that publishes the releases |
| `healthcheck_install_source` | `release` | `release` or `local` |
| `healthcheck_local_deb` | `""` | `.deb` on the controller for `local` |
| `healthcheck_base_url` | release download URL | Base URL of the `.deb` and `SHA256SUMS` |
| `healthcheck_cache_dir` | `/var/cache/fleet-healthcheck` | Where the `.deb` is kept on the host |
| `healthcheck_disk_mounts` | `["/"]` | Paths whose file system usage is checked |
| `healthcheck_disk_max_used_pct` | `85` | Maximum disk usage (%) |
| `healthcheck_mem_min_available_pct` | `10` | Minimum available memory (%) |
| `healthcheck_services` | `[ssh, chrony, ufw]` | systemd units that must be active |
| `healthcheck_dns_names` | `[github.com, ubuntu.com]` | Names resolved with `getent` and `dig` |
| `healthcheck_dns_server` | `""` | Server for `dig @server` (empty: system resolver) |
| `healthcheck_ping_targets` | `[]` | Hosts to ping (empty: gateway + peers) |
| `healthcheck_ping_peer_groups` | `[fleet, awx]` | Groups whose hosts are pinged by default |
| `healthcheck_ping_count` | `2` | Echo requests per target |
| `healthcheck_ping_timeout` | `2` | Seconds to wait for each reply |

In the lab inventory, `group_vars/fleet` adds `nginx` to `healthcheck_services`.

## Testing

`make test-role ROLE=healthcheck`. The scenario installs
`dist/fleet-healthcheck_0.0.0-ci_all.deb`. It builds that package on the controller if
it is missing, and in CI it takes the one built by the `healthcheck` job
(`HEALTHCHECK_DEB`). The checks are limited to ones that pass in a container without
external DNS: disk, memory, `systemd-journald`, and a ping to the container's gateway.
Verify asserts that the package and configuration are in place and that
`fleet-healthcheck` reports PASS.
