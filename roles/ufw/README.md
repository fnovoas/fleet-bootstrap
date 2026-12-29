# ufw

UFW firewall: deny inbound by default, allow outbound, open only what is needed.

## What it does

Tasks run in an order that avoids a lockout:

1. Install `ufw`.
2. Set default policies and logging.
3. Allow SSH from `ufw_mgmt_cidr` without rate limiting.
4. Rate-limit (`limit`) SSH from anywhere else, or allow it when `ufw_ssh_limit: false`.
5. Apply `ufw_rules`.
6. Enable the firewall.

The management rule comes before the `limit` rule because ufw applies the first match and
`limit` blocks more than 6 connections in 30 seconds from one address, which Ansible and AWX
can exceed.

## Variables

| Variable | Default | Description |
|---|---|---|
| `ufw_default_incoming` | `deny` | Default inbound policy |
| `ufw_default_outgoing` | `allow` | Default outbound policy |
| `ufw_logging` | `low` | Logging level |
| `ufw_mgmt_cidr` | `fleet_mgmt_cidr` or `""` | Subnet with unrestricted SSH |
| `ufw_ssh_port` | `22` | SSH port |
| `ufw_ssh_limit` | `true` | Rate-limit SSH from other sources |
| `ufw_rules` | `[]` | `[{rule, port, proto, from_ip, comment}]` |
| `ufw_enable` | `true` | Enable the firewall |

## Example

```yaml
ufw_rules:
  - { port: "80", proto: tcp, comment: HTTP }
  - { from_ip: 10.42.0.0/16, comment: k3s pods }
```

## Testing

`make test-role ROLE=ufw`: runs in a privileged container, where ufw can be enabled.
Verify checks `ufw status verbose` and the rule order.
