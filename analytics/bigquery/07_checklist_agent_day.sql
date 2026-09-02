-- #############################################################################
-- CHECKLIST ADOPTION AND PERFORMANCE — AGENT-DAY MART
--
-- FINAL GRAIN
--   Exactly one row per reporting_date + user_id.
--
-- WHAT THE FINAL ROW CONTAINS
--   * Distinct conversations handled by the agent that day
--   * Total handle, talk, hold and ACW seconds
--   * Checklists presented and used
--   * Separate checklist usage by agent ticks and model ticks
--   * Fully completed, partially completed and not-used checklist instances
--   * Contacts with / without checklist usage
--   * Handle / talk / hold / ACW totals split by checklist usage
--   * A nested ARRAY of checklist types presented to the agent that day
--
-- SOURCE TABLES — EXACT NAMES/COLUMNS FROM THE SUPPLIED EXTRACTS
--   CONVERSATIONS_SEGMENT_FACT
--   AGENT_CHECKLISTS
--   AGENT_CHECKLIST_ITEMS
--   AGENT_CHECKLIST_TRIGGER_FACT
--   AGENT_CHECKLIST_ITEM_FACT
--
-- IMPORTANT SOURCE INTERPRETATION
--   AGENT_CHECKLIST_ITEMS is checklist-item metadata. It does not prove that a
--   checklist was shown to an agent. AGENT_CHECKLIST_FACT would normally be the
--   presentation source, but no extract/schema was supplied for it. Therefore,
--   this model uses one deduplicated AGENT_CHECKLIST_TRIGGER_FACT instance as
--   one checklist presented. If AGENT_CHECKLIST_FACT becomes available, only
--   Block 3 needs to be replaced.
--
-- STAFF
--   The focused checklist mart uses TEAM_ID from CONVERSATIONS_SEGMENT_FACT,
--   which is enough for team adoption reporting and avoids multiplying rows.
--   customer_data.staff_list is deliberately not joined here because its exact
--   monthly date column was not supplied. Joining its 12 annual rows on USER_ID
--   alone would multiply all metrics by 12. Add staff enrichment only after the
--   exact month-key column is confirmed, joining USER_ID + reporting month.
--
-- BIGQUERY SETUP
--   * Set the query's default dataset to the dataset containing the five source
--     tables above.
--   * Replace your_project.your_reporting_dataset with the output dataset.
--   * Durations are stored in seconds.
-- #############################################################################


-- =============================================================================
-- BLOCK 0 — Reporting window and scan boundaries
--
-- On 15 August 2026:
--   start_date = 2026-05-01
--   end_date   = 2026-08-14
--
-- Timestamp/epoch bounds let BigQuery prune source partitions without relying
-- solely on DATE(column), which is generally more expensive.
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

-- Widen by one day so contacts crossing midnight are still available for joins.
SET scan_start_ts = TIMESTAMP(DATE_SUB(start_date, INTERVAL 1 DAY), reporting_timezone);
SET scan_end_ts = TIMESTAMP(DATE_ADD(end_date, INTERVAL 2 DAY), reporting_timezone);
SET scan_start_epoch = UNIX_SECONDS(scan_start_ts);
SET scan_end_epoch = UNIX_SECONDS(scan_end_ts);


-- =============================================================================
-- BLOCK 1 — Latest checklist and configured-item metadata
--
-- Both metadata tables can contain historical versions. QUALIFY reduces each
-- business key before it joins a fact table, preventing many-to-many fan-out.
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
-- BLOCK 2 — Collapse sessional conversation segments to agent contacts
--
-- Required contact grain:
--   user_id + conversation_id
-- Reporting date is the date of the agent's first segment on that contact.
--
-- A conversation may have several rows for one agent because the source is a
-- segment/session fact. The supplied extract mostly repeats the session-level
-- timer values across those rows. MAX therefore keeps one set of timers for the
-- distinct agent/contact and avoids inflating performance by summing duplicates.
--
-- If a conversation transfers to a second agent, each USER_ID receives its own
-- contact row, which is correct for agent-level reporting.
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
    ORDER BY segment_end DESC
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
-- BLOCK 3 — Deduplicate checklist presentations
--
-- Presentation grain:
--   user_id + conversation_id + session_id + checklist_id
--
-- Trigger rows are used as the presentation proxy because the schema/extract
-- for AGENT_CHECKLIST_FACT was not supplied. Duplicate ingestions/retriggers of
-- the same instance collapse to one presentation; trigger_events keeps the raw
-- trigger volume for diagnostics.
--
-- Only presentations tied to a contact handled by the same user are retained.
-- This makes the final result conversation-led and guarantees checklist usage
-- is attributed to the correct agent-day.
-- =============================================================================
CREATE TEMP TABLE checklist_presentation AS
WITH filtered_triggers AS (
  SELECT
    USER_ID AS user_id,
    CONVERSATION_ID AS conversation_id,
    SESSION_ID AS session_id,
    CHECKLIST_ID AS checklist_id,
    TRIGGER_TYPE AS trigger_type,
    TRIGGER_DATE AS trigger_date
  FROM `AGENT_CHECKLIST_TRIGGER_FACT`
  WHERE TRIGGER_DATE >= scan_start_ts
    AND TRIGGER_DATE < scan_end_ts
    AND USER_ID IS NOT NULL
    AND CONVERSATION_ID IS NOT NULL
    AND CHECKLIST_ID IS NOT NULL
)

SELECT
  c.reporting_date,
  t.user_id,
  t.conversation_id,
  t.session_id,
  t.checklist_id,
  COUNT(*) AS trigger_events,
  MIN(t.trigger_date) AS presented_at,
  STRING_AGG(
    DISTINCT COALESCE(t.trigger_type, '(unknown)')
    ORDER BY COALESCE(t.trigger_type, '(unknown)')
  ) AS trigger_types
FROM filtered_triggers AS t
INNER JOIN agent_contact AS c
  ON c.user_id = t.user_id
  AND c.conversation_id = t.conversation_id
GROUP BY
  c.reporting_date,
  t.user_id,
  t.conversation_id,
  t.session_id,
  t.checklist_id;


-- =============================================================================
-- BLOCK 4 — Latest state of every checklist item
--
-- Item grain:
--   user_id + conversation_id + session_id + checklist_id + checklist_item_id
--
-- The fact may be reloaded after a tick changes. ROW_NUMBER keeps the most
-- recent state so one item can never be counted more than once.
--
-- Usage definitions:
--   used_by_agent = STATE_FROM_AGENT = 'Ticked'
--   used_by_model = STATE_FROM_MODEL = 'Ticked'
--   used_any      = either source is ticked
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
-- BLOCK 5 — One row per presented checklist instance
--
-- LEFT JOIN starts from presentations: item activity cannot create a checklist
-- presentation that did not occur.
--
-- A checklist is "used" when at least one item was ticked by the agent or model.
-- Agent/model usage counts intentionally overlap when both ticked items on the
-- same instance. Exclusive agent-only/model-only/both fields are also supplied.
--
-- Completion uses items logged for that presented instance:
--   fully_completed     all logged items are ticked by agent or model
--   partially_completed some but not all logged items are ticked
--   not_used            no item is ticked (including no item rows)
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
    CONCAT('(unknown checklist ', p.checklist_id, ')')
  ) AS checklist_name,
  p.trigger_events,
  p.trigger_types,
  p.presented_at,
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
  p.trigger_events,
  p.trigger_types,
  p.presented_at,
  m.configured_items,
  m.configured_important_items,
  m.configured_automated_items;


-- =============================================================================
-- BLOCK 6 — Checklist activity at contact grain
--
-- Joining this to agent_contact remains one-to-one. The performance split then
-- compares contacts where a checklist was actually used with contacts where it
-- was not used, including contacts where no checklist was presented.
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
-- BLOCK 7 — Daily nested checklist list
--
-- First aggregate each checklist type for the user/day. Then ARRAY_AGG those
-- already-aggregated rows. This prevents checklist counts from being multiplied
-- by item rows and gives Looker a compact nested dimension for drill-down.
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
-- BLOCK 8 — Conversation and performance totals at agent-day grain
--
-- Checklist use is evaluated at contact grain before this aggregation. This is
-- essential: an agent can use a checklist on some contacts and not others on
-- the same day. The with/without performance fields remain additive in Looker.
-- =============================================================================
CREATE TEMP TABLE conversation_by_agent_day AS
SELECT
  c.reporting_date,
  c.user_id,
  ARRAY_AGG(
    c.team_id IGNORE NULLS
    ORDER BY c.contact_end DESC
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
-- BLOCK 9 — Publish the one-agent-per-day checklist mart
--
-- The table is partitioned by date and clustered by TEAM_ID + USER_ID, matching
-- the main Looker filters. Every count/time is additive. Rates are included for
-- one agent-day inspection, but Looker must calculate team/period rates as:
--   SUM(numerator) / SUM(denominator)
-- rather than AVG(the daily rate).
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


-- =============================================================================
-- BLOCK 10 — Fail-fast quality checks
--
-- These assertions stop a scheduled run if the grain or arithmetic is broken.
-- =============================================================================
ASSERT (
  SELECT COUNT(*) = 0
  FROM (
    SELECT
      reporting_date,
      user_id
    FROM `your_project.your_reporting_dataset.rpt_checklist_agent_day`
    GROUP BY
      reporting_date,
      user_id
    HAVING COUNT(*) > 1
  )
) AS 'FAIL: final output is not one row per agent per day';

ASSERT (
  SELECT COUNTIF(
    checklists_used > checklists_presented
    OR checklists_fully_completed
      + checklists_partially_completed
      + checklists_not_used
      != checklists_presented
  ) = 0
  FROM `your_project.your_reporting_dataset.rpt_checklist_agent_day`
) AS 'FAIL: checklist usage/completion counts do not reconcile';

ASSERT (
  SELECT COUNTIF(
    conversations_with_checklist_used
      + conversations_without_checklist_used
      != distinct_conversations_handled
    OR handle_time_with_checklist_seconds
      + handle_time_without_checklist_seconds
      != total_handle_time_seconds
    OR hold_time_with_checklist_seconds
      + hold_time_without_checklist_seconds
      != total_hold_time_seconds
    OR acw_time_with_checklist_seconds
      + acw_time_without_checklist_seconds
      != total_acw_time_seconds
  ) = 0
  FROM `your_project.your_reporting_dataset.rpt_checklist_agent_day`
) AS 'FAIL: with/without checklist performance does not reconcile';

ASSERT (
  SELECT COUNTIF(
    nested_presented != checklists_presented
    OR nested_used != checklists_used
  ) = 0
  FROM (
    SELECT
      checklists_presented,
      checklists_used,
      (
        SELECT COALESCE(SUM(checklist.presentations), 0)
        FROM UNNEST(checklists) AS checklist
      ) AS nested_presented,
      (
        SELECT COALESCE(SUM(checklist.used), 0)
        FROM UNNEST(checklists) AS checklist
      ) AS nested_used
    FROM `your_project.your_reporting_dataset.rpt_checklist_agent_day`
  )
) AS 'FAIL: nested checklist totals do not match flat measures';


-- =============================================================================
-- BLOCK 11 — Run summary
--
-- Returns one summary row in the BigQuery job log after a successful build.
-- =============================================================================
SELECT
  MIN(reporting_date) AS minimum_reporting_date,
  MAX(reporting_date) AS maximum_reporting_date,
  COUNT(*) AS agent_day_rows,
  COUNT(DISTINCT user_id) AS distinct_agents,
  SUM(distinct_conversations_handled) AS distinct_agent_conversations,
  SUM(checklists_presented) AS checklists_presented,
  SUM(checklists_used) AS checklists_used,
  SUM(checklists_used_by_agent) AS checklists_used_by_agent,
  SUM(checklists_used_by_model) AS checklists_used_by_model,
  SUM(checklists_fully_completed) AS checklists_fully_completed,
  SUM(checklists_partially_completed) AS checklists_partially_completed,
  SUM(checklists_not_used) AS checklists_not_used,
  SAFE_DIVIDE(
    SUM(checklists_used),
    SUM(checklists_presented)
  ) AS checklist_usage_rate,
  SAFE_DIVIDE(
    SUM(total_handle_time_seconds),
    SUM(distinct_conversations_handled)
  ) AS aht_seconds,
  SAFE_DIVIDE(
    SUM(handle_time_with_checklist_seconds),
    SUM(conversations_with_checklist_used)
  ) AS aht_with_checklist_seconds,
  SAFE_DIVIDE(
    SUM(handle_time_without_checklist_seconds),
    SUM(conversations_without_checklist_used)
  ) AS aht_without_checklist_seconds
FROM `your_project.your_reporting_dataset.rpt_checklist_agent_day`;
