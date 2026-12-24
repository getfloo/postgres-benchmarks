# What did a one-minute cron job cost on Postgres?

An internal app built with an agent polled its database once a minute. floo reported that the monthly database bill for that workload went from **about $60 on Neon to about $6 on floo Postgres**. That is about $54 a month, or 90%. The numbers come from the [launch article](https://getfloo.com/blog/introducing-floo-postgres). The public evidence for them is the author's account. Invoice line items, the billing periods, plan settings, and query logs for the customer app are unavailable here.

This repository contains the [reported cost inputs](data/reported-costs.csv), [18 measured connection timings](data/connection-probes.csv), and a [one-minute replay](replay.py) for collecting a matched comparison on two dedicated databases. The connection timings came from a separate engineering experiment. They cannot establish the cause or size of the monthly saving.

## What we measured

On December 4, 2026 (UTC), we timed DNS resolution, opening a fresh connection, and fetching the first row from `SELECT 1`. The three warm connections per endpoint had medians of **227.4 ms on Neon and 231.1 ms on floo**. With just three observations each, that difference does not establish a speed advantage. The other four groups used different idle or connection conditions. For example, one used seven idle minutes on Neon and another used thirteen on floo.

![Connect and first-query latency for all 18 observations. Each dot is one fresh connection. Short black lines mark medians.](data/connection-latency.png)

Run `python3 report.py` to regenerate the cost arithmetic and the full table from the CSVs. [Methodology and field definitions](METHODOLOGY.md) describe the differences between the experiments.

## Run the one-minute comparison

Create two disposable, empty databases, one on each provider. Use the same region where available, client host, Postgres version, and equivalent endpoint types. Record the settings for each provider before the first tick. Use the same machine for both connections. Each tick opens a connection, checks an indexed queue for pending jobs and closes the connection. The fixture contains 10,000 completed jobs. The expected result is zero rows.

With Python 3.10+, libpq's `psql`, and both connection strings exported as `NEON_DATABASE_URL` and `FLOO_DATABASE_URL`, run:

```sh
python3 -m venv .venv
. .venv/bin/activate
python -m pip install -r requirements.txt

PGDATABASE="$NEON_DATABASE_URL" psql -X -v ON_ERROR_STOP=1 -f setup.sql
PGDATABASE="$FLOO_DATABASE_URL" psql -X -v ON_ERROR_STOP=1 -f setup.sql

python replay.py --ticks 60 --output runs/one-hour.csv
python report.py runs/one-hour.csv
```

Each provider receives its first poll immediately and its 60th at minute 59. A full day uses `--ticks 1440`. The setup statements create a table in each database. Subsequent polls are read-only. Use write-capable setup credentials and read-only replay credentials if available. The runner writes each pair of results immediately and refuses to overwrite an output file. Stop it with Ctrl-C. Delete the disposable databases through their providers when you finish to end any continuing charges.

For a cost comparison, collect time-aligned billing exports as well as the replay CSV. Follow [the billing procedure](METHODOLOGY.md#billing-procedure) before extrapolating from a short run. No hosted results from this replay are included in this release.

## Recover one deleted order

[Run the local selective recovery example](examples/selective-order-recovery/). Restore one order after a required field changes, reject an occupied ID with a different delivery choice, test an older app writer and move the result to an empty database.
