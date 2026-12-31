# AWS Migration Lab

A personal project. I moved a small travel booking system from my own server to AWS, and proved that every booking arrived. All travelers and bookings are made up.

![The old system closed and the AWS system open, with the same bookings](docs/old-and-aws.png)

## Result

| | |
|---|---|
| Bookings moved | 502 of 502, with matching fingerprints |
| Time closed to new bookings | 23 seconds, after one practice move |
| Way back | Refused when it would lose a new booking |
| AWS after the test | Deleted, to stop the cost |

I added the web page after that first move. Then I built AWS again from the same code and moved 503 bookings for the picture above.

## How it works

```text
My Ubuntu server                       AWS
+--------------------+                 +-----------------------------+
| App in Docker      |  backup file    | EC2: app in Docker          |
| PostgreSQL         | --- S3 -------> |   |                         |
+--------------------+                 |   v                         |
                                       | RDS: PostgreSQL, private    |
                                       +-----------------------------+
```

`scripts/move.sh` has three modes:

| Command | What it does |
|---|---|
| `practice` | Copies the data to AWS while the old system stays open |
| `final` | Closes the old system to new bookings, copies again, compares, then opens AWS |
| `back` | Returns to the old system, only if AWS has no new bookings |

If the final move fails, the script stops the AWS app and opens the old system again. If it cannot stop the AWS app, it keeps the old system closed, so both are never open together.

![The final move](docs/final-move.png)

## Why I compare fingerprints

Totals can hide mistakes. I added one cent to one booking and took one cent from another. The count and the total sales stayed the same, but the fingerprint changed.

The fingerprint is one MD5 code made from every booking, in order. It finds accidents. It is not protection against an attacker.

## Going back safely

After the move I made a new booking in AWS, then tried to go back. The script refused, because the old system did not have that booking.

![The way back was refused](docs/way-back-refused.png)

## Security

- The server accepts no connections from the internet and has no SSH key. I reach it through AWS Session Manager.
- Only the server can reach the database, over an encrypted and verified connection.
- AWS creates the database password and keeps it in Secrets Manager. It is not in the code.
- The app runs as a normal user, not root.
- I sign in with short-lived credentials, so there are no saved AWS keys.

## Run it

You need Docker, Terraform and the AWS CLI with its Session Manager plugin.

**The AWS part costs money**, about 4 US cents an hour when I checked in December 2026. Delete it when you finish.

```bash
echo "DB_PASSWORD=$(openssl rand -hex 24)" > .env
docker compose up -d --build --wait        # old system: http://localhost:8090/app
terraform -chdir=aws init
terraform -chdir=aws test                  # uses a pretend AWS, free
terraform -chdir=aws apply
scripts/move.sh practice
scripts/move.sh final
terraform -chdir=aws destroy
```

## Container image

GitHub Actions builds the app image, tests it, scans it, and publishes that same image. It stops if the scan finds a high or critical problem that has a fix.

```bash
docker pull ghcr.io/tumentafranklin-rgb/aws-migration-lab:latest
```

The first scan found five high-severity problems in pip. The finished app does not need pip, so I removed it from the image.

## Limits

- The move script still builds the image on the AWS server. A real system should run the published image instead.
- This is a small lab with about 500 bookings. A large database would need a longer closed time, or live replication.
- The app uses the main database user. A real system should have its own user with fewer rights.
- There is one server and one database, so there is no automatic failover.
- The old system runs in containers on Linux. I did not move Windows servers.
