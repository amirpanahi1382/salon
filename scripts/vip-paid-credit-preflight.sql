-- Read-only inventory before switching an existing database to paid VIP balances.
-- Run through the identity-verified database workflow. No automatic backfill.
BEGIN READ ONLY;
SET LOCAL statement_timeout = '5s';
SET LOCAL lock_timeout = '1s';
WITH paid AS (
  SELECT salon_id, COUNT(*) * 500 AS purchased
  FROM activation_receipts
  WHERE phase = 'APPROVED' AND amount_irr = 50000000.00
  GROUP BY salon_id
), used AS (
  SELECT salon_id, SUM(requested_count) AS used
  FROM vip_requests
  WHERE (submitted_at IS NOT NULL OR status <> 'CANCELLED')
    AND NOT (status = 'AWAITING_SAMPLE_WORK' AND reserved_until < statement_timestamp())
  GROUP BY salon_id
)
SELECT s.id AS salon_id,
       COALESCE(p.purchased, 0) AS purchased_credits,
       COALESCE(u.used, 0) AS allocated_credits,
       GREATEST(COALESCE(p.purchased, 0) - COALESCE(u.used, 0), 0) AS available_credits,
       GREATEST(COALESCE(u.used, 0) - COALESCE(p.purchased, 0), 0) AS historical_deficit
FROM salons s
LEFT JOIN paid p ON p.salon_id = s.id
LEFT JOIN used u ON u.salon_id = s.id
WHERE p.salon_id IS NOT NULL OR u.salon_id IS NOT NULL
ORDER BY historical_deficit DESC, s.id;
ROLLBACK;
