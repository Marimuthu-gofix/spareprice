#!/usr/bin/env bash
# Copy the price database safely (even during a scrape) and keep 14 days.
set -euo pipefail
DB="${DB_PATH:-/var/lib/spareprice/price_history.sqlite3}"
DIR="$(dirname "$DB")/backups"
mkdir -p "$DIR"
[ -f "$DB" ] || { echo "No database at $DB yet"; exit 0; }
OUT="$DIR/price_history-$(date +%Y-%m-%d).sqlite3"
sqlite3 "$DB" ".backup '$OUT'"
find "$DIR" -name 'price_history-*.sqlite3' -mtime +14 -delete
echo "Backed up to $OUT ($(du -h "$OUT" | cut -f1))"
