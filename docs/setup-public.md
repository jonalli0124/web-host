# Setup: public, behind Cloudflare

For a site anyone can open, without a VPN, while your home address stays hidden and nothing but Cloudflare can
reach the web host. Do the LAN-only setup first, then these steps.

1. **Isolate the web host.** Give it its own VM or container. Its firewall must drop everything toward
   `<lan-cidr>` (both templates do), so a compromised site can't reach your home network.
2. **A name.** In Cloudflare (free plan is enough), add an A record `<site>` pointing at your public IP, **proxied**
   (orange cloud). If your public IP changes, keep the record current with dynamic DNS (many routers can update
   Cloudflare directly; otherwise a small DDNS client with a token scoped to that one DNS zone).
3. **Origin certificate.** Cloudflare > SSL/TLS > Origin Server > Create certificate for `<site>`. Save it on the
   web host as `/etc/caddy/origin.pem` and `/etc/caddy/origin.key` (key readable by Caddy only). In the
   Caddyfile, use the `tls /etc/caddy/origin.pem /etc/caddy/origin.key` line instead of `tls internal`. Set
   Cloudflare's SSL mode to **Full (strict)**.
4. **Port forward 443 only.** On your router, forward TCP 443 from the internet to `<web-host-ip>:443`. Nothing
   else: no 80, no 22.
5. **Firewall to Cloudflare only.** Fill the Cloudflare ranges into the firewall template
   (https://www.cloudflare.com/ips/) and switch to the **public-behind-cloudflare** 443 lines. Anyone who finds your
   IP and skips Cloudflare gets no answer.
6. **Check from outside.** From a phone off Wi-Fi, open `https://<site>`. Then run
   `sh core/health/check.sh https://<site>`.
7. **Keep it tidy.** Refresh the Cloudflare ranges now and then; renew the origin certificate before it expires
   (they last up to 15 years, so pick a date and note it); never publish anything personal.

Undo: remove the port forward first, then the DNS record, then follow the LAN-only undo.
