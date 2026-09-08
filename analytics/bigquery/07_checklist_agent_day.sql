/*
  CHECKLIST ACTIVITY AND PERFORMANCE MART
  Grain: one row per reporting_date + user_id.

  Source tables:
    CONVERSATIONS_SEGMENT_FACT
    AGENT_CHECKLIST_FACT
    AGENT_CHECKLIST_ITEM_FACT
    AGENT_CHECKLISTS
    AGENT_CHECKLIST_ITEMS
    customer_data.staff_list

  Important change from the prior version:
    AGENT_CHECKLIST_FACT is the presentation/launch spine.  A checklist is
    "used" only when its latest item state contains at least one genuine tick.
    Finalisation, an item event existing, and a checklist being presented are
    not treated as usage.

  Configure the destination table and timezone before production deployment.
*/

CREATE TEMP TABLE params AS
SELECT
  DATE_TRUNC(DATE_SUB(CURRENT_DATE('Europe/London'), INTERVAL 3 MONTH), MONTH)
    AS start_date,
  DATE_SUB(CURRENT_DATE('Europe/London'), INTERVAL 1 DAY) AS end_date,
  'Europe/London' AS reporting_timezone;

-- Latest configured checklist name and number of configured items.
CREATE TEMP TABLE checklist_metadata AS
WITH latest_checklists AS (
  SELECT
    checklist_id,
    name AS configured_checklist_name
  FROM AGENT_CHECKLISTS
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY checklist_id
    ORDER BY last_modified DESC
  ) = 1
),
latest_items AS (
  SELECT
    checklist_id,
    checklist_item_id
  FROM AGENT_CHECKLIST_ITEMS
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY checklist_id, checklist_item_id
    ORDER BY last_modified DESC
  ) = 1
)
SELECT
  c.checklist_id,
  c.configured_checklist_name,
  COUNT(DISTINCT i.checklist_item_id) AS configured_items
FROM latest_checklists c
LEFT JOIN latest_items i USING (checklist_id)
GROUP BY 1, 2;

-- One agent-contact record. MAX timers avoid repeat segment rows inflating KPIs.
CREATE TEMP TABLE agent_contact AS
WITH filtered_segments AS (
  SELECT s.*
  FROM CONVERSATIONS_SEGMENT_FACT s
  CROSS JOIN params p
  WHERE DATE(s.segment_start, p.reporting_timezone)
    BETWEEN p.start_date AND p.end_date
    AND s.user_id IS NOT NULL
),
contact_timers AS (
  SELECT
    DATE(segment_start, (SELECT reporting_timezone FROM params)) AS reporting_date,
    user_id,
    conversation_id,
    session_id,
    MAX(COALESCE(handle_time, 0)) AS handle_time,
    MAX(COALESCE(talk_time, 0)) AS talk_time,
    MAX(COALESCE(hold_time, 0)) AS hold_time,
    MAX(COALESCE(after_call_work_time, 0)) AS acw_time,
    MIN(segment_start) AS contact_start,
    MAX(segment_end) AS contact_end,
    ARRAY_AGG(
      team_id IGNORE NULLS
      ORDER BY segment_start ASC
      LIMIT 1
    )[SAFE_OFFSET(0)] AS team_id
  FROM filtered_segments
  GROUP BY 1, 2, 3, 4
)
SELECT * FROM contact_timers;

-- One checklist presentation. TRACKING_HASH is used where available to retain
-- separate launches of the same checklist in a single customer interaction.
CREATE TEMP TABLE checklist_presentation AS
SELECT
  DATE(f.evaluation_start_date, p.reporting_timezone) AS reporting_date,
  f.conversation_id,
  f.session_id,
  f.user_id,
  f.assistant_id,
  f.checklist_id,
  f.direction,
  f.evaluation_start_date,
  f.evaluation_last_modified_date,
  f.evaluation_finalized_date,
  f.exit_reaction,
  f.language,
  f.media_type,
  f.name AS fact_checklist_name,
  f.queue_id,
  f.status AS checklist_status,
  f.tracking_hash,
  f.last_modified,
  COALESCE(
    NULLIF(TRIM(CAST(f.tracking_hash AS STRING)), ''),
    CONCAT(
      CAST(f.conversation_id AS STRING), '|',
      CAST(f.session_id AS STRING), '|',
      CAST(f.user_id AS STRING), '|',
      CAST(f.checklist_id AS STRING), '|',
      CAST(f.evaluation_start_date AS STRING)
    )
  ) AS checklist_instance_id
FROM AGENT_CHECKLIST_FACT f
CROSS JOIN params p
WHERE DATE(f.evaluation_start_date, p.reporting_timezone)
  BETWEEN p.start_date AND p.end_date
  AND f.user_id IS NOT NULL
QUALIFY ROW_NUMBER() OVER (
  PARTITION BY
    COALESCE(
      NULLIF(TRIM(CAST(f.tracking_hash AS STRING)), ''),
      CONCAT(
        CAST(f.conversation_id AS STRING), '|',
        CAST(f.session_id AS STRING), '|',
        CAST(f.user_id AS STRING), '|',
        CAST(f.checklist_id AS STRING), '|',
        CAST(f.evaluation_start_date AS STRING)
      )
    )
  ORDER BY f.last_modified DESC
) = 1;

-- CHANGE: retain only the latest state of each item. Earlier untick/tick events
-- cannot inflate usage, tick counts, or completion.
CREATE TEMP TABLE latest_checklist_item_state AS
SELECT
  conversation_id,
  session_id,
  user_id,
  checklist_id,
  checklist_item_id,
  LOWER(TRIM(CAST(state_from_agent AS STRING))) IN (
    'true', 'ticked', 'checked', 'completed'
  ) AS ticked_by_agent,
  LOWER(TRIM(CAST(state_from_model AS STRING))) IN (
    'true', 'ticked', 'checked', 'completed'
  ) AS ticked_by_model
FROM AGENT_CHECKLIST_ITEM_FACT
WHERE user_id IS NOT NULL
QUALIFY ROW_NUMBER() OVER (
  PARTITION BY
    conversation_id,
    session_id,
    user_id,
    checklist_id,
    checklist_item_id
  ORDER BY last_modified DESC
) = 1;

-- CHANGE: use flags are driven solely by current ticks. fact_finalized is an
-- audit/lifecycle attribute and must never contribute to usage or completion.
CREATE TEMP TABLE checklist_instance AS
SELECT
  p.checklist_instance_id,
  p.reporting_date,
  p.conversation_id,
  p.session_id,
  p.user_id,
  p.checklist_id,
  COALESCE(p.fact_checklist_name, m.configured_checklist_name, 'Unmapped checklist')
    AS checklist_name,
  m.configured_items,
  p.assistant_id,
  p.direction,
  p.queue_id,
  p.media_type,
  p.language,
  p.checklist_status,
  p.evaluation_start_date,
  p.evaluation_last_modified_date,
  p.evaluation_finalized_date IS NOT NULL AS fact_finalized,

  COUNT(DISTINCT s.checklist_item_id) AS items_logged,
  COUNT(DISTINCT IF(s.ticked_by_agent, s.checklist_item_id, NULL))
    AS items_ticked_by_agent,
  COUNT(DISTINCT IF(s.ticked_by_model, s.checklist_item_id, NULL))
    AS items_ticked_by_model,
  COUNT(DISTINCT IF(
    s.ticked_by_agent OR s.ticked_by_model,
    s.checklist_item_id,
    NULL
  )) AS items_ticked_by_any,

  LOGICAL_OR(COALESCE(s.ticked_by_agent, FALSE)) AS used_by_agent,
  LOGICAL_OR(COALESCE(s.ticked_by_model, FALSE)) AS used_by_model,
  LOGICAL_OR(
    COALESCE(s.ticked_by_agent, FALSE)
    OR COALESCE(s.ticked_by_model, FALSE)
  ) AS used
FROM checklist_presentation p
LEFT JOIN checklist_metadata m USING (checklist_id)
LEFT JOIN latest_checklist_item_state s
  ON s.conversation_id IS NOT DISTINCT FROM p.conversation_id
  AND s.session_id IS NOT DISTINCT FROM p.session_id
  AND s.user_id IS NOT DISTINCT FROM p.user_id
  AND s.checklist_id IS NOT DISTINCT FROM p.checklist_id
GROUP BY
  p.checklist_instance_id,
  p.reporting_date,
  p.conversation_id,
  p.session_id,
  p.user_id,
  p.checklist_id,
  checklist_name,
  m.configured_items,
  p.assistant_id,
  p.direction,
  p.queue_id,
  p.media_type,
  p.language,
  p.checklist_status,
  p.evaluation_start_date,
  p.evaluation_last_modified_date,
  fact_finalized;

CREATE TEMP TABLE checklist_instance_classified AS
SELECT
  *,
  CASE
    WHEN NOT used THEN 'not_used'
    WHEN configured_items > 0 AND items_ticked_by_any >= configured_items
      THEN 'fully_completed'
    ELSE 'partially_completed'
  END AS checklist_usage_status
FROM checklist_instance;

-- Aggregate only presentation-derived checklist data. This guarantees that
-- all checklist measures reconcile to the number of presented checklists.
CREATE TEMP TABLE checklist_by_agent_day AS
SELECT
  reporting_date,
  user_id,
  COUNT(*) AS checklists_presented,
  COUNT(DISTINCT conversation_id) AS conversations_presented,
  COUNTIF(used) AS checklists_used,
  COUNTIF(used_by_agent) AS checklists_used_by_agent,
  COUNTIF(used_by_model) AS checklists_used_by_model,
  COUNTIF(checklist_usage_status = 'fully_completed')
    AS checklists_fully_completed,
  COUNTIF(checklist_usage_status = 'partially_completed')
    AS checklists_partially_completed,
  COUNTIF(checklist_usage_status = 'not_used') AS checklists_not_used,
  COUNTIF(fact_finalized) AS checklists_fact_finalized,
  SUM(items_logged) AS items_logged,
  SUM(items_ticked_by_any) AS items_ticked_by_any,
  SUM(items_ticked_by_agent) AS items_ticked_by_agent,
  SUM(items_ticked_by_model) AS items_ticked_by_model,
  ARRAY_AGG(
    STRUCT(
      checklist_instance_id,
      conversation_id,
      session_id,
      checklist_id,
      checklist_name,
      configured_items,
      items_logged,
      items_ticked_by_any,
      items_ticked_by_agent,
      items_ticked_by_model,
      used,
      used_by_agent,
      used_by_model,
      checklist_usage_status,
      fact_finalized,
      evaluation_start_date,
      evaluation_last_modified_date
    )
    ORDER BY evaluation_start_date, checklist_instance_id
  ) AS checklists
FROM checklist_instance_classified
GROUP BY 1, 2;

CREATE TEMP TABLE conversation_by_agent_day AS
SELECT
  reporting_date,
  user_id,
  COUNT(DISTINCT conversation_id) AS distinct_conversations_handled,
  SUM(handle_time) AS total_handle_time,
  SUM(talk_time) AS total_talk_time,
  SUM(hold_time) AS total_hold_time,
  SUM(acw_time) AS total_acw_time,
  SAFE_DIVIDE(SUM(handle_time), COUNT(DISTINCT conversation_id))
    AS average_handle_time,
  ARRAY_AGG(
    team_id IGNORE NULLS
    ORDER BY contact_start ASC
    LIMIT 1
  )[SAFE_OFFSET(0)] AS team_id
FROM agent_contact
GROUP BY 1, 2;

-- Staff is monthly: join on user + reporting month to prevent row fan-out.
CREATE TEMP TABLE staff_by_month AS
SELECT
  user_id,
  DATE_TRUNC(month_date, MONTH) AS staff_month,
  name AS agent_name,
  login_id,
  department,
  site
FROM customer_data.staff_list
QUALIFY ROW_NUMBER() OVER (
  PARTITION BY user_id, DATE_TRUNC(month_date, MONTH)
  ORDER BY name
) = 1;

-- Change the destination identifier before executing in production.
CREATE OR REPLACE TABLE `your_project.your_reporting_dataset.rpt_checklist_agent_day`
PARTITION BY reporting_date
CLUSTER BY user_id, team_id, department AS
SELECT
  COALESCE(c.reporting_date, k.reporting_date) AS reporting_date,
  COALESCE(c.user_id, k.user_id) AS user_id,
  s.agent_name,
  s.login_id,
  c.team_id,
  s.department,
  s.site,

  COALESCE(c.distinct_conversations_handled, 0) AS distinct_conversations_handled,
  COALESCE(c.total_handle_time, 0) AS total_handle_time,
  COALESCE(c.total_talk_time, 0) AS total_talk_time,
  COALESCE(c.total_hold_time, 0) AS total_hold_time,
  COALESCE(c.total_acw_time, 0) AS total_acw_time,
  c.average_handle_time,

  COALESCE(k.checklists_presented, 0) AS checklists_presented,
  COALESCE(k.conversations_presented, 0) AS conversations_presented,
  COALESCE(k.checklists_used, 0) AS checklists_used,
  COALESCE(k.checklists_used_by_agent, 0) AS checklists_used_by_agent,
  COALESCE(k.checklists_used_by_model, 0) AS checklists_used_by_model,
  COALESCE(k.checklists_fully_completed, 0) AS checklists_fully_completed,
  COALESCE(k.checklists_partially_completed, 0) AS checklists_partially_completed,
  COALESCE(k.checklists_not_used, 0) AS checklists_not_used,
  COALESCE(k.checklists_fact_finalized, 0) AS checklists_fact_finalized,
  COALESCE(k.items_logged, 0) AS items_logged,
  COALESCE(k.items_ticked_by_any, 0) AS items_ticked_by_any,
  COALESCE(k.items_ticked_by_agent, 0) AS items_ticked_by_agent,
  COALESCE(k.items_ticked_by_model, 0) AS items_ticked_by_model,
  COALESCE(k.checklists_used, 0) > 0 AS checklist_used_flag,
  COALESCE(k.checklists_presented, 0) > 0 AS checklist_presented_flag,
  COALESCE(k.checklists, CAST([], AS ARRAY<
    STRUCT<
      checklist_instance_id STRING,
      conversation_id STRING,
      session_id STRING,
      checklist_id STRING,
      checklist_name STRING,
      configured_items INT64,
      items_logged INT64,
      items_ticked_by_any INT64,
      items_ticked_by_agent INT64,
      items_ticked_by_model INT64,
      used BOOL,
      used_by_agent BOOL,
      used_by_model BOOL,
      checklist_usage_status STRING,
      fact_finalized BOOL,
      evaluation_start_date TIMESTAMP,
      evaluation_last_modified_date TIMESTAMP
    >
  >>)) AS checklists
FROM conversation_by_agent_day c
FULL OUTER JOIN checklist_by_agent_day k
  ON k.reporting_date = c.reporting_date
  AND k.user_id = c.user_id
LEFT JOIN staff_by_month s
  ON s.user_id = COALESCE(c.user_id, k.user_id)
  AND s.staff_month = DATE_TRUNC(COALESCE(c.reporting_date, k.reporting_date), MONTH);

/*
  Post-run validation. Run this separately; it must return zero rows.

  SELECT *
  FROM `your_project.your_reporting_dataset.rpt_checklist_agent_day`
  WHERE checklists_used != checklists_fully_completed + checklists_partially_completed
     OR checklists_presented != checklists_used + checklists_not_used;
*/
