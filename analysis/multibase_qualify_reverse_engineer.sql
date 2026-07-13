-- Reverse-engineered multibase derivation from raw vehicle transaction rows
-- Policy sample: P15115540
-- Raw grain: PolicyNo x QuoteNo x RiskNo x SliceNo  (24 rows in sample)
-- Multibase grain: PolicyNo x QuoteNo               (3 rows in sample)
--
-- Status rule (tested):
--   Bound  <=> modelno > 0   (submitted / modeled)
--   Quoted <=> modelno = 0   (non-bound quote)
--
-- QUALIFY used (two-step; both required for full multibase):
--   1) latest/transaction slice per risk
--   2) one representative row per quote
--
-- On this policy, the latest slice is identical to any of:
--   slicedate = poltraneffdate
--   sliceexpdate = periodenddate
--   sliceno = modelno

WITH current_slice AS (
  SELECT
    r.*,
    COUNT(DISTINCT r.riskno) OVER (PARTITION BY r.policyno, r.quoteno) AS risk_count
  FROM `project.dataset.raw_vehicle_transactions` AS r
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY r.policyno, r.quoteno, r.riskno
    ORDER BY CAST(r.sliceno AS INT64) DESC
  ) = 1
),
quote_row AS (
  SELECT *
  FROM current_slice
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY policyno, quoteno
    ORDER BY CAST(risknoint AS INT64) ASC
  ) = 1
)
SELECT
  policyno AS PolicyNo,
  quoteno AS QuoteNo,
  periodstartdate AS PeriodStartDate,
  periodenddate AS PeriodEndDate,
  polorigincdate AS PolicyStartDate,
  CASE
    WHEN CAST(modelno AS INT64) > 0 THEN modeldate
    ELSE quentrydate
  END AS SaleDate,
  -- NOTE: multibase.SaleTime is NOT equal to modeltime/quentrytime in the raw extract.
  -- Bound SaleTime is ~14–58ms after modeltime; Quoted SaleTime is ~103s after quentrytime.
  -- SaleTime almost certainly comes from a joined quote/job header timestamp, not this raw table.
  CASE
    WHEN CAST(modelno AS INT64) > 0 THEN 'Bound'
    ELSE 'Quoted'
  END AS Status,
  poltrantype AS TranType,
  quentrydate AS QuoteCreateDate,
  CASE
    WHEN poltrantype = 'PolicyChange' THEN 'MidTerm'
    WHEN poltraneffdate = polorigincdate THEN 'NewBusiness'
    WHEN poltraneffdate = periodstartdate THEN 'Renewal'
    ELSE 'MidTerm'
  END AS SalePeriod,
  CASE
    WHEN CAST(modelno AS INT64) > 0 AND risk_count > 1 THEN 'MultiProduct'
    WHEN risk_count > 1 THEN 'MultiCar'
    ELSE 'SingleCar'
  END AS _PolicyType,
  0 AS risk_cxx,
  0 AS CXX,
  0 AS net_quotes,
  0 AS Car_quotes,
  0 AS Van_quotes,
  0 AS Home_quotes,
  brandname AS Brand
FROM quote_row
;

-- ---------------------------------------------------------------------------
-- Equivalent single-QUALIFY form when you only need quote-level attrs
-- (Status/TranType/dates). Does NOT compute risk_count for _PolicyType unless
-- you add a window count before/within the SELECT list.
-- ---------------------------------------------------------------------------
-- SELECT ...
-- FROM `project.dataset.raw_vehicle_transactions`
-- QUALIFY ROW_NUMBER() OVER (
--   PARTITION BY policyno, quoteno
--   ORDER BY CAST(sliceno AS INT64) DESC, CAST(risknoint AS INT64) ASC
-- ) = 1
--
-- ---------------------------------------------------------------------------
-- Equivalent WHERE form of QUALIFY #1 (identical on this sample):
-- ---------------------------------------------------------------------------
-- WHERE slicedate = poltraneffdate
-- QUALIFY ROW_NUMBER() OVER (
--   PARTITION BY policyno, quoteno
--   ORDER BY CAST(risknoint AS INT64) ASC
-- ) = 1

-- ---------------------------------------------------------------------------
-- Joining Cover from HomeCoverables + VehicleCoverables without exploding
-- Multibase grain must stay: PolicyNo x QuoteNo
-- ---------------------------------------------------------------------------
-- Do NOT: UNION ALL coverables then JOIN to multibase at risk grain.
-- Do: QUALIFY each source to current slice, aggregate to quote grain, then join.
-- Prefer HomeCover / VehicleCover (or arrays) over ContentAndTPO-style strings.

WITH vehicle_covers_safe AS (
  SELECT
    policyno,
    quoteno,
    STRING_AGG(DISTINCT cover, '|' ORDER BY cover) AS VehicleCover
  FROM (
    SELECT policyno, quoteno, riskno, cover
    FROM `project.dataset.VehicleCoverables`
    QUALIFY ROW_NUMBER() OVER (
      PARTITION BY policyno, quoteno, riskno
      ORDER BY CAST(sliceno AS INT64) DESC
    ) = 1
  )
  GROUP BY policyno, quoteno
),
home_covers_safe AS (
  SELECT
    policyno,
    quoteno,
    STRING_AGG(DISTINCT cover, '|' ORDER BY cover) AS HomeCover
  FROM (
    SELECT policyno, quoteno, riskno, cover
    FROM `project.dataset.HomeCoverables`
    QUALIFY ROW_NUMBER() OVER (
      PARTITION BY policyno, quoteno, riskno
      ORDER BY CAST(sliceno AS INT64) DESC
    ) = 1
  )
  GROUP BY policyno, quoteno
),
covers_quote_grain AS (
  SELECT
    COALESCE(v.policyno, h.policyno) AS policyno,
    COALESCE(v.quoteno, h.quoteno) AS quoteno,
    h.HomeCover,
    v.VehicleCover,
    -- Optional display-only summary; keep product columns as source of truth
    NULLIF(
      ARRAY_TO_STRING(
        ARRAY(
          SELECT part
          FROM UNNEST([h.HomeCover, v.VehicleCover]) AS part
          WHERE part IS NOT NULL
          ORDER BY part
        ),
        'And'
      ),
      ''
    ) AS CoverSummary
  FROM vehicle_covers_safe AS v
  FULL OUTER JOIN home_covers_safe AS h
    USING (policyno, quoteno)
)
SELECT
  m.*,
  c.HomeCover,
  c.VehicleCover,
  c.CoverSummary
FROM `project.dataset.MultiBase` AS m
LEFT JOIN covers_quote_grain AS c
  ON m.PolicyNo = c.policyno
 AND m.QuoteNo = c.quoteno;

-- ---------------------------------------------------------------------------
-- Single Cover column (preferred if you only want one field):
-- Example output: combined|comprehensive  or  contents|tpo
-- ---------------------------------------------------------------------------
WITH all_covers AS (
  SELECT policyno, quoteno, LOWER(cover) AS cover
  FROM (
    SELECT policyno, quoteno, riskno, cover
    FROM `project.dataset.VehicleCoverables`
    QUALIFY ROW_NUMBER() OVER (
      PARTITION BY policyno, quoteno, riskno
      ORDER BY CAST(sliceno AS INT64) DESC
    ) = 1
  )

  UNION ALL

  SELECT policyno, quoteno, LOWER(cover) AS cover
  FROM (
    SELECT policyno, quoteno, riskno, cover
    FROM `project.dataset.HomeCoverables`
    QUALIFY ROW_NUMBER() OVER (
      PARTITION BY policyno, quoteno, riskno
      ORDER BY CAST(sliceno AS INT64) DESC
    ) = 1
  )
),
covers_quote_grain AS (
  SELECT
    policyno,
    quoteno,
    STRING_AGG(DISTINCT cover, '|' ORDER BY cover) AS Cover
  FROM all_covers
  WHERE cover IS NOT NULL
  GROUP BY policyno, quoteno
)
SELECT
  m.*,
  c.Cover
FROM `project.dataset.MultiBase` AS m
LEFT JOIN covers_quote_grain AS c
  ON m.PolicyNo = c.policyno
 AND m.QuoteNo = c.quoteno;
