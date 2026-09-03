-- #############################################################################
-- REPORT: Genesys Checklist Adoption and Performance
-- AUTHOR: Banklan Steve
-- OWNER: Customer Operations Data & Analytics
-- VERSION: 1.1
-- LAST UPDATED: 2026-09-03
--
-- PURPOSE
--   Produce daily agent-level checklist adoption and operational metrics for
--   Looker, including presentation, usage, completion and performance impact.
--
-- GRAIN
--   Exactly one row per reporting_date + user_id.
--
-- OUTPUT
--   your_project.your_reporting_dataset.rpt_checklist_agent_day
--
-- SOURCE TABLES
--   CONVERSATIONS_SEGMENT_FACT, AGENT_CHECKLIST_FACT, AGENT_CHECKLISTS,
--   AGENT_CHECKLIST_ITEMS, AGENT_CHECKLIST_TRIGGER_FACT and
--   AGENT_CHECKLIST_ITEM_FACT.
--
-- DEFINITIONS
--   Checklist fact = checklist presented / evaluated.
--   Trigger fact   = trigger reason and time only.
--   Item fact      = checklist usage and item completion.
--   Item metadata alone does not prove that a checklist was presented.
--
-- SETUP
--   Set the default dataset to the Genesys source dataset and replace
--   your_project.your_reporting_dataset. All durations are seconds.
--
-- STAFF NOTE
--   TEAM_ID comes from the conversation fact. Join customer_data.staff_list
--   only after confirming its month key; USER_ID alone would multiply metrics.
-- #############################################################################


-- =============================================================================
-- BLOCK 0 — Set the reporting window and reusable scan boundaries.
-- Direct timestamp/epoch filters support source partition pruning.
-- =============================================================================
DECLARE reporting_timezone STRING DEFAULT 'Europe/London';
DECLARE report_today DATE;
DECLARE start_date DATE;
DECLARE end_date DATE;
DECLARE scan_start_ts TIMESTAMP;
DECLARE scan_end_ts TIMESTAMP;
DECLARE scan_start_epoch INT64;
DECLARE scan_end_epoch INT64;

SET report_today = CURRENT_DATE(reporting_timezone);
SET start_date = DATE_TRUNC(DATE_SUB(report_today, INTERVAL 3 MONTH), MONTH);
SET end_date = DATE_SUB(report_today, INTERVAL 1 DAY);

-- Uncomment for a fixed backfill:
-- SET start_date = DATE '2026-05-01';
-- SET end_date   = DATE '2026-08-14';

ASSERT start_date <= end_date AS 'start_date must not be after end_date';

-- One-day padding captures contacts that cross midnight.
SET scan_start_ts = TIMESTAMP(DATE_SUB(start_date, INTERVAL 1 DAY), reporting_timezone);
SET scan_end_ts = TIMESTAMP(DATE_ADD(end_date, INTERVAL 2 DAY), reporting_timezone);
SET scan_start_epoch = UNIX_SECONDS(scan_start_ts);
SET scan_end_epoch = UNIX_SECONDS(scan_end_ts);


-- =============================================================================
-- BLOCK 1 — Keep the latest checklist/item metadata and count configured items.
-- Deduplicating before fact joins prevents row multiplication.
-- =============================================================================
CREATE TEMP TABLE checklist_metadata AS
WITH latest_checklist AS (
  SELECT
    CHECKLIST_ID AS checklist_id,
    CHECKLIST_NAME AS checklist_name,
    LANGUAGE AS language
  FROM `AGENT_CHECKLISTS`
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY CHECKLIST_ID
    ORDER BY LAST_MODIFIED DESC, DATE_MODIFIED DESC
  ) = 1
),

latest_configured_item AS (
  SELECT
    CHECKLIST_ID AS checklist_id,
    CHECKLIST_ITEM_ID AS checklist_item_id,
    ITEM_NAME AS item_name,
    LOWER(CAST(IMPORTANT AS STRING)) IN ('true', '1', 'yes') AS is_important,
    LOWER(CAST(AUTOMATED_CHECK_ENABLED AS STRING))
      IN ('true', '1', 'yes') AS automated_check_enabled
  FROM `AGENT_CHECKLIST_ITEMS`
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY CHECKLIST_ID, CHECKLIST_ITEM_ID
    ORDER BY LAST_MODIFIED DESC
  ) = 1
),

configured_item_counts AS (
  SELECT
    checklist_id,
    COUNT(*) AS configured_items,
    COUNTIF(is_important) AS configured_important_items,
    COUNTIF(automated_check_enabled) AS configured_automated_items
  FROM latest_configured_item
  GROUP BY checklist_id
)

SELECT
  c.checklist_id,
  COALESCE(
    c.checklist_name,
    CONCAT('(unnamed checklist ', c.checklist_id, ')')
  ) AS checklist_name,
  c.language,
  COALESCE(i.configured_items, 0) AS configured_items,
  COALESCE(i.configured_important_items, 0)
    AS configured_important_items,
  COALESCE(i.configured_automated_items, 0)
    AS configured_automated_items
FROM latest_checklist AS c
LEFT JOIN configured_item_counts AS i
  USING (checklist_id);


-- =============================================================================
-- BLOCK 2 — Collapse segment rows to one USER_ID + CONVERSATION_ID.
-- MAX avoids inflating repeated timers. TEAM_ID comes from the first segment,
-- recording the team the agent belonged to when the transaction started.
-- =============================================================================
CREATE TEMP TABLE agent_contact AS
WITH filtered_agent_segments AS (
  SELECT
    USER_ID AS user_id,
    CONVERSATION_ID AS conversation_id,
    TEAM_ID AS team_id,
    LOWER(MEDIA_TYPE) AS media_type,
    SEGMENT_START AS segment_start,
    SEGMENT_END AS segment_end,
    SAFE_CAST(NULLIF(TRIM(CAST(HANDLE_TIME AS STRING)), '') AS INT64)
      AS handle_time_seconds,
    SAFE_CAST(NULLIF(TRIM(CAST(TALK_TIME AS STRING)), '') AS INT64)
      AS talk_time_seconds,
    SAFE_CAST(NULLIF(TRIM(CAST(HELD_TIME AS STRING)), '') AS INT64)
      AS hold_time_seconds,
    SAFE_CAST(NULLIF(TRIM(CAST(ACW_TIME AS STRING)), '') AS INT64)
      AS acw_time_seconds
  FROM `CONVERSATIONS_SEGMENT_FACT`
  WHERE CONVERSATION_START >= scan_start_ts
    AND CONVERSATION_START < scan_end_ts
    AND DATE(SEGMENT_START, reporting_timezone) BETWEEN start_date AND end_date
    AND LOWER(PURPOSE) = 'agent'
    AND USER_ID IS NOT NULL
    AND CONVERSATION_ID IS NOT NULL
)

SELECT
  DATE(MIN(segment_start), reporting_timezone) AS reporting_date,
  user_id,
  conversation_id,
  ARRAY_AGG(
    team_id IGNORE NULLS
    ORDER BY segment_start ASC
    LIMIT 1
  )[SAFE_OFFSET(0)] AS team_id,
  ARRAY_AGG(
    media_type IGNORE NULLS
    ORDER BY segment_end DESC
    LIMIT 1
  )[SAFE_OFFSET(0)] AS media_type,
  MIN(segment_start) AS contact_start,
  MAX(segment_end) AS contact_end,
  COUNT(*) AS source_segment_rows,
  MAX(COALESCE(handle_time_seconds, 0)) AS handle_time_seconds,
  MAX(COALESCE(talk_time_seconds, 0)) AS talk_time_seconds,
  MAX(COALESCE(hold_time_seconds, 0)) AS hold_time_seconds,
  MAX(COALESCE(acw_time_seconds, 0)) AS acw_time_seconds
FROM filtered_agent_segments
GROUP BY
  user_id,
  conversation_id;


-- =============================================================================
-- BLOCK 3 — Create one presented checklist instance from AGENT_CHECKLIST_FACT.
-- This is the authoritative presentation/evaluation source. Trigger fact is
-- joined only for trigger context and never creates a presentation by itself.
-- =============================================================================
CREATE TEMP TABLE checklist_presentation AS
WITH checklist_fact AS (
  SELECT
    USER_ID AS user_id,
    CONVERSATION_ID AS conversation_id,
    SESSION_ID AS session_id,
    CHECKLIST_ID AS checklist_id,
    ASSISTANT_ID AS assistant_id,
    DIRECTION AS direction,
    LANGUAGE AS language,
    MEDIA_TYPE AS media_type,
    NAME AS fact_checklist_name,
    QUEUE_ID AS queue_id,
    STATUS AS checklist_status,
    EVALUATION_START_DATE AS evaluation_start_date,
    EVALUATION_LAST_MODIFIED_DATE AS evaluation_last_modified_date,
    EVALUATION_FINALIZED_DATE AS evaluation_finalized_date,
    EXIT_REACTION AS exit_reaction,
    LAST_MODIFIED AS last_modified
  FROM `AGENT_CHECKLIST_FACT`
  WHERE SAFE_CAST(START_DATE_TIME_KEY AS INT64) >= scan_start_epoch
    AND SAFE_CAST(START_DATE_TIME_KEY AS INT64) < scan_end_epoch
    AND USER_ID IS NOT NULL
    AND CONVERSATION_ID IS NOT NULL
    AND CHECKLIST_ID IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY USER_ID, CONVERSATION_ID, SESSION_ID, CHECKLIST_ID
    ORDER BY LAST_MODIFIED DESC, EVALUATION_LAST_MODIFIED_DATE DESC
  ) = 1
),

trigger_context AS (
  SELECT
    USER_ID AS user_id,
    CONVERSATION_ID AS conversation_id,
    SESSION_ID AS session_id,
    CHECKLIST_ID AS checklist_id,
    COUNT(*) AS trigger_events,
    MIN(TRIGGER_DATE) AS first_trigger_date,
    STRING_AGG(
      DISTINCT COALESCE(TRIGGER_TYPE, '(unknown)')
      ORDER BY COALESCE(TRIGGER_TYPE, '(unknown)')
    ) AS trigger_types
  FROM `AGENT_CHECKLIST_TRIGGER_FACT`
  WHERE TRIGGER_DATE >= scan_start_ts
    AND TRIGGER_DATE < scan_end_ts
    AND USER_ID IS NOT NULL
    AND CONVERSATION_ID IS NOT NULL
    AND CHECKLIST_ID IS NOT NULL
  GROUP BY
    USER_ID,
    CONVERSATION_ID,
    SESSION_ID,
    CHECKLIST_ID
)

SELECT
  c.reporting_date,
  f.user_id,
  f.conversation_id,
  f.session_id,
  f.checklist_id,
  f.assistant_id,
  f.direction,
  f.language,
  f.media_type,
  f.fact_checklist_name,
  f.queue_id,
  f.checklist_status,
  f.evaluation_start_date,
  f.evaluation_last_modified_date,
  f.evaluation_finalized_date,
  f.exit_reaction,
  COALESCE(t.trigger_events, 0) AS trigger_events,
  t.first_trigger_date,
  t.trigger_types
FROM checklist_fact AS f
INNER JOIN agent_contact AS c
  ON c.user_id = f.user_id
  AND c.conversation_id = f.conversation_id
LEFT JOIN trigger_context AS t
  ON t.user_id = f.user_id
  AND t.conversation_id = f.conversation_id
  AND t.session_id = f.session_id
  AND t.checklist_id = f.checklist_id;


-- =============================================================================
-- BLOCK 4 — Keep the latest state of each checklist item.
-- This prevents reloads/state changes from counting the same item twice.
-- =============================================================================
CREATE TEMP TABLE latest_checklist_item_state AS
SELECT
  USER_ID AS user_id,
  CONVERSATION_ID AS conversation_id,
  SESSION_ID AS session_id,
  CHECKLIST_ID AS checklist_id,
  CHECKLIST_ITEM_ID AS checklist_item_id,
  ITEM_NAME AS item_name,
  LOWER(CAST(IMPORTANT AS STRING)) IN ('true', '1', 'yes') AS is_important,
  LOWER(CAST(AUTOMATED_CHECK_ENABLED AS STRING))
    IN ('true', '1', 'yes') AS automated_check_enabled,
  LOWER(COALESCE(CAST(STATE_FROM_AGENT AS STRING), '')) = 'ticked'
    AS ticked_by_agent,
  LOWER(COALESCE(CAST(STATE_FROM_MODEL AS STRING), '')) = 'ticked'
    AS ticked_by_model
FROM `AGENT_CHECKLIST_ITEM_FACT`
WHERE SAFE_CAST(START_DATE_TIME_KEY AS INT64) >= scan_start_epoch
  AND SAFE_CAST(START_DATE_TIME_KEY AS INT64) < scan_end_epoch
  AND USER_ID IS NOT NULL
  AND CONVERSATION_ID IS NOT NULL
  AND CHECKLIST_ID IS NOT NULL
  AND CHECKLIST_ITEM_ID IS NOT NULL
QUALIFY ROW_NUMBER() OVER (
  PARTITION BY
    USER_ID,
    CONVERSATION_ID,
    SESSION_ID,
    CHECKLIST_ID,
    CHECKLIST_ITEM_ID
  ORDER BY LAST_MODIFIED DESC
) = 1;


-- =============================================================================
-- BLOCK 5 — Combine each presentation with its latest item states.
-- Usage means any agent/model tick. Full = all logged items; partial = some;
-- not_used = none. Agent/model counts may overlap, with exclusive fields later.
-- =============================================================================
CREATE TEMP TABLE checklist_instance AS
SELECT
  p.reporting_date,
  p.user_id,
  p.conversation_id,
  p.session_id,
  p.checklist_id,
  COALESCE(
    m.checklist_name,
    p.fact_checklist_name,
    CONCAT('(unknown checklist ', p.checklist_id, ')')
  ) AS checklist_name,
  p.trigger_events,
  p.trigger_types,
  p.first_trigger_date,
  p.assistant_id,
  p.direction,
  p.language,
  p.media_type,
  p.queue_id,
  p.checklist_status,
  p.evaluation_start_date,
  p.evaluation_last_modified_date,
  p.evaluation_finalized_date,
  p.exit_reaction,
  p.evaluation_finalized_date IS NOT NULL AS fact_finalized,
  COALESCE(m.configured_items, 0) AS configured_items,
  COALESCE(m.configured_important_items, 0) AS configured_important_items,
  COALESCE(m.configured_automated_items, 0) AS configured_automated_items,
  COUNT(i.checklist_item_id) AS items_logged,
  COUNTIF(i.ticked_by_agent) AS items_ticked_by_agent,
  COUNTIF(i.ticked_by_model) AS items_ticked_by_model,
  COUNTIF(i.ticked_by_agent OR i.ticked_by_model) AS items_ticked_any,
  COUNTIF(i.ticked_by_agent AND i.ticked_by_model) AS items_ticked_by_both,
  COUNTIF(i.is_important AND (i.ticked_by_agent OR i.ticked_by_model))
    AS important_items_ticked,
  LOGICAL_OR(COALESCE(i.ticked_by_agent, FALSE)) AS used_by_agent,
  LOGICAL_OR(COALESCE(i.ticked_by_model, FALSE)) AS used_by_model,
  LOGICAL_OR(
    COALESCE(i.ticked_by_agent, FALSE)
    OR COALESCE(i.ticked_by_model, FALSE)
  ) AS used_any,
  CASE
    WHEN COUNT(i.checklist_item_id) > 0
      AND COUNTIF(i.ticked_by_agent OR i.ticked_by_model)
        = COUNT(i.checklist_item_id)
      THEN 'fully_completed'
    WHEN COUNTIF(i.ticked_by_agent OR i.ticked_by_model) > 0
      THEN 'partially_completed'
    ELSE 'not_used'
  END AS completion_status
FROM checklist_presentation AS p
LEFT JOIN latest_checklist_item_state AS i
  ON i.user_id = p.user_id
  AND i.conversation_id = p.conversation_id
  AND i.session_id = p.session_id
  AND i.checklist_id = p.checklist_id
LEFT JOIN checklist_metadata AS m
  ON m.checklist_id = p.checklist_id
GROUP BY
  p.reporting_date,
  p.user_id,
  p.conversation_id,
  p.session_id,
  p.checklist_id,
  m.checklist_name,
  p.fact_checklist_name,
  p.trigger_events,
  p.trigger_types,
  p.first_trigger_date,
  p.assistant_id,
  p.direction,
  p.language,
  p.media_type,
  p.queue_id,
  p.checklist_status,
  p.evaluation_start_date,
  p.evaluation_last_modified_date,
  p.evaluation_finalized_date,
  p.exit_reaction,
  m.configured_items,
  m.configured_important_items,
  m.configured_automated_items;


-- =============================================================================
-- BLOCK 6 — Aggregate checklist instances to one agent/contact row.
-- This supports one-to-one joins and accurate with/without performance splits.
-- =============================================================================
CREATE TEMP TABLE checklist_by_contact AS
SELECT
  reporting_date,
  user_id,
  conversation_id,
  COUNT(*) AS checklists_presented,
  COUNTIF(used_any) AS checklists_used,
  COUNTIF(used_by_agent) AS checklists_used_by_agent,
  COUNTIF(used_by_model) AS checklists_used_by_model,
  COUNTIF(used_by_agent AND used_by_model) AS checklists_used_by_both,
  COUNTIF(used_by_agent AND NOT used_by_model) AS checklists_used_agent_only,
  COUNTIF(used_by_model AND NOT used_by_agent) AS checklists_used_model_only,
  COUNTIF(completion_status = 'fully_completed')
    AS checklists_fully_completed,
  COUNTIF(completion_status = 'partially_completed')
    AS checklists_partially_completed,
  COUNTIF(completion_status = 'not_used') AS checklists_not_used,
  SUM(items_logged) AS checklist_items_logged,
  SUM(items_ticked_any) AS checklist_items_ticked_any,
  SUM(items_ticked_by_agent) AS checklist_items_ticked_by_agent,
  SUM(items_ticked_by_model) AS checklist_items_ticked_by_model
FROM checklist_instance
GROUP BY
  reporting_date,
  user_id,
  conversation_id;


-- =============================================================================
-- BLOCK 7 — Roll checklist types to agent/day and create the nested array.
-- Aggregating before ARRAY_AGG prevents item rows multiplying checklist counts.
-- =============================================================================
CREATE TEMP TABLE checklist_by_agent_day AS
WITH checklist_type_day AS (
  SELECT
    reporting_date,
    user_id,
    checklist_id,
    ANY_VALUE(checklist_name) AS checklist_name,
    MAX(configured_items) AS configured_items,
    COUNT(*) AS presentations,
    SUM(trigger_events) AS trigger_events,
    COUNT(DISTINCT conversation_id) AS conversations_presented,
    COUNTIF(used_any) AS used,
    COUNTIF(used_by_agent) AS used_by_agent,
    COUNTIF(used_by_model) AS used_by_model,
    COUNTIF(used_by_agent AND used_by_model) AS used_by_both,
    COUNTIF(used_by_agent AND NOT used_by_model) AS used_agent_only,
    COUNTIF(used_by_model AND NOT used_by_agent) AS used_model_only,
    COUNTIF(completion_status = 'fully_completed') AS fully_completed,
    COUNTIF(completion_status = 'partially_completed') AS partially_completed,
    COUNTIF(completion_status = 'not_used') AS not_used,
  COUNTIF(fact_finalized) AS fact_finalized,
    SUM(items_logged) AS items_logged,
    SUM(items_ticked_any) AS items_ticked_any,
    SUM(items_ticked_by_agent) AS items_ticked_by_agent,
    SUM(items_ticked_by_model) AS items_ticked_by_model,
    STRING_AGG(DISTINCT trigger_types ORDER BY trigger_types) AS trigger_types
  FROM checklist_instance
  GROUP BY
    reporting_date,
    user_id,
    checklist_id
)

SELECT
  reporting_date,
  user_id,
  SUM(presentations) AS checklists_presented,
  SUM(trigger_events) AS checklist_trigger_events,
  SUM(used) AS checklists_used,
  SUM(used_by_agent) AS checklists_used_by_agent,
  SUM(used_by_model) AS checklists_used_by_model,
  SUM(used_by_both) AS checklists_used_by_both,
  SUM(used_agent_only) AS checklists_used_agent_only,
  SUM(used_model_only) AS checklists_used_model_only,
  SUM(fully_completed) AS checklists_fully_completed,
  SUM(partially_completed) AS checklists_partially_completed,
  SUM(not_used) AS checklists_not_used,
  SUM(fact_finalized) AS checklists_fact_finalized,
  SUM(items_logged) AS checklist_items_logged,
  SUM(items_ticked_any) AS checklist_items_ticked_any,
  SUM(items_ticked_by_agent) AS checklist_items_ticked_by_agent,
  SUM(items_ticked_by_model) AS checklist_items_ticked_by_model,
  COUNT(*) AS distinct_checklist_types_presented,
  ARRAY_AGG(
    STRUCT(
      checklist_id,
      checklist_name,
      configured_items,
      presentations,
      conversations_presented,
      used,
      used_by_agent,
      used_by_model,
      used_by_both,
      used_agent_only,
      used_model_only,
      fully_completed,
      partially_completed,
      not_used,
      fact_finalized,
      items_logged,
      items_ticked_any,
      items_ticked_by_agent,
      items_ticked_by_model,
      trigger_types
    )
    ORDER BY presentations DESC, checklist_name
  ) AS checklists
FROM checklist_type_day
GROUP BY
  reporting_date,
  user_id;


-- =============================================================================
-- BLOCK 8 — Roll contacts and performance to one agent/day.
-- Classifying usage at contact grain keeps mixed-use days and comparisons valid.
-- The daily team is the team on the agent's first transaction of that day.
-- =============================================================================
CREATE TEMP TABLE conversation_by_agent_day AS
SELECT
  c.reporting_date,
  c.user_id,
  -- Select the team at the start of the first transaction. team_ids preserves
  -- any exceptional mid-day team change without creating a second agent-day.
  ARRAY_AGG(
    c.team_id IGNORE NULLS
    ORDER BY c.contact_start ASC
    LIMIT 1
  )[SAFE_OFFSET(0)] AS team_id,
  ARRAY_AGG(DISTINCT c.team_id IGNORE NULLS ORDER BY c.team_id) AS team_ids,
  COUNT(DISTINCT c.conversation_id) AS distinct_conversations_handled,
  COUNTIF(c.media_type = 'voice') AS voice_conversations_handled,
  SUM(c.source_segment_rows) AS source_segment_rows,
  SUM(c.handle_time_seconds) AS total_handle_time_seconds,
  SUM(c.talk_time_seconds) AS total_talk_time_seconds,
  SUM(c.hold_time_seconds) AS total_hold_time_seconds,
  SUM(c.acw_time_seconds) AS total_acw_time_seconds,
  COUNTIF(COALESCE(k.checklists_presented, 0) > 0)
    AS conversations_with_checklist_presented,
  COUNTIF(COALESCE(k.checklists_used, 0) > 0)
    AS conversations_with_checklist_used,
  COUNTIF(COALESCE(k.checklists_used, 0) = 0)
    AS conversations_without_checklist_used,
  SUM(
    IF(COALESCE(k.checklists_used, 0) > 0, c.handle_time_seconds, 0)
  ) AS handle_time_with_checklist_seconds,
  SUM(
    IF(COALESCE(k.checklists_used, 0) = 0, c.handle_time_seconds, 0)
  ) AS handle_time_without_checklist_seconds,
  SUM(
    IF(COALESCE(k.checklists_used, 0) > 0, c.talk_time_seconds, 0)
  ) AS talk_time_with_checklist_seconds,
  SUM(
    IF(COALESCE(k.checklists_used, 0) = 0, c.talk_time_seconds, 0)
  ) AS talk_time_without_checklist_seconds,
  SUM(
    IF(COALESCE(k.checklists_used, 0) > 0, c.hold_time_seconds, 0)
  ) AS hold_time_with_checklist_seconds,
  SUM(
    IF(COALESCE(k.checklists_used, 0) = 0, c.hold_time_seconds, 0)
  ) AS hold_time_without_checklist_seconds,
  SUM(
    IF(COALESCE(k.checklists_used, 0) > 0, c.acw_time_seconds, 0)
  ) AS acw_time_with_checklist_seconds,
  SUM(
    IF(COALESCE(k.checklists_used, 0) = 0, c.acw_time_seconds, 0)
  ) AS acw_time_without_checklist_seconds
FROM agent_contact AS c
LEFT JOIN checklist_by_contact AS k
  ON k.reporting_date = c.reporting_date
  AND k.user_id = c.user_id
  AND k.conversation_id = c.conversation_id
GROUP BY
  c.reporting_date,
  c.user_id;


-- =============================================================================
-- BLOCK 9 — Publish the partitioned, clustered one-agent-per-day mart.
-- In Looker, calculate rolled-up rates as SUM(numerator) / SUM(denominator).
-- =============================================================================
CREATE OR REPLACE TABLE
  `your_project.your_reporting_dataset.rpt_checklist_agent_day`
PARTITION BY reporting_date
CLUSTER BY team_id, user_id AS
SELECT
  -- Agent/day identity
  c.reporting_date,
  c.user_id,
  c.team_id,
  c.team_ids,

  -- Conversation volume and performance
  c.distinct_conversations_handled,
  c.voice_conversations_handled,
  c.source_segment_rows,
  c.total_handle_time_seconds,
  c.total_talk_time_seconds,
  c.total_hold_time_seconds,
  c.total_acw_time_seconds,
  SAFE_DIVIDE(
    c.total_handle_time_seconds,
    c.distinct_conversations_handled
  ) AS aht_seconds,
  SAFE_DIVIDE(
    c.total_talk_time_seconds,
    c.distinct_conversations_handled
  ) AS avg_talk_time_seconds,
  SAFE_DIVIDE(
    c.total_hold_time_seconds,
    c.distinct_conversations_handled
  ) AS avg_hold_time_seconds,
  SAFE_DIVIDE(
    c.total_acw_time_seconds,
    c.distinct_conversations_handled
  ) AS avg_acw_seconds,

  -- Checklist presentation and adoption
  COALESCE(k.checklists_presented, 0) AS checklists_presented,
  COALESCE(k.checklist_trigger_events, 0) AS checklist_trigger_events,
  COALESCE(k.checklists_used, 0) AS checklists_used,
  COALESCE(k.checklists_used_by_agent, 0) AS checklists_used_by_agent,
  COALESCE(k.checklists_used_by_model, 0) AS checklists_used_by_model,
  COALESCE(k.checklists_used_by_both, 0) AS checklists_used_by_both,
  COALESCE(k.checklists_used_agent_only, 0)
    AS checklists_used_agent_only,
  COALESCE(k.checklists_used_model_only, 0)
    AS checklists_used_model_only,
  COALESCE(k.checklists_fully_completed, 0)
    AS checklists_fully_completed,
  COALESCE(k.checklists_partially_completed, 0)
    AS checklists_partially_completed,
  COALESCE(k.checklists_not_used, 0) AS checklists_not_used,
  COALESCE(k.checklists_fact_finalized, 0) AS checklists_fact_finalized,
  COALESCE(k.distinct_checklist_types_presented, 0)
    AS distinct_checklist_types_presented,
  COALESCE(k.checklist_items_logged, 0) AS checklist_items_logged,
  COALESCE(k.checklist_items_ticked_any, 0)
    AS checklist_items_ticked_any,
  COALESCE(k.checklist_items_ticked_by_agent, 0)
    AS checklist_items_ticked_by_agent,
  COALESCE(k.checklist_items_ticked_by_model, 0)
    AS checklist_items_ticked_by_model,
  IF(COALESCE(k.checklists_presented, 0) > 0, 'Yes', 'No')
    AS checklist_presented_flag,
  IF(COALESCE(k.checklists_used, 0) > 0, 'Yes', 'No')
    AS checklist_used_flag,

  -- Contact-level checklist adoption
  c.conversations_with_checklist_presented,
  c.conversations_with_checklist_used,
  c.conversations_without_checklist_used,
  SAFE_DIVIDE(
    c.conversations_with_checklist_presented,
    c.distinct_conversations_handled
  ) AS checklist_presentation_rate,
  SAFE_DIVIDE(
    c.conversations_with_checklist_used,
    c.distinct_conversations_handled
  ) AS checklist_contact_adoption_rate,
  SAFE_DIVIDE(
    k.checklists_used,
    k.checklists_presented
  ) AS checklist_usage_rate,
  SAFE_DIVIDE(
    k.checklists_fully_completed,
    k.checklists_presented
  ) AS checklist_completion_rate,
  SAFE_DIVIDE(
    k.checklists_partially_completed,
    k.checklists_presented
  ) AS checklist_partial_completion_rate,
  SAFE_DIVIDE(
    k.checklists_not_used,
    k.checklists_presented
  ) AS checklist_not_used_rate,

  -- Operational comparison: contacts with checklist usage vs without usage
  c.handle_time_with_checklist_seconds,
  c.handle_time_without_checklist_seconds,
  c.talk_time_with_checklist_seconds,
  c.talk_time_without_checklist_seconds,
  c.hold_time_with_checklist_seconds,
  c.hold_time_without_checklist_seconds,
  c.acw_time_with_checklist_seconds,
  c.acw_time_without_checklist_seconds,
  SAFE_DIVIDE(
    c.handle_time_with_checklist_seconds,
    c.conversations_with_checklist_used
  ) AS aht_with_checklist_seconds,
  SAFE_DIVIDE(
    c.handle_time_without_checklist_seconds,
    c.conversations_without_checklist_used
  ) AS aht_without_checklist_seconds,
  SAFE_DIVIDE(
    c.hold_time_with_checklist_seconds,
    c.conversations_with_checklist_used
  ) AS avg_hold_with_checklist_seconds,
  SAFE_DIVIDE(
    c.hold_time_without_checklist_seconds,
    c.conversations_without_checklist_used
  ) AS avg_hold_without_checklist_seconds,
  SAFE_DIVIDE(
    c.acw_time_with_checklist_seconds,
    c.conversations_with_checklist_used
  ) AS avg_acw_with_checklist_seconds,
  SAFE_DIVIDE(
    c.acw_time_without_checklist_seconds,
    c.conversations_without_checklist_used
  ) AS avg_acw_without_checklist_seconds,

  -- Nested checklist-type detail for drill-down in Looker
  COALESCE(k.checklists, []) AS checklists,
  ARRAY_TO_STRING(
    ARRAY(
      SELECT checklist.checklist_name
      FROM UNNEST(COALESCE(k.checklists, [])) AS checklist
    ),
    ' | '
  ) AS checklist_names,

  -- Build lineage
  start_date AS report_window_start,
  end_date AS report_window_end,
  CURRENT_TIMESTAMP() AS built_at
FROM conversation_by_agent_day AS c
LEFT JOIN checklist_by_agent_day AS k
  USING (reporting_date, user_id);
