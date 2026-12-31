#!/usr/bin/env bash
# Prints the totals and one short code for all bookings. Same data = same code.
set -euo pipefail
cd "$(dirname "$0")/.."
docker compose exec -T db psql -U booking -d "${1:-booking}" -qAt -v ON_ERROR_STOP=1 <<'SQL'
SET timezone = 'UTC';
SELECT 'bookings: ' || count(*) || '  sales: ' || coalesce(sum(price), 0) || '  code: ' ||
       md5(coalesce(string_agg(b::text, '|' ORDER BY id), ''))
FROM bookings b;
SQL
