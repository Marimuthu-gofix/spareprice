# Spareprice on a Hostinger VPS

Everything runs on the VPS: the dashboard, the Monday and Thursday 07:00
scrape, the price database and a daily backup. GitHub is not used for
scraping.

| Piece | On the VPS |
|---|---|
| Dashboard | nginx on port 80 (sign-in required) in front of gunicorn on 127.0.0.1:8000 |
| Scheduled scrape | `spareprice-scrape.timer`: Monday and Thursday, 07:00 India time |
| Database | `/var/lib/spareprice/price_history.sqlite3` |
| Backups | `/var/lib/spareprice/backups/`, every day at 03:00, kept 14 days |
| Code | `/opt/spareprice` |
| Settings | `/etc/spareprice/spareprice.env` |

## Install (first time)

1. hPanel > VPS: use Ubuntu 22.04 or 24.04 and note the IP address and the
   root password (or add your SSH key under Settings > SSH keys).
2. On the PC, in `D:\spareprice`, run (it asks for the root password):

   ```powershell
   powershell -ExecutionPolicy Bypass -File deploy\vps\upload.ps1 -Server YOUR_VPS_IP -WithDatabase
   ```

   `-WithDatabase` sends this PC's price history so nothing is lost.
3. Create a sign-in. Either: in the control panel (Cockpit, `https://YOUR_VPS_IP:9090`)
   open Accounts, create an account and add it to the `dashboard` group (it then signs
   in to the dashboard with the same password); or on the VPS run `spareprice-set-login`
   for a dashboard-only sign-in.

4. Open `http://YOUR_VPS_IP/` and sign in.

## Update the code later

Run the same `upload.ps1` command without `-WithDatabase`. The server keeps
its database and settings and restarts the dashboard.

## Everyday commands (on the VPS, as root)

| Task | Command |
|---|---|
| Scrape now | `systemctl start spareprice-scrape --no-block` |
| Watch the scrape | `journalctl -u spareprice-scrape -f` |
| Next scheduled runs | `systemctl list-timers 'spareprice-*'` |
| Dashboard log | `journalctl -u spareprice-dashboard -n 50` |
| Restart the dashboard | `systemctl restart spareprice-dashboard` |
| Add or change a sign-in | Control panel > Accounts (group `dashboard`), or `spareprice-set-login` |
| Back up now | `sudo -u spareprice spareprice-backup` |
| HTTPS for a domain | `spareprice-https scrape.gofix.info` (after its A record points to the VPS) |

Only one scrape runs at a time: if the dashboard's button is pressed during
the scheduled scrape, the page says so. Cashify is read through its public
pages only (`CASHIFY_USE_API=0`).

## Domain

To use `scrape.gofix.info` for the VPS: in hPanel > Domains > gofix.info >
DNS, add an A record `scrape` -> the VPS IP. When it resolves, run
`spareprice-https scrape.gofix.info` on the VPS.
