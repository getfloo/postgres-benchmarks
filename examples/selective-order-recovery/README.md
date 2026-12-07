# Recover one deleted order without rolling back newer orders

This no-cloud replay starts a temporary local PostgreSQL server with two databases. It uses a logical dump taken before deletion as the recovery point. All orders are synthetic. [Backend checklist for an app built with AI](https://getfloo.com/blog/backend-checklist-before-you-share-an-ai-built-app)

## Run locally

Install Bash and the PostgreSQL server and client tools for the same major version. Put that installation's `pg_config` on your path. Run as a regular user. PostgreSQL 17.10 was used for the local check.

```sh
git clone https://github.com/getfloo/postgres-benchmarks.git
cd postgres-benchmarks
bash examples/selective-order-recovery/replay.sh
```

The script uses a private Unix socket and removes its temporary cluster on exit. It requires no database URL or cloud credentials.

## What the test checks

1. Save the original database with orders 101 and 102. Delete 101, mark 102 shipped, and create 103.
2. Restore the saved dump into a separate database. Check that it contains the original 101 and predates 103. Export only 101.
3. Run [recover.sql](recover.sql) against the original. It stages one row, inserts only a missing ID, and verifies the stored values before commit. Repeating the transaction with identical input leaves the same three rows.
4. Drop the recovery copy. Read the original again and compare its complete contents with [the expected rows](expected.txt).

Expected output:

```text
101|Desk lamp|3200|paid
102|Notebook|800|shipped
103|Book stand|2100|paid
PASS: recovered 101, kept the update to 102 and the newer order 103.
PASS: retry preserved all rows; removing the recovery copy left the original readable.
```

**Prompt for a coding agent:** Run the local replay. Explain which command targets the recovery copy, which transaction writes to the original, and which assertion catches a rollback of the newer order.

## Hosted run (unverified)

The local dump represents a known recovery point. A future hosted test would need to verify the provider's available restore window, restore the synthetic database into a new copy at a timestamp before the deletion, and confirm both database identities before transferring the one row. Repeat the source and cleanup checks above and record restore time and billed usage separately. This example includes no hosted measurements. [floo restore into a new database](https://getfloo.com/docs/guides/backups#restore-into-a-new-database)

The MIT [license](LICENSE) in this directory covers this example.
