# Methodology

## December 4 connection probes

The CSV includes every timing observation in the archived run. Monitoring records that only noted whether a service was awake were excluded. Endpoint names, credentials and infrastructure identifiers are omitted. Dates are UTC, times are client-side milliseconds.

| Field | Definition |
| --- | --- |
| `start_utc` | Start of the case, before any intentional hold. |
| `dns_ms` | Time to resolve the first IPv4 address. |
| `connect_ms` | Client connection setup to that address, including protocol negotiation and authentication. |
| `q1_ms` | Time to execute and fetch the first `SELECT 1` after connect. |
| `total_ms` | Sum of DNS, connect and first query, excluding any intentional idle or hold period. |
| `q2_ms` | Optional second `SELECT 1` on the same connection. |
| `table_ms`, `table_rows` | Optional scan of a separate 10,000-row table using `count(*)` and `sum(length(payload))`. Empty cells mean the operation was omitted. |

The original Python probe used psycopg with its default transaction mode. For the held-connection case it ran a query on one connection, left the transaction open for 60 seconds, then timed a **new** connection. That case differs from an idle pooled connection with no transaction. Three warm pairs were taken within seconds of each other. The 30-second and 13-minute idle cases ran on floo, and the 7-minute idle case ran on Neon. These are the intervals targeted by the experiment. A scheduled idle interval alone does not prove an endpoint suspended. The archive does not establish identical endpoint sizes, network paths, or regional placement. It contains no failed observations. No outliers were removed.

To repeat the warm connection probe, install the replay requirements and export both database URLs. Prime each endpoint with a separate run of `python probe.py neon --samples 1` and `python probe.py floo --samples 1`. Then run both probes from the same client at the same time:

```sh
mkdir -p runs
python probe.py neon --samples 3 > runs/neon-warm.jsonl &
neon_pid=$!
python probe.py floo --samples 3 > runs/floo-warm.jsonl
wait "$neon_pid"
```

Use fresh output filenames for repeat runs. Each observation opens its own IPv4 connection with normal psycopg transaction handling. This probe records two simple queries and reports a connection failure immediately. The historical probe optionally timed a table scan and allowed connection retries; none of the published observations needed a retry.

## One-minute cron replay

The public replay is a synthetic empty-queue workload inspired by the article. The exact customer SQL is unavailable. Both endpoints get the same fixture and SQL, one client per provider, and a new connection per tick. A monotonic clock sets deadlines at multiples of 60 seconds. The clients start concurrently. They use autocommit, fetch the result once, and close the connection after timing. Do not mix direct and pooled connection strings without recording the difference.

Each row records the tick, UTC scheduled start, observed scheduling delay, connection time, query time, and elapsed time to the result. The query time includes the network round trip and fetching the result. An error retains elapsed time and its exception class. The runner never retries a failed tick. Entirely missed intervals are marked; it does not send bursts to catch up. Unexpected rows are a fixture mismatch. The summary prints all three failure counts. Median and nearest-rank p95 use successful observations only; it prints p95 starting at 20 successes. Keep setup traffic outside the measurement window, record the idle period before the first poll, and keep the first observation in the dataset.

To regenerate the historical chart, install `matplotlib==3.10.8` into the environment and run `python plot.py`. The replay and table report do not need matplotlib.

## Billing procedure

1. Use dedicated projects or databases with attributable usage. Record provider, plan, region, Postgres version, endpoint size and autoscaling bounds, suspend timeout, connection mode, storage, client region, and UTC start and end. Record whether other workloads share a plan minimum. Never put connection strings in the report.
2. Initialize the fixtures first. Start both runs with the same declared idle period. Record opening meter readings, run through complete provider billing intervals, then record closing readings after metering settles. Include any billed idle tail after the final poll, and label the covered window. Use the same duration on each provider.
3. For each meter, publish the opening and closing usage, unit, unit rate and billed dollars, with a dated pricing reference or redacted invoice excerpt. Separate compute, storage, transfer, fixed plan charges, credits and discounts. For shared minimums, report allocated app usage separately from the account total and explain the allocation.
4. Compare both database totals over the same window and currency. Percent saved is `100 × (before − after) / before` for a positive baseline. Compare the observed latency distribution and failure counts alongside the cost.
5. Label a monthly projection with its window and assumptions. For a steady workload, scale usage charges by `30 days / observed duration`, then apply the monthly plan rules once. Minimums, included usage, discounts, and tier changes can make the bill nonlinear. A full month of attributable invoices supports a claim about an actual monthly bill.

For the launch case we can publish two approximate monthly amounts. The experiment above gives readers a way to test the workload and collect stronger evidence for their own deployments.
