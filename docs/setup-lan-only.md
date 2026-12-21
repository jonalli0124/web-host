# Setup: LAN only

For a web host that only your home network can reach. No domain, no router changes. This suits a home display, a
family page or a Paperboy frame you look at from home.

1. **Make the box.** A small VM, container or single-board computer running Debian (or similar), with a fixed LAN
   address `<web-host-ip>` (a DHCP reservation on your router is easiest).
2. **Install Caddy** from its official package repository (caddyserver.com/docs/install), plus `nftables` and
   `rsync` (skip `rsync` if you use the rsync-free `put-only.sh` option below).
3. **Site folder.** `sudo useradd -m deploy && sudo mkdir -p /srv/site && sudo chown deploy: /srv/site`.
4. **Caddy.** Copy `core/Caddyfile.template` to `/etc/caddy/Caddyfile`; set `<site>` to the box's LAN name or
   address; keep `tls internal`. `sudo systemctl reload caddy`. Visit `https://<site>` once from each device and
   trust Caddy's local CA (or accept the warning once).
5. **Firewall.** Copy `core/firewall/nftables.conf.template` (or the Proxmox one), fill in `<lan-cidr>`,
   `<publisher-ip>` and `<admin-ip>`, keep the **lan-only** 443 line, check with `sudo nft -c -f`, then enable it.
6. **Publisher key.** On the LAN box that will publish: `ssh-keygen -t ed25519 -f ~/.ssh/web_host_deploy -N ""`.
   Put its public key in `/home/deploy/.ssh/authorized_keys` on the web host using one of the two lines in
   `core/publish/authorized_keys.example`:
   - **Folder sync (`rrsync`):** uses `/usr/bin/rrsync /srv/site`.
   - **Single-file without rsync (`put-only.sh`):** install `core/publish/put-only.sh` at `/usr/local/bin/put-only.sh`
     (mode `0755`; requires Linux GNU coreutils or BusyBox `head -c`, `mv -T` and `ln -T`), create
     `/etc/web-host/put-<key>.names` with one allowed relative path per line (create any subfolders under `/srv/site`
     on the host beforehand), and optionally pass a per-key byte cap as the third argument (default `10485760` =
     10 MiB). A line `@archive-edition` also allows the add-only names `archive/<id>.png` and
     `archive/<id>-small.jpg` (`<id>` is `YYYY-MM-DD-HHMM-<slot>` in UTC, `<slot>` is `am`, `pm` or `h00`..`h22` in even
     hours): an existing name is never replaced, and a retry with the same bytes succeeds. After an abrupt power loss or `SIGKILL`, remove any stale `0600` temp files with
     `find /srv/site -name '.put-only.*' -mmin +60 -delete`.
7. **Publish.** On the LAN box: `WEB_HOST=deploy@<web-host-ip> sh core/publish/push.sh <folder>` (for `rrsync`) or
   `WEB_HOST=deploy@<web-host-ip> sh core/publish/push.sh put <local-file> <remote-name>` (for `put-only.sh`).
   Schedule it with cron or a systemd timer.
8. **Modules.** Add the ones you want (`modules/*/README.md`); paste each `Caddyfile.snippet` into the site block
   and reload Caddy.
9. **Check.** `sh core/health/check.sh https://<site> "" 150 0` from the LAN. The last `0` skips the certificate-expiry check: with `tls internal`, certificates last about 12 hours and Caddy renews them itself, so the default 14-day check would always fail.

Undo: stop and disable Caddy, delete `/srv/site` and the `deploy` user, remove the key line.
