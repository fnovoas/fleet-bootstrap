# nginx

Nginx managed by systemd, with an explicit restart policy, a static page and a health
endpoint.

## What it does

- Installs `nginx`.
- Adds `/etc/systemd/system/nginx.service.d/10-fleet.conf` with `Restart=`, `RestartSec=`
  and `LimitNOFILE=` (systemd is reloaded and nginx restarted when it changes).
- Hides the version (`server_tokens off`) and disables the default site.
- Serves `nginx_web_root/index.html` and `location = /healthz` (returns `ok`).
- Validates with `nginx -t` before every reload or restart.
- Enables and starts the service.

The page only contains values that do not change between runs, so the role stays idempotent.

## Variables

| Variable | Default | Description |
|---|---|---|
| `nginx_listen_port` | `80` | HTTP port |
| `nginx_listen_ipv6` | `true` | Also listen on `[::]` |
| `nginx_server_name` | `inventory_hostname` | `server_name` |
| `nginx_site_title` | `Fleet Bootstrap` | Page title |
| `nginx_web_root` | `/var/www/fleet` | Document root |
| `nginx_systemd_restart` | `on-failure` | `Restart=` |
| `nginx_systemd_restart_sec` | `5s` | `RestartSec=` |
| `nginx_limit_nofile` | `65535` | `LimitNOFILE=` |

## Testing

`make test-role ROLE=nginx`: verify queries `/healthz` and `/`, reads the unit properties
(`Restart=on-failure`, enabled, active) and runs `nginx -t`.
