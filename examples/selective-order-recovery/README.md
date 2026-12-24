# Recover one deleted order without rolling back newer orders

Order 101 was deleted. Since the backup, order 102 shipped, order 103 arrived and a release added a required delivery field. Restore the missing order into the new schema, keep the later writes and test an app rollback. All data is synthetic.

## Run locally

Install Bash and the PostgreSQL server and client tools for the same major version. Put that installation's `pg_config` on your path. Run as a regular user. PostgreSQL 17.10 was used for the local check.

```sh
git clone https://github.com/getfloo/postgres-benchmarks.git
cd postgres-benchmarks
bash examples/selective-order-recovery/replay.sh
```

The script uses a private Unix socket and removes its temporary cluster on exit. It requires no database URL or cloud credentials.

## Can I copy back one order after a schema change?

Restore the dump into a separate database. The [replay](replay.sh) exports only order 101. It stages that row on the current schema using [recover.sql](recover.sql). The original store only offered pickup, so a [default](https://www.postgresql.org/docs/17/ddl-default.html) of `pickup` preserves what an old order meant. If the old value is unknown, stop for review before copying anything.

An existing 101 marked `ship` matches all four archived fields but conflicts on delivery. The transaction rejects it. After removing only the synthetic conflict, the test recovers the missing row twice and checks the same three orders after deleting the recovery copy.

## Can I roll back the app without reverting the database?

[The writer test](writers.sql) submits order 104 through the new column list and 105 through the old one. Dropping the default too early makes the old writer fail on delivery with SQLSTATE `23502`. The test rolls that DDL back. Keep compatibility until no older client, queued job or rollback build can omit the field.

## Can I move the data to an empty database?

A second [logical dump](https://www.postgresql.org/docs/17/app-pgdump.html) takes the upgraded schema to an empty database on the same server. The test compares all five rows, writes 106 at the destination and checks it never appeared in the original. It omits grants and owners. Check target privileges, extensions and application connectivity separately before moving a real workload.

Look for these lines:

```text
PASS: conflicting delivery for 101 stopped the recovery.
PASS: recovered 101, kept the update to 102 and the newer order 103.
PASS: old and new writers coexist. Removing the default too early rejected the rollback writer.
PASS: five rows restored. Order 106 used the pickup default and exists only at the destination.
```

## What still needs a hosted test?

For [Floo Postgres](https://getfloo.com/docs/guides/backups#restore-into-a-new-database), check that the requested timestamp is available and restore to a separate database. Confirm both identities before [copying one order](https://getfloo.com/docs/guides/recover-one-postgres-order). This local replay tests neither hosted point-in-time recovery nor its duration or cost.

**Agent prompt** · Run the replay. Explain why a matching order ID and amount cannot establish that the delivery choice is safe to restore. Show which check would fail if the old client stopped working.

The MIT [license](LICENSE) in this directory covers this example.
