-- Run once on each disposable, otherwise empty database.
-- A second execution fails instead of overwriting an existing fixture.
BEGIN;
CREATE TABLE benchmark_jobs (
    id integer PRIMARY KEY,
    status text NOT NULL,
    due_at timestamptz NOT NULL
);
INSERT INTO benchmark_jobs (id, status, due_at)
SELECT n, 'done', '2026-01-01 00:00:00+00'::timestamptz
FROM generate_series(1, 10000) AS n;
CREATE INDEX benchmark_jobs_pending ON benchmark_jobs (due_at, id)
    WHERE status = 'pending';
ANALYZE benchmark_jobs;
COMMIT;
