#!/usr/bin/env bash
# Puts a backup back into the live database. It replaces what is there now.
set -euo pipefail
cd "$(dirname "$0")/.."
file="${1:?Usage: scripts/restore.sh backups/FILE.dump}"
docker compose exec -T db pg_restore -U booking -d booking --clean --if-exists \
  --no-owner --single-transaction < "$file"
echo "Restored from $file"
scripts/fingerprint.sh
