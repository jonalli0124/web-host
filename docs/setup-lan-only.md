# Setup: LAN only

For a web host that only your home network can reach. No domain, no router changes. This suits a home display, a
family page or a Paperboy frame you look at from home.

1. **Make the box.** A small VM, container or single-board computer running Debian (or similar), with a fixed LAN
   address `<web-host-ip>` (a DHCP reservation on your router is easiest).
2. **Install Caddy** from its official package repository (caddyserver.com/docs/install), plus `rsync` and
   `nftables`.
3. **Site folder.** `sudo useradd -m deploy && sudo mkdir -p /srv/site && sudo chown deploy: /srv/site`.
4. **Caddy.** Copy `core/Caddyfile.template` to `/etc/caddy/Caddyfile`; set `<site>` to the box's LAN name or
   address; keep `tls internal`. `sudo systemctl reload caddy`. Visit `https://<site>` once from each device and
   trust Caddy's local CA (or accept the warning once).
5. **Firewall.** Copy `core/firewall/nftables.conf.template` (or the Proxmox one), fill in `<lan-cidr>`,
   `<publisher-ip>` and `<admin-ip>`, keep the **lan-only** 443 line, check with `sudo nft -c -f`, then enable it.
6. **Publisher key.** On the LAN box that will publish: `ssh-keygen -t ed25519 -f ~/.ssh/web_host_deploy -N ""`.
   Put its public key in `/home/deploy/.ssh/authorized_keys` on the web host using the line in
   `core/publish/authorized_keys.example`.
7. **Publish.** On the LAN box: `WEB_HOST=deploy@<web-host-ip> sh core/publish/push.sh <folder>`. Schedule it with
   cron or a systemd timer.
8. **Modules.** Add the ones you want (`modules/*/README.md`); paste each `Caddyfile.snippet` into the site block
   and reload Caddy.
9. **Check.** `sh core/health/check.sh https://<site> "" 150 0` from the LAN. The last `0` skips the certificate-expiry check: with `tls internal`, certificates last about 12 hours and Caddy renews them itself, so the default 14-day check would always fail.

Undo: stop and disable Caddy, delete `/srv/site` and the `deploy` user, remove the key line.
