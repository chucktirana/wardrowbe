#!/bin/sh
# Nightly local backup of Wardrowbe: database dump, the photo store, and .env.
# Writes to ~/Backups/wardrowbe (override with WARDROWBE_BACKUP_DIR). Keeps 14 database dumps and 3 photo archives.
# Restore notes are in the README.txt this script leaves in the backup folder.
set -eu
PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
here="$(cd "$(dirname "$0")" && pwd)"
dest="${WARDROWBE_BACKUP_DIR:-$HOME/Backups/wardrowbe}"
stamp="$(date +%Y-%m-%dT%H%M)"
umask 077
mkdir -p "$dest"
cd "$here"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*"; }

if ! docker info >/dev/null 2>&1; then
  log "FAILED: Docker is not running"; exit 1
fi

db="$dest/db-$stamp.sql.gz"
docker compose exec -T postgres sh -c 'pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB"' | gzip > "$db.part"
gzip -t "$db.part"
[ "$(gzip -dc "$db.part" | grep -c '^CREATE TABLE')" -gt 5 ] || { log "FAILED: database dump looks empty"; exit 1; }
mv "$db.part" "$db"

photos="$dest/photos-$stamp.tar"
docker compose exec -T backend tar -cf - -C /data wardrobe > "$photos.part"
tar -tf "$photos.part" >/dev/null
mv "$photos.part" "$photos"

cp -p .env "$dest/env-latest"

# Retention: newest 14 database dumps, newest 3 photo archives.
ls -1t "$dest"/db-*.sql.gz 2>/dev/null | tail -n +15 | while read -r f; do rm -f "$f"; done
ls -1t "$dest"/photos-*.tar 2>/dev/null | tail -n +4 | while read -r f; do rm -f "$f"; done

cat > "$dest/README.txt" <<'TXT'
Wardrowbe backups (made by ~/src/wardrowbe/backup-local.sh)

db-*.sql.gz     database dump         restore: gzip -dc db-X.sql.gz | docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" "$POSTGRES_DB"'
                                      (into an empty database: stop backend and workers first)
photos-*.tar    the photo store       restore: docker compose exec -T backend tar -xf - -C /data < photos-X.tar
env-latest      copy of .env          holds the secrets; copy back to ~/src/wardrowbe/.env

These sit on the same disk as the app. They survive a Docker reset, not a dead disk.
TXT
log "ok: $(basename "$db") $(du -h "$db" | cut -f1), $(basename "$photos") $(du -h "$photos" | cut -f1)"
