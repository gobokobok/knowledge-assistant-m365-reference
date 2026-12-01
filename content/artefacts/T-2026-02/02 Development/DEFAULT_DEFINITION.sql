-- ============================================================================
-- LT credit card scorecard update (T-2026-02) - default flag and sample split
-- Synthetic demo file for the Knowledge Assistant workshop. No real data.
-- Contains one deliberately FAKE customer ID (see the debug filter at the end)
-- so that redaction can be shown in the code card.
-- ============================================================================

-- Parameters: development window, OOT window (6 consecutive months incl. a full Q4),
-- 12-month performance window and the materiality thresholds of the bank-wide default.
WITH params AS (
    SELECT
        DATE '2022-01-01' AS dev_start,
        DATE '2024-03-31' AS dev_end,
        DATE '2024-07-01' AS oot_start,
        DATE '2024-12-31' AS oot_end,
        12                AS perf_months,
        50.00             AS material_eur,
        0.01              AS material_share
),

-- Monthly snapshots of active Baltic credit card accounts (observation dates).
-- The model is fitted for LT; LV and EE stay in the sample for the per-country PSI checks.
snapshots AS (
    SELECT s.account_id,
           s.customer_id,
           s.snapshot_date,
           s.country_code,
           s.credit_limit_eur,
           s.balance_eur
    FROM   risk_mart.card_account_snapshot s
    CROSS JOIN params p
    WHERE  s.country_code IN ('LT', 'LV', 'EE')
      AND  s.product_type = 'CREDIT_CARD'
      AND  s.account_status = 'ACTIVE'
      AND  s.snapshot_date BETWEEN p.dev_start AND p.oot_end
),

-- Daily delinquency history with the material past-due test
-- (above EUR 50 AND above 1% of exposure).
material_dpd AS (
    SELECT d.account_id,
           d.status_date,
           d.days_past_due
    FROM   risk_mart.card_delinquency_daily d
    CROSS JOIN params p
    WHERE  d.past_due_eur > p.material_eur
      AND  d.past_due_eur > p.material_share * d.exposure_eur
),

-- Bank-wide default definition: 90+ days past due on a material amount
-- within the 12-month performance window after the snapshot date.
default_flag AS (
    SELECT s.account_id,
           s.snapshot_date,
           MAX(CASE WHEN m.days_past_due >= 90 THEN 1 ELSE 0 END) AS bad_flag
    FROM   snapshots s
    CROSS JOIN params p
    LEFT JOIN material_dpd m
           ON m.account_id = s.account_id
          AND m.status_date >  s.snapshot_date
          AND m.status_date <= ADD_MONTHS(s.snapshot_date, p.perf_months)
    GROUP BY s.account_id, s.snapshot_date
)

-- Final modelling sample: development vs OOT, complete performance windows only.
SELECT s.account_id,
       s.customer_id,
       s.snapshot_date,
       s.country_code,
       f.bad_flag,
       CASE WHEN s.snapshot_date BETWEEN p.dev_start AND p.dev_end THEN 'DEV'
            WHEN s.snapshot_date BETWEEN p.oot_start AND p.oot_end THEN 'OOT'
       END AS sample_split
FROM   snapshots s
JOIN   default_flag f
       ON f.account_id = s.account_id AND f.snapshot_date = s.snapshot_date
CROSS JOIN params p
WHERE  ADD_MONTHS(s.snapshot_date, p.perf_months) <= CURRENT_DATE
  AND (s.snapshot_date BETWEEN p.dev_start AND p.dev_end
       OR s.snapshot_date BETWEEN p.oot_start AND p.oot_end);

-- Bad rate check per sample and quarter (expected 2-4% for LT cards).
SELECT sample_split,
       DATE_TRUNC('quarter', snapshot_date) AS quarter,
       COUNT(*)                              AS accounts,
       AVG(bad_flag)                         AS bad_rate
FROM   risk_sandbox.lt_cc_model_sample
GROUP BY sample_split, DATE_TRUNC('quarter', snapshot_date)
ORDER BY quarter;

-- Debug: one account traced end to end during development (FAKE demo customer ID).
SELECT *
FROM   risk_sandbox.lt_cc_model_sample
WHERE  customer_id = 'LT-C-00482913';
