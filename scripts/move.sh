#!/usr/bin/env bash
# Moves the booking system to AWS.
#   scripts/move.sh practice   copy the data to AWS; the old system stays open
#   scripts/move.sh final      close the old system, copy, check, then open AWS
#   scripts/move.sh back       return to the old system, if AWS has no new bookings
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-}
case "$mode" in practice | final | back) ;; *) echo "Usage: scripts/move.sh practice|final|back"; exit 1 ;; esac

value() { terraform -chdir=aws output -raw "$1"; }
bucket=$(value bucket)
server=$(value server_id)
db_host=$(value database_host)
secret=$(value secret_arn)

old_is_closed() { grep -q '^READ_ONLY=true' .env; }

set_old_closed() {
  sed -i '/^READ_ONLY=/d' .env
  echo "READ_ONLY=$1" >> .env
  docker compose --progress quiet up -d --wait app
}

# Runs one action on the AWS server and prints its last line.
remote() {
  local run="aws s3 cp --only-show-errors s3://$bucket/server.sh /root/server.sh && bash /root/server.sh $1 $bucket $db_host $secret"
  local id status=Pending
  id=$(aws ssm send-command --instance-ids "$server" --document-name AWS-RunShellScript \
    --parameters "{\"commands\":[\"$run\"],\"executionTimeout\":[\"900\"]}" \
    --query Command.CommandId --output text) || return 1
  for _ in $(seq 1 300); do
    sleep 3
    status=$(aws ssm get-command-invocation --command-id "$id" --instance-id "$server" \
      --query Status --output text 2> /dev/null || echo Pending)
    case "$status" in Pending | InProgress | Delayed) ;; *) break ;; esac
  done
  if [ "$status" != Success ]; then
    echo "AWS step '$1' ended as: $status" >&2
    aws ssm get-command-invocation --command-id "$id" --instance-id "$server" \
      --query '[StandardOutputContent, StandardErrorContent]' --output text >&2 || true
    return 1
  fi
  aws ssm get-command-invocation --command-id "$id" --instance-id "$server" \
    --query StandardOutputContent --output text | sed '/^$/d' | tail -1
}

# A new server needs a few minutes before AWS can reach it.
for _ in $(seq 1 60); do
  ready=$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$server" \
    --query 'InstanceInformationList[0].PingStatus' --output text)
  [ "$ready" = Online ] && break
  echo "Waiting for the AWS server..."
  sleep 5
done
[ "$ready" = Online ] || { echo "STOP: AWS cannot reach the server."; exit 1; }

aws s3 cp --only-show-errors scripts/server.sh "s3://$bucket/server.sh"

if [ "$mode" = back ]; then
  old=$(scripts/fingerprint.sh)
  new=$(remote check)
  echo "old: $old"
  echo "AWS: $new"
  if [ "$old" != "$new" ]; then
    echo "STOP: AWS has different bookings. Going back now would lose them."
    exit 1
  fi
  remote stop > /dev/null
  set_old_closed false
  echo "DONE: the old system is open again. AWS is stopped."
  exit 0
fi

if old_is_closed; then
  echo "STOP: the old system is already closed, so the move was already done."
  exit 1
fi

# If the final move fails, make sure AWS is stopped, then reopen the old system.
finished=no
recover() {
  [ "$finished" = yes ] && return
  echo "The move did not finish."
  if [ "$mode" = final ]; then
    if remote stop > /dev/null; then
      set_old_closed false
      echo "AWS is stopped and the old system is open again."
    else
      echo "I could not stop AWS, so the old system stays closed. Check both by hand."
    fi
  fi
}
trap recover EXIT

if [ "$mode" = final ]; then
  echo "1. Closing the old system to new bookings"
  closed_at=$SECONDS
  set_old_closed true
else
  echo "1. Practice: the old system stays open"
fi

echo "2. Saving and checking a backup"
scripts/backup.sh
dump=$(ls backups/bookings-*.dump | tail -1)
old=$(scripts/fingerprint.sh)

echo "3. Sending the app and the data to AWS"
tar -czf backups/app.tar.gz app
aws s3 cp --only-show-errors backups/app.tar.gz "s3://$bucket/app.tar.gz"
aws s3 cp --only-show-errors "$dump" "s3://$bucket/bookings.dump"

echo "4. Loading it in AWS (the first time takes a few minutes)"
new=$(remote load)
echo "old: $old"
echo "AWS: $new"
if [ "$old" != "$new" ]; then
  echo "DIFFERENT: the data in AWS is not the same."
  exit 1
fi
echo "MATCH: every booking arrived"

if [ "$mode" = final ]; then
  echo "5. Opening AWS to new bookings"
  remote open > /dev/null
  echo "DONE: AWS is live. New bookings were closed for $((SECONDS - closed_at)) seconds."
else
  echo "DONE: practice finished. AWS has a read-only copy."
fi
finished=yes
