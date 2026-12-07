SELECT id
FROM benchmark_jobs
WHERE status = 'pending' AND due_at <= CURRENT_TIMESTAMP
ORDER BY due_at, id
LIMIT 1;
