# ssh_hardening

Key-only OpenSSH server through the drop-in `/etc/ssh/sshd_config.d/10-fleet-hardening.conf`.

## What it does

- Installs `openssh-server`.
- Refuses to continue unless a member of `ssh_hardening_allow_groups` has a non-empty
  `authorized_keys` file, so a run cannot lock everybody out.
- Writes the drop-in (validated with `sshd -t`): no root login, no passwords, no
  keyboard-interactive, `AuthenticationMethods publickey`, `AllowGroups`, short timeouts.
- Rewrites `PasswordAuthentication yes` in `50-cloud-init.conf` if present.
- Validates the full configuration and reloads `ssh` through a handler.

sshd keeps the first value it reads and loads drop-ins in lexical order, so `10-` wins over
`50-cloud-init.conf`.

## Variables

| Variable | Default | Description |
|---|---|---|
| `ssh_hardening_port` | `22` | Only 22 is supported (Ubuntu 24.04 listens through `ssh.socket`) |
| `ssh_hardening_allow_groups` | `[sshusers]` | `AllowGroups` |
| `ssh_hardening_permit_root_login` | `"no"` | `PermitRootLogin` |
| `ssh_hardening_password_authentication` | `false` | `PasswordAuthentication` |
| `ssh_hardening_x11_forwarding` | `false` | `X11Forwarding` |
| `ssh_hardening_max_auth_tries` | `3` | `MaxAuthTries` |
| `ssh_hardening_login_grace_time` | `30` | `LoginGraceTime` |
| `ssh_hardening_client_alive_interval` | `300` | `ClientAliveInterval` |
| `ssh_hardening_client_alive_count_max` | `2` | `ClientAliveCountMax` |
| `ssh_hardening_extra_options` | `{}` | Extra `Option: value` pairs |
| `ssh_hardening_dropin` | `.../10-fleet-hardening.conf` | Drop-in path |
| `ssh_hardening_require_authorized_keys` | `true` | Anti-lockout check |

## Example

```yaml
- hosts: all
  become: true
  roles:
    - role: users
    - role: ssh_hardening
```

## Testing

`make test-role ROLE=ssh_hardening`: the prepare step adds a user with a key and a
cloud-init drop-in enabling passwords; verify checks the effective `sshd -T` values.
