#!/usr/bin/env bash
# Saves a backup, restores it into a test database, and checks they match.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p backups
file="backups/bookings-$(date +%Y%m%d-%H%M%S).dump"
run() { docker compose exec -T db "$@"; }

live=$(scripts/fingerprint.sh)
run pg_dump -U booking -d booking -Fc --no-owner > "$file"

run dropdb -U booking --if-exists restore_test 2>/dev/null
run createdb -U booking restore_test
trap 'run dropdb -U booking --if-exists restore_test' EXIT
run pg_restore -U booking -d restore_test --no-owner --exit-on-error < "$file"
copy=$(scripts/fingerprint.sh restore_test)

echo "live:   $live"
echo "backup: $copy"
if [ "$live" = "$copy" ]; then
  echo "MATCH: $file is good"
else
  echo "DIFFERENT: do not trust $file"
  exit 1
fi
