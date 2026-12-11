#!/usr/bin/env bash
# Spareprice on a Hostinger VPS (Ubuntu 22.04 or 24.04): the dashboard, the
# Monday and Thursday scrape, and the price database, all on this server.
#
# upload.ps1 on the PC copies the project here and runs this script as root.
# Run it again after every upload: it updates the code and keeps the database.
#
#   bash /root/spareprice-upload/deploy/vps/install.sh
set -euo pipefail

APP_DIR=/opt/spareprice
DATA_DIR=/var/lib/spareprice
CONF_DIR=/etc/spareprice
APP_USER=spareprice
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC_DIR="$(cd "$HERE/../.." && pwd)"

say() { printf '\n== %s\n' "$*"; }

[ "$(id -u)" = 0 ] || { echo "Run this as root: sudo bash $0"; exit 1; }
. /etc/os-release
case "$ID" in ubuntu|debian) ;; *) echo "This script needs Ubuntu or Debian (found: $PRETTY_NAME)"; exit 1 ;; esac
[ -f "$SRC_DIR/spareprice.py" ] && [ -f "$SRC_DIR/dashboard.py" ] || { echo "Project files not found next to deploy/vps in $SRC_DIR"; exit 1; }
HAVE_SYSTEMD=0
[ -d /run/systemd/system ] && HAVE_SYSTEMD=1

say "System packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q python3 python3-venv python3-pip nginx sqlite3 openssl rsync util-linux
# Control panel (Cockpit) on https://SERVER:9090. No network manager: it could
# take over the VPS network settings.
apt-get install -y -q --no-install-recommends cockpit-ws cockpit-system cockpit-bridge
if [ "$HAVE_SYSTEMD" = 1 ]; then timedatectl set-timezone Asia/Kolkata || true; fi

say "User and folders"
id -u "$APP_USER" >/dev/null 2>&1 || useradd --system --create-home --home-dir "/home/$APP_USER" --shell /usr/sbin/nologin "$APP_USER"
mkdir -p "$APP_DIR" "$DATA_DIR/backups" "$CONF_DIR"

say "Code -> $APP_DIR"
rsync -a --delete \
  --exclude '.venv/' --exclude 'browsers/' --exclude '__pycache__/' \
  --exclude 'price_history.sqlite3' --exclude '*.sqlite3' --exclude '.env' \
  "$SRC_DIR/" "$APP_DIR/"
# The scraper's config.json and older commands use ./price_history.sqlite3:
# point that name at the one real database.
ln -sfn "$DATA_DIR/price_history.sqlite3" "$APP_DIR/price_history.sqlite3"

say "Database -> $DATA_DIR"
if [ -f "$DATA_DIR/price_history.sqlite3" ]; then
  echo "Keeping the database already on this server ($(du -h "$DATA_DIR/price_history.sqlite3" | cut -f1))."
elif [ -f "$SRC_DIR/price_history.sqlite3" ]; then
  cp "$SRC_DIR/price_history.sqlite3" "$DATA_DIR/price_history.sqlite3"
  echo "Copied the uploaded database ($(du -h "$DATA_DIR/price_history.sqlite3" | cut -f1))."
else
  echo "No database yet: the first scrape creates it."
fi

say "Settings -> $CONF_DIR/spareprice.env"
MEM_MB=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
PARALLEL=2
[ "$MEM_MB" -ge 7000 ] && PARALLEL=4
if [ ! -f "$CONF_DIR/spareprice.env" ]; then
  cat > "$CONF_DIR/spareprice.env" <<EOF
# Spareprice settings. Edit, then: systemctl restart spareprice-dashboard
DB_PATH=$DATA_DIR/price_history.sqlite3
# How many brand sites are scraped at once (each opens Chromium).
SCRAPE_PARALLEL=$PARALLEL
# Scrapes started from the dashboard may run this long (seconds).
SCRAPE_TIMEOUT_SECONDS=21600
# One scrape at a time: the scheduled one and the dashboard's buttons share it.
SCRAPE_LOCK_FILE=$DATA_DIR/scrape.lock
# Read Cashify through its public pages only (its robots.txt disallows /api/).
CASHIFY_USE_API=0
# No remote store: everything stays in DB_PATH on this server.
PRICE_API_URL=
PRICE_API_KEY=
PLAYWRIGHT_BROWSERS_PATH=$APP_DIR/browsers
PYTHONUNBUFFERED=1
EOF
  echo "Written (memory ${MEM_MB} MB, so SCRAPE_PARALLEL=$PARALLEL)."
else
  echo "Keeping the existing settings file."
fi
chmod 640 "$CONF_DIR/spareprice.env"

say "Python packages"
[ -x "$APP_DIR/.venv/bin/python" ] || python3 -m venv "$APP_DIR/.venv"
"$APP_DIR/.venv/bin/pip" install -q --upgrade pip
"$APP_DIR/.venv/bin/pip" install -q -r "$APP_DIR/requirements.txt"

say "Chromium for the scraper"
PLAYWRIGHT_BROWSERS_PATH="$APP_DIR/browsers" "$APP_DIR/.venv/bin/python" -m playwright install --with-deps chromium

chown -R "$APP_USER:$APP_USER" "$APP_DIR" "$DATA_DIR"
chown root:"$APP_USER" "$CONF_DIR/spareprice.env"
chown -h "$APP_USER:$APP_USER" "$APP_DIR/price_history.sqlite3"

say "Helper commands"
install -m 755 "$HERE/backup.sh" /usr/local/bin/spareprice-backup
install -m 755 "$HERE/spareprice-set-login" /usr/local/bin/spareprice-set-login
install -m 755 "$HERE/spareprice-https" /usr/local/bin/spareprice-https
install -m 755 "$HERE/spareprice-sync-logins" /usr/local/bin/spareprice-sync-logins

say "Web server (nginx, sign-in required)"
# Sign-ins: server accounts in the "dashboard" group (managed in the control
# panel) plus dashboard-only ones from spareprice-set-login. Empty at first.
getent group dashboard >/dev/null || groupadd --system dashboard
/usr/local/bin/spareprice-sync-logins
install -m 644 "$HERE/nginx-spareprice.conf" /etc/nginx/sites-available/spareprice
ln -sfn /etc/nginx/sites-available/spareprice /etc/nginx/sites-enabled/spareprice
rm -f /etc/nginx/sites-enabled/default
nginx -t

if [ "$HAVE_SYSTEMD" = 1 ]; then
  say "Services and the Monday/Thursday 07:00 scrape"
  for unit in spareprice-dashboard.service spareprice-scrape.service spareprice-scrape.timer spareprice-backup.service spareprice-backup.timer spareprice-logins.service spareprice-logins.path; do
    install -m 644 "$HERE/$unit" "/etc/systemd/system/$unit"
  done
  systemctl daemon-reload
  systemctl enable --now spareprice-dashboard.service spareprice-scrape.timer spareprice-backup.timer spareprice-logins.path
  systemctl enable --now cockpit.socket
  systemctl restart spareprice-dashboard.service
  systemctl reload nginx || systemctl restart nginx
  sleep 3
  systemctl --no-pager --lines=0 status spareprice-dashboard.service || true
  systemctl --no-pager list-timers 'spareprice-*' || true
else
  echo "No systemd here (a test container?): services were not installed."
fi

IP=$(curl -s -m 5 https://api.ipify.org || hostname -I | awk '{print $1}')
say "Done"
if [ ! -s "$CONF_DIR/htpasswd" ]; then
  echo "Next: create a sign-in: control panel > Accounts > add the account to the 'dashboard' group,"
  echo "      or run:  spareprice-set-login"
fi
echo "Dashboard:            http://$IP/"
echo "Control panel:        https://$IP:9090/  (server accounts; root cannot sign in)"
echo "Scrape now:           systemctl start spareprice-scrape --no-block"
echo "Watch a scrape:       journalctl -u spareprice-scrape -f"
echo "Next scheduled runs:  systemctl list-timers 'spareprice-*'"
echo "HTTPS for a domain:   spareprice-https scrape.gofix.info   (after its DNS points to $IP)"
