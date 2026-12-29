# chrony

Time synchronization with chrony. Installing it replaces `systemd-timesyncd`.

## What it does

- Installs `chrony` and removes `systemd-timesyncd`.
- Templates `/etc/chrony/chrony.conf` (pools, `makestep`, `rtcsync`) and
  `/etc/default/chrony` (`DAEMON_OPTS`).
- Sets the time zone.
- Enables and starts `chrony`; configuration changes restart it through a handler.

## Variables

| Variable | Default | Description |
|---|---|---|
| `chrony_pools` | Ubuntu pools | One `pool` line each |
| `chrony_makestep` | `"1.0 3"` | `makestep` arguments |
| `chrony_rtcsync` | `true` | Keep the hardware clock in sync |
| `chrony_timezone` | `Etc/UTC` | System time zone |
| `chrony_daemon_opts` | `"-F 1"` | chronyd options |

## Testing

`make test-role ROLE=chrony`. The scenario sets `chrony_daemon_opts: "-F 1 -x"` so chronyd
never adjusts the clock of the machine running the tests. In a container the service is
checked, not the synchronization; on real hosts use `chronyc tracking`.
