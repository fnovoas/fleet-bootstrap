# users

Creates the SSH login group, the automation account used by Ansible and AWX, and human
admin accounts with sudo drop-ins in `/etc/sudoers.d/`. Removes unwanted accounts.

## What it does

- Creates `users_ssh_group` (default `sshusers`); sshd only admits its members.
- Creates the automation user with passwordless sudo and exclusive `authorized_keys`.
- Creates admins from `users_admins`, each with its own keys and sudo drop-in
  (`/etc/sudoers.d/90-fleet-<user>`, mode 0440, checked with `visudo -cf`).
- Adds existing accounts in `users_extra_ssh_members` to the login group (never creates them).
- Removes `users_absent` accounts, their home and their drop-in.
- Locks the password of every managed account (`users_lock_passwords`).

## Variables

| Variable | Default | Description |
|---|---|---|
| `users_ssh_group` | `sshusers` | Group allowed to log in over SSH |
| `users_automation_user` | `ansible` | Automation account |
| `users_automation_comment` | `Ansible automation` | GECOS comment |
| `users_automation_ssh_keys` | `[]` | Public keys (exclusive; untouched while empty) |
| `users_admins` | `[]` | `[{name, comment, shell, ssh_keys, sudo_nopasswd}]` |
| `users_absent` | `[]` | Accounts to remove |
| `users_extra_ssh_members` | `[]` | Existing accounts added to the login group |
| `users_lock_passwords` | `true` | Lock passwords of managed accounts |
| `users_sudoers_prefix` | `90-fleet-` | Prefix of the sudoers drop-ins |

Inputs are validated by `meta/argument_specs.yml`.

## Example

```yaml
- hosts: all
  become: true
  roles:
    - role: users
      vars:
        users_automation_ssh_keys: ["ssh-ed25519 AAAA... ansible@fleet"]
        users_admins:
          - name: alice
            ssh_keys: ["ssh-ed25519 AAAA... alice@laptop"]
```

## Testing

`make test-role ROLE=users`: converge, idempotence and verify (group membership, locked
password, `sudo -l` output, drop-in modes, `visudo -c`, removed accounts).
