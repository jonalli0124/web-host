# Core

Everything a web host needs. Copy each template, fill in the `<placeholders>`, and keep your filled-in copies out
of git (name them `*.local`, which `.gitignore` skips).

| File | Use |
|---|---|
| `Caddyfile.template` | Caddy: TLS, security headers, static files from `/srv/site`, an `exposure` switch |
| `firewall/nftables.conf.template` | Host firewall for a plain Linux web host |
| `firewall/proxmox-vm.fw.template` | The same rules as a Proxmox VE VM firewall file |
| `publish/push.sh` | Runs on the trusted LAN box: copies a folder into the web host with rsync over SSH |
| `publish/authorized_keys.example` | The forced-command key line on the web host: the key can only write into `/srv/site` |
| `health/check.sh` | Checks the site answers, the TLS certificate isn't near expiry and published files are fresh |

## The rules core keeps

- The web host makes **no** connections into the LAN. Its firewall drops them (`<lan-cidr>`), except replies.
- Only the publisher can log in, from one LAN address, with a key that can only run `rrsync` into `/srv/site`.
- `exposure: lan-only` accepts 443 from `<lan-cidr>` only. `exposure: public-behind-cloudflare` accepts 443 from
  Cloudflare's address ranges only (https://www.cloudflare.com/ips/), so nobody can bypass Cloudflare.
