#!/usr/bin/env bash
# Runs on the AWS server. move.sh sends it there.
set -euo pipefail
action=$1 bucket=$2 db_host=$3 secret=$4
export AWS_DEFAULT_REGION=us-east-1
umask 077
mkdir -p /opt/booking
cd /opt/booking

# Every tool gets the database settings from this private file.
settings() {
  curl -fsS -o rds.pem https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem
  chmod 644 rds.pem
  {
    aws secretsmanager get-secret-value --secret-id "$secret" --query SecretString --output text |
      python3 -c 'import json, sys; print("PGPASSWORD=" + json.load(sys.stdin)["password"])'
    echo "PGHOST=$db_host"
    echo "PGDATABASE=booking"
    echo "PGUSER=booking"
    echo "PGSSLMODE=verify-full"
    echo "PGSSLROOTCERT=/rds.pem"
  } > db.env
}

pg() {
  docker run --rm -i --env-file db.env -v "$PWD/rds.pem:/rds.pem:ro" postgres:17-alpine "$@"
}

fingerprint() {
  pg psql -qAt -v ON_ERROR_STOP=1 <<'SQL'
SET timezone = 'UTC';
SELECT 'bookings: ' || count(*) || '  sales: ' || coalesce(sum(price), 0) || '  code: ' ||
       md5(coalesce(string_agg(b::text, '|' ORDER BY id), ''))
FROM bookings b;
SQL
}

start_app() {
  docker rm -f booking > /dev/null 2>&1 || true
  docker run -d --name booking --restart unless-stopped --read-only --tmpfs /tmp --cap-drop ALL \
    --env-file db.env -v "$PWD/rds.pem:/rds.pem:ro" -p 127.0.0.1:8000:8000 \
    -e DATABASE_URL= -e LOCATION=AWS -e READ_ONLY="$1" booking-app > /dev/null
  for _ in $(seq 1 30); do
    curl -fsS http://127.0.0.1:8000/health > /dev/null 2>&1 && return
    sleep 1
  done
  echo "The app did not start:"
  docker logs --tail 20 booking
  exit 1
}

case "$action" in
  load) # copy the data in, start read-only
    cloud-init status --wait > /dev/null 2>&1 || true
    settings
    aws s3 cp --only-show-errors "s3://$bucket/app.tar.gz" .
    aws s3 cp --only-show-errors "s3://$bucket/bookings.dump" .
    tar -xzf app.tar.gz
    chmod -R a+rX app
    docker build -q -t booking-app app > /dev/null
    docker rm -f booking > /dev/null 2>&1 || true
    pg pg_restore -d booking --clean --if-exists --no-owner --single-transaction < bookings.dump
    start_app true
    fingerprint
    ;;
  open) settings; start_app false; echo "open" ;;
  check) settings; fingerprint ;;
  stop) docker ps -aq --filter 'name=^booking$' | xargs -r docker rm -f > /dev/null; echo "stopped" ;;
esac
