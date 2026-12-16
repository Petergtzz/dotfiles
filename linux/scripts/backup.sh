#!/usr/bin/env bash
# /usr/local/sbin/backup.sh - Postgres dump -> local + Backblaze B2
# Run by root cron. B2 credentials: /root/.config/rclone/rclone.conf (remote "b2").
set -euo pipefail
umask 077

CONTAINER=""                           # change 
DB=""                                  # change (app database, not always "postgres")
APP=""                                 # change
BACKUP_DIR="/var/backups/postgres"
KEEP_DAYS=7
REMOTE="b2:pgutierrez/$APP/$DB"
HC_URL=""                              # optional healthchecks.io ping URL

: "${CONTAINER:?set CONTAINER}" "${APP:?set APP}" "${DB:?set DB}"

FILE="$BACKUP_DIR/$APP-$DB-$(date +%Y%m%d-%H%M%S).dmp"
[[ -n "$HC_URL" ]] && curl -fsS -m 10 "$HC_URL/start" >/dev/null || true
trap '[[ -n "$HC_URL" ]] && curl -fsS -m 10 "$HC_URL/fail" >/dev/null' ERR
mkdir -p "$BACKUP_DIR"

echo "[$(date)] dumping $DB -> $FILE"
docker exec "$CONTAINER" pg_dump -U postgres --format=custom --no-acl --no-owner "$DB" > "$FILE.tmp"
[[ -s "$FILE.tmp" ]] || { echo "FAIL: dump is empty"; rm -f "$FILE.tmp"; [[ -n "$HC_URL" ]] && curl -fsS -m 10 "$HC_URL/fail" >/dev/null || true; exit 1; }
mv "$FILE.tmp" "$FILE"

echo "[$(date)] uploading to $REMOTE"
rclone copyto --no-check-dest "$FILE" "$REMOTE/$(basename "$FILE")"

find "$BACKUP_DIR" -name '*.dmp' -mtime +"$KEEP_DAYS" -delete
find "$BACKUP_DIR" -name '*.tmp' -mmin +60 -delete
if [[ -n "$HC_URL" ]]; then curl -fsS -m 10 "$HC_URL" >/dev/null || true; fi
echo "[$(date)] done ($(du -h "$FILE" | cut -f1))"
