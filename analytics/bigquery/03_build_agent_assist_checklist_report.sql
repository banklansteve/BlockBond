-- #############################################################################
-- Agent Assist & Checklist reporting build
--
-- WHAT THIS SCRIPT PRODUCES
--   1. int_agent_ai_contact                      one row per agent per contact
--   2. rpt_agent_assist_checklist_agent_day      one row per agent per day
--
--   The contact table is the audit / drill-down layer and is what allows the
--   report to be filtered by queue, call type and journey without breaking the
--   agent-per-day grain of the mart. The mart is what Looker points at.
--
-- HOW IT IS ORGANISED
--   The script runs as one BigQuery script. Each numbered block builds one
--   TEMP table so every stage is materialised once and reused, instead of the
--   same logic being re-evaluated inside a long chain of CTEs. CTEs are still
--   used inside a block where the steps belong to the same piece of logic
--   (for example dedupe then aggregate).
--
--   Block 0  reporting window variables
--   Block 1  checklist dimension (latest version per checklist)
--   Block 2  staff dimension
--   Block 3  agent contacts   - dedupe the sessional segment fact
--   Block 4  knowledge events - Agent Assist articles presented / clicked
--   Block 5  checklist instances - launched, ticked, completion status
--   Block 6  contact-grain roll-up  -> int_agent_ai_contact
--   Block 7  agent-day spine + nested arrays
--   Block 8  agent-day mart         -> rpt_agent_assist_checklist_agent_day
--
-- GRAIN RULES (the two that matter most)
--   CONVERSATIONS_SEGMENT_FACT is sessional: one conversation can appear many
--   times for the same agent (hold, consult, transfer back). Genesys repeats
--   the session-level timers on every segment of a session, so the script
--   collapses segments to distinct timer sets per agent per conversation
--   (Block 3). That produces one agent session per contact, counts a contact
--   once, and still adds the timers up when an agent genuinely handled the
--   same customer twice.
--
--   A checklist instance is one checklist per agent per contact (Block 5).
--   Re-triggers of the same checklist are counted separately as trigger events
--   so a re-fire never inflates completion rates.
--
-- SOURCE TABLES (exact names from the warehouse extracts)
--   CONVERSATIONS_SEGMENT_FACT     agent participation, talk / hold / ACW / AHT
--   AGENT_CHECKLISTS               checklist names (versioned)
--   AGENT_CHECKLIST_ITEMS          configured items per checklist (versioned)
--   AGENT_CHECKLIST_ITEM_FACT      items ticked / unticked during a contact
--   AGENT_CHECKLIST_TRIGGER_FACT   when and why a checklist was launched
--   AGENT_CHECKLIST_FACT           listed in the original brief; no extract was
--                                  supplied, so launches come from the trigger
--                                  fact, whose columns we do have
--   customer_data.staff_list       one row per agent per month
--
-- The Genesys tables are referenced by those names. Set the scheduled query's
-- default dataset to the warehouse dataset that holds them. Staff is fully
-- qualified because it lives in customer_data. The reporting dataset is still
-- a placeholder because one does not exist yet.
--
--   Replace  your_project.your_reporting_dataset  (outputs + contract views)
--   Run 01 and 02 first. All durations are seconds.
-- #############################################################################


-- =============================================================================
-- BLOCK 0 - Reporting window
--
-- Defaults give a rolling "start of the month three months back, up to
-- yesterday" window, e.g. run on 15 Aug 2026 -> 2026-05-01 to 2026-08-14.
-- Override the two SET statements for a backfill or a fixed period.
--
-- window_start_ts / window_end_ts are the same window expressed as timestamps
-- so the source scans can be pruned on the partition column directly, and are
-- widened by a day on each side because a contact can start on one day and be
-- handled on the next.
-- =============================================================================
DECLARE reporting_timezone STRING DEFAULT 'Europe/London';

DECLARE report_today DATE;
DECLARE start_date   DATE;
DECLARE end_date     DATE;
DECLARE window_start_ts TIMESTAMP;
DECLARE window_end_ts   TIMESTAMP;

SET report_today = DATE(CURRENT_TIMESTAMP(), reporting_timezone);

-- Reporting period: first day of the month three months ago .. yesterday
SET end_date   = DATE_SUB(report_today, INTERVAL 1 DAY);
SET start_date = DATE_TRUNC(DATE_SUB(report_today, INTERVAL 3 MONTH), MONTH);

-- Fixed-period example (uncomment to backfill a specific range):
-- SET start_date = DATE '2026-05-01';
-- SET end_date   = DATE '2026-08-14';

SET window_start_ts = TIMESTAMP(DATE_SUB(start_date, INTERVAL 1 DAY), reporting_timezone);
SET window_end_ts   = TIMESTAMP(DATE_ADD(end_date, INTERVAL 2 DAY), reporting_timezone);


-- =============================================================================
-- BLOCK 1 - Checklist dimension
--
-- AGENT_CHECKLISTS holds a row per checklist version, so the same
-- CHECKLIST_ID appears several times with different names. Only the latest
-- version is kept, otherwise joining the fact would fan out and double count.
-- AGENT_CHECKLIST_ITEMS gives how many items the checklist is configured with,
-- which is the alternative completion denominator (see Block 5).
-- =============================================================================
CREATE TEMP TABLE dim_checklist AS
WITH latest_checklist AS (
  -- Latest version of each checklist. AGENT_CHECKLISTS is SCD-style: the same
  -- CHECKLIST_ID appears with several CHECKLIST_NAME / LAST_MODIFIED values.
  SELECT
    CHECKLIST_ID,
    CHECKLIST_NAME,
    LANGUAGE
  FROM `AGENT_CHECKLISTS`
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY CHECKLIST_ID
    ORDER BY LAST_MODIFIED DESC, DATE_MODIFIED DESC
  ) = 1
),

latest_item AS (
  -- Latest version of each configured item on AGENT_CHECKLIST_ITEMS
  SELECT
    CHECKLIST_ID,
    CHECKLIST_ITEM_ID,
    LOWER(CAST(IMPORTANT AS STRING)) IN ('true', '1', 'yes') AS is_important
  FROM `AGENT_CHECKLIST_ITEMS`
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY CHECKLIST_ID, CHECKLIST_ITEM_ID
    ORDER BY LAST_MODIFIED DESC
  ) = 1
),

configured_items AS (
  SELECT
    CHECKLIST_ID,
    COUNT(*) AS items_configured,
    COUNTIF(is_important) AS important_items_configured
  FROM latest_item
  GROUP BY CHECKLIST_ID
)

SELECT
  c.CHECKLIST_ID AS checklist_id,
  COALESCE(c.CHECKLIST_NAME, CONCAT('(unnamed checklist ', c.CHECKLIST_ID, ')')) AS checklist_name,
  c.LANGUAGE AS language,
  COALESCE(i.items_configured, 0) AS items_configured,
  COALESCE(i.important_items_configured, 0) AS important_items_configured
FROM latest_checklist AS c
LEFT JOIN configured_items AS i
  ON i.CHECKLIST_ID = c.CHECKLIST_ID;


-- =============================================================================
-- BLOCK 2 - Staff dimension  (customer_data.staff_list)
--
-- staff_list has one row per agent per month, so a year-long scan returns 12
-- rows per agent. Joining it raw onto contacts would multiply every metric by
-- 12. This block:
--   1. Restricts to months that overlap the reporting window
--   2. Keeps one row per user_id per calendar month
--   3. Exposes staff_month so Block 8 can join on user_id AND month
--
-- Columns used (as supplied): user_id, name, login_id, department, team_id, site.
-- month_date is the month-key column (DATE, first of the month). If that column
-- is named month, calendar_month, year_month or snapshot_date, change the
-- DATE(month_date) expression below - nowhere else.
-- =============================================================================
CREATE TEMP TABLE dim_staff AS
SELECT
  user_id,
  name AS agent_name,
  login_id,
  department,
  team_id,
  site,
  DATE_TRUNC(DATE(month_date), MONTH) AS staff_month
FROM `customer_data.staff_list`
WHERE user_id IS NOT NULL
  AND DATE_TRUNC(DATE(month_date), MONTH)
        BETWEEN DATE_TRUNC(start_date, MONTH)
            AND DATE_TRUNC(end_date, MONTH)
QUALIFY ROW_NUMBER() OVER (
  PARTITION BY user_id, DATE_TRUNC(DATE(month_date), MONTH)
  ORDER BY month_date DESC
) = 1;


-- =============================================================================
-- BLOCK 3 - Agent contacts (one agent session per customer contact)
--
-- Three steps, all part of the same de-duplication logic:
--   agent_segment   filter to agent participation inside the window
--   agent_session   collapse repeated segments to distinct timer sets
--   contact totals  sum the distinct sessions back to one row per contact
--
-- Why group by the timer columns: Genesys stamps the session-level timers on
-- every segment of that session. Segments of one session therefore share an
-- identical timer set and collapse to a single row, while a genuinely separate
-- session for the same agent and customer carries different timers and stays
-- separate. Taking MAX would silently drop the second session; taking SUM over
-- raw segments would multiply a single session by its segment count.
--
-- Segments with no timers at all (hold / consult legs) collapse into one row
-- that contributes zero, and are excluded from the session count.
-- =============================================================================
CREATE TEMP TABLE agent_contact AS
WITH agent_segment AS (
  -- Columns taken from CONVERSATIONS_SEGMENT_FACT exactly as they appear on
  -- the extract.
  SELECT
    f.CONVERSATION_ID AS conversation_id,
    f.USER_ID AS user_id,
    f.TEAM_ID AS team_id,
    LOWER(f.MEDIA_TYPE) AS media_type,
    DATE(f.SEGMENT_START, reporting_timezone) AS reporting_date,
    f.SEGMENT_START AS segment_start,
    f.SEGMENT_END AS segment_end,
    -- Timers arrive as blanks as well as NULLs; treat both as missing
    SAFE_CAST(NULLIF(TRIM(CAST(f.HANDLE_TIME AS STRING)), '') AS INT64) AS handle_time_seconds,
    SAFE_CAST(NULLIF(TRIM(CAST(f.TALK_TIME   AS STRING)), '') AS INT64) AS talk_time_seconds,
    SAFE_CAST(NULLIF(TRIM(CAST(f.HELD_TIME   AS STRING)), '') AS INT64) AS hold_time_seconds,
    SAFE_CAST(NULLIF(TRIM(CAST(f.ACW_TIME    AS STRING)), '') AS INT64) AS acw_time_seconds,
    NULLIF(TRIM(CAST(f.AGENT_ASSISTANT_ID AS STRING)), '') AS agent_assistant_id,
    -- KNOWLEDGE_BASEIDS is a delimited list when populated (empty in the extract)
    ARRAY(
      SELECT TRIM(kb)
      FROM UNNEST(SPLIT(COALESCE(CAST(f.KNOWLEDGE_BASEIDS AS STRING), ''), ',')) AS kb
      WHERE TRIM(kb) != ''
    ) AS knowledge_base_ids
  FROM `CONVERSATIONS_SEGMENT_FACT` AS f
  WHERE f.CONVERSATION_START >= window_start_ts
    AND f.CONVERSATION_START <  window_end_ts
    AND DATE(f.SEGMENT_START, reporting_timezone) BETWEEN start_date AND end_date
    AND LOWER(f.PURPOSE) = 'agent'
    AND f.USER_ID IS NOT NULL
    AND f.CONVERSATION_ID IS NOT NULL
),

agent_session AS (
  -- One row per distinct session timer set for an agent on a contact
  SELECT
    user_id,
    conversation_id,
    reporting_date,
    handle_time_seconds,
    talk_time_seconds,
    hold_time_seconds,
    acw_time_seconds,
    ANY_VALUE(team_id) AS team_id,
    ANY_VALUE(media_type) AS media_type,
    MIN(segment_start) AS session_start,
    MAX(segment_end) AS session_end,
    LOGICAL_OR(agent_assistant_id IS NOT NULL) AS has_agent_assistant,
    ARRAY_CONCAT_AGG(knowledge_base_ids) AS knowledge_base_ids
  FROM agent_segment
  GROUP BY
    user_id,
    conversation_id,
    reporting_date,
    handle_time_seconds,
    talk_time_seconds,
    hold_time_seconds,
    acw_time_seconds
),

contact_agents AS (
  -- More than one agent on a conversation means the contact was transferred or
  -- conferenced. Used as a customer-outcome style measure.
  SELECT
    conversation_id,
    COUNT(DISTINCT user_id) AS agent_count
  FROM agent_segment
  GROUP BY conversation_id
),

contact_totals AS (
  SELECT
    s.user_id,
    s.conversation_id,
    s.reporting_date,
    ANY_VALUE(s.team_id) AS team_id,
    ANY_VALUE(s.media_type) AS media_type,
    MIN(s.session_start) AS contact_start,
    MAX(s.session_end) AS contact_end,
    COUNTIF(s.handle_time_seconds IS NOT NULL) AS agent_sessions,
    SUM(COALESCE(s.handle_time_seconds, 0)) AS handle_time_seconds,
    SUM(COALESCE(s.talk_time_seconds,   0)) AS talk_time_seconds,
    SUM(COALESCE(s.hold_time_seconds,   0)) AS hold_time_seconds,
    SUM(COALESCE(s.acw_time_seconds,    0)) AS acw_time_seconds,
    LOGICAL_OR(s.has_agent_assistant) AS has_agent_assistant,
    ARRAY_CONCAT_AGG(s.knowledge_base_ids) AS knowledge_base_ids
  FROM agent_session AS s
  GROUP BY
    s.user_id,
    s.conversation_id,
    s.reporting_date
)

SELECT
  t.user_id,
  t.conversation_id,
  t.reporting_date,
  t.team_id,
  t.media_type,
  t.contact_start,
  t.contact_end,
  t.agent_sessions,
  t.handle_time_seconds,
  t.talk_time_seconds,
  t.hold_time_seconds,
  t.acw_time_seconds,
  t.has_agent_assistant,
  ARRAY(SELECT DISTINCT kb FROM UNNEST(t.knowledge_base_ids) AS kb) AS knowledge_base_ids,
  COALESCE(a.agent_count, 1) > 1 AS is_multi_agent_contact
FROM contact_totals AS t
LEFT JOIN contact_agents AS a
  ON a.conversation_id = t.conversation_id;


-- =============================================================================
-- BLOCK 3b - Contact date lookup
--
-- Checklist and knowledge facts carry their own timestamps. Where the contact
-- is known, its reporting date wins so every metric for one customer contact
-- lands on the same day even if the interaction crossed midnight. Kept as its
-- own small table so the later joins stay one-to-one.
-- =============================================================================
CREATE TEMP TABLE contact_date AS
SELECT
  user_id,
  conversation_id,
  MIN(reporting_date) AS reporting_date
FROM agent_contact
GROUP BY
  user_id,
  conversation_id;


-- =============================================================================
-- BLOCK 4 - Agent Assist knowledge events
--
-- Two sources, unioned so the report has a single path:
--   mapped events    the contract view - carries article name, click, utterance
--   segment fallback KNOWLEDGE_BASEIDS on the segment fact, which only proves
--                    a knowledge base was in play (presented, never clicked)
--
-- The fallback is skipped for any contact already covered by mapped events, so
-- the two sources can never double count the same contact.
-- =============================================================================
CREATE TEMP TABLE knowledge_event AS
WITH mapped_event AS (
  SELECT
    e.conversation_id,
    e.user_id,
    COALESCE(d.reporting_date, DATE(e.event_ts, reporting_timezone)) AS reporting_date,
    NULLIF(TRIM(e.knowledge_base_id), '') AS knowledge_base_id,
    NULLIF(TRIM(e.article_id), '')        AS article_id,
    NULLIF(TRIM(e.article_name), '')      AS article_name,
    NULLIF(TRIM(e.utterance_phrase), '')  AS utterance_phrase,
    COALESCE(e.is_presented, 0) AS is_presented,
    COALESCE(e.is_clicked, 0)   AS is_clicked
  FROM `your_project.your_reporting_dataset.vw_agent_assist_article_events` AS e
  LEFT JOIN contact_date AS d
    ON d.user_id = e.user_id
    AND d.conversation_id = e.conversation_id
  WHERE e.event_ts >= window_start_ts
    AND e.event_ts <  window_end_ts
    AND e.user_id IS NOT NULL
    AND COALESCE(d.reporting_date, DATE(e.event_ts, reporting_timezone)) BETWEEN start_date AND end_date
),

segment_fallback AS (
  SELECT DISTINCT
    c.conversation_id,
    c.user_id,
    c.reporting_date,
    kb AS knowledge_base_id,
    CAST(NULL AS STRING) AS article_id,
    CAST(NULL AS STRING) AS article_name,
    CAST(NULL AS STRING) AS utterance_phrase,
    1 AS is_presented,
    0 AS is_clicked
  FROM agent_contact AS c
  CROSS JOIN UNNEST(c.knowledge_base_ids) AS kb
  WHERE NOT EXISTS (
    SELECT 1
    FROM mapped_event AS m
    WHERE m.user_id = c.user_id
      AND m.conversation_id = c.conversation_id
  )
)

SELECT * FROM mapped_event
UNION ALL
SELECT * FROM segment_fallback;


-- =============================================================================
-- BLOCK 4b - Knowledge activity per contact
--
-- Contact grain, so the mart can compare handle time on contacts that used
-- Agent Assist against contacts that did not, even for an agent whose day was
-- a mix of both.
-- =============================================================================
CREATE TEMP TABLE knowledge_by_contact AS
SELECT
  user_id,
  conversation_id,
  reporting_date,
  SUM(is_presented) AS articles_presented,
  SUM(is_clicked)   AS articles_clicked,
  COUNT(DISTINCT COALESCE(article_id, article_name, knowledge_base_id)) AS distinct_articles
FROM knowledge_event
GROUP BY
  user_id,
  conversation_id,
  reporting_date;


-- =============================================================================
-- BLOCK 5 - Checklist instances
--
-- An instance is one checklist for one agent on one contact:
--   trigger rows  = the checklist was launched / presented (AGENT_CHECKLIST_FACT
--                   was not available, so the trigger fact is the launch source)
--   item rows     = the items ticked or left unticked during the conversation
--
-- FULL OUTER JOIN so a checklist counts as launched when only one side landed:
-- item activity with no trigger row still means the checklist was in use, and a
-- trigger with no item activity is a genuine abandonment.
--
-- Ticked means ticked by the agent OR by the model. The extracts show items the
-- model marked as Ticked while the agent column stayed Unticked, so counting the
-- agent column alone would understate completion. Both are also kept separately.
--
-- Completion is measured against the items actually logged for that instance,
-- with items_configured carried through so the stricter "against the whole
-- checklist" rate can be derived in Looker without rebuilding.
-- =============================================================================
CREATE TEMP TABLE checklist_instance AS
WITH checklist_trigger AS (
  -- Columns from AGENT_CHECKLIST_TRIGGER_FACT: CONVERSATION_ID, SESSION_ID,
  -- USER_ID, CHECKLIST_ID, TRIGGER_TYPE, TRIGGER_DATE.
  -- AGENT_CHECKLIST_FACT (checklist presented) was listed in the brief but was
  -- not in the extracts, so launches come from the trigger fact.
  SELECT
    t.CONVERSATION_ID AS conversation_id,
    t.USER_ID AS user_id,
    t.CHECKLIST_ID AS checklist_id,
    COALESCE(d.reporting_date, DATE(t.TRIGGER_DATE, reporting_timezone)) AS reporting_date,
    t.TRIGGER_TYPE AS trigger_type,
    t.TRIGGER_DATE AS trigger_date,
    t.SESSION_ID AS session_id
  FROM `AGENT_CHECKLIST_TRIGGER_FACT` AS t
  LEFT JOIN contact_date AS d
    ON d.user_id = t.USER_ID
    AND d.conversation_id = t.CONVERSATION_ID
  WHERE t.TRIGGER_DATE >= window_start_ts
    AND t.TRIGGER_DATE <  window_end_ts
    AND t.USER_ID IS NOT NULL
    AND t.CHECKLIST_ID IS NOT NULL
    AND COALESCE(d.reporting_date, DATE(t.TRIGGER_DATE, reporting_timezone)) BETWEEN start_date AND end_date
),

trigger_by_instance AS (
  -- Collapse re-triggers of the same checklist on the same contact, keeping the
  -- raw count so a re-fire is visible but never inflates completion rates
  SELECT
    user_id,
    conversation_id,
    checklist_id,
    ANY_VALUE(reporting_date) AS reporting_date,
    COUNT(*) AS trigger_events,
    MIN(trigger_date) AS first_trigger_ts,
    STRING_AGG(DISTINCT trigger_type ORDER BY trigger_type) AS trigger_types
  FROM checklist_trigger
  GROUP BY
    user_id,
    conversation_id,
    checklist_id
),

checklist_item AS (
  -- Columns from AGENT_CHECKLIST_ITEM_FACT: START_DATE_TIME_KEY,
  -- CONVERSATION_ID, SESSION_ID, USER_ID, CHECKLIST_ID, CHECKLIST_ITEM_ID,
  -- ITEM_NAME, STATE_FROM_AGENT, STATE_FROM_MODEL, IMPORTANT,
  -- LAST_MODIFIED_IN_ACW, DATE_LAST_MODIFIED_BY_AGENT.
  SELECT
    i.CONVERSATION_ID AS conversation_id,
    i.USER_ID AS user_id,
    i.CHECKLIST_ID AS checklist_id,
    i.CHECKLIST_ITEM_ID AS checklist_item_id,
    i.ITEM_NAME AS item_name,
    -- START_DATE_TIME_KEY is a unix timestamp in seconds
    TIMESTAMP_SECONDS(SAFE_CAST(i.START_DATE_TIME_KEY AS INT64)) AS item_ts,
    LOWER(CAST(i.IMPORTANT AS STRING)) IN ('true', '1', 'yes') AS is_important,
    LOWER(CAST(i.LAST_MODIFIED_IN_ACW AS STRING)) IN ('true', '1', 'yes') AS is_modified_in_acw,
    SAFE_CAST(i.DATE_LAST_MODIFIED_BY_AGENT AS TIMESTAMP) AS agent_modified_ts,
    LOWER(COALESCE(CAST(i.STATE_FROM_AGENT AS STRING), '')) = 'ticked' AS is_ticked_by_agent,
    LOWER(COALESCE(CAST(i.STATE_FROM_MODEL AS STRING), '')) = 'ticked' AS is_ticked_by_model
  FROM `AGENT_CHECKLIST_ITEM_FACT` AS i
  WHERE TIMESTAMP_SECONDS(SAFE_CAST(i.START_DATE_TIME_KEY AS INT64)) >= window_start_ts
    AND TIMESTAMP_SECONDS(SAFE_CAST(i.START_DATE_TIME_KEY AS INT64)) <  window_end_ts
    AND i.USER_ID IS NOT NULL
    AND i.CHECKLIST_ID IS NOT NULL
),

item_by_instance AS (
  SELECT
    i.user_id,
    i.conversation_id,
    i.checklist_id,
    COALESCE(d.reporting_date, DATE(MIN(i.item_ts), reporting_timezone)) AS reporting_date,
    COUNT(DISTINCT i.checklist_item_id) AS items_logged,
    COUNTIF(i.is_ticked_by_agent OR i.is_ticked_by_model) AS items_ticked,
    COUNTIF(i.is_ticked_by_agent) AS items_ticked_by_agent,
    COUNTIF(i.is_ticked_by_model) AS items_ticked_by_model,
    COUNTIF(i.is_important) AS important_items_logged,
    COUNTIF(i.is_important AND (i.is_ticked_by_agent OR i.is_ticked_by_model)) AS important_items_ticked,
    COUNTIF(i.is_modified_in_acw) AS items_modified_in_acw,
    -- Time the agent spent working the checklist, where the source records it
    COALESCE(
      TIMESTAMP_DIFF(MAX(i.agent_modified_ts), MIN(i.agent_modified_ts), SECOND),
      0
    ) AS checklist_time_spent_seconds
  FROM checklist_item AS i
  LEFT JOIN contact_date AS d
    ON d.user_id = i.user_id
    AND d.conversation_id = i.conversation_id
  GROUP BY
    i.user_id,
    i.conversation_id,
    i.checklist_id,
    d.reporting_date
)

SELECT
  COALESCE(t.user_id, i.user_id) AS user_id,
  COALESCE(t.conversation_id, i.conversation_id) AS conversation_id,
  COALESCE(t.checklist_id, i.checklist_id) AS checklist_id,
  COALESCE(t.reporting_date, i.reporting_date) AS reporting_date,
  COALESCE(c.checklist_name, CONCAT('(unknown checklist ', COALESCE(t.checklist_id, i.checklist_id), ')')) AS checklist_name,
  COALESCE(t.trigger_events, 0) AS trigger_events,
  t.trigger_types,
  t.first_trigger_ts,
  t.conversation_id IS NOT NULL AS was_triggered,
  COALESCE(i.items_logged, 0) AS items_logged,
  COALESCE(i.items_ticked, 0) AS items_ticked,
  COALESCE(i.items_ticked_by_agent, 0) AS items_ticked_by_agent,
  COALESCE(i.items_ticked_by_model, 0) AS items_ticked_by_model,
  COALESCE(i.important_items_logged, 0) AS important_items_logged,
  COALESCE(i.important_items_ticked, 0) AS important_items_ticked,
  COALESCE(i.items_modified_in_acw, 0) AS items_modified_in_acw,
  COALESCE(i.checklist_time_spent_seconds, 0) AS checklist_time_spent_seconds,
  COALESCE(c.items_configured, 0) AS items_configured,
  CASE
    WHEN COALESCE(i.items_logged, 0) > 0 AND i.items_ticked >= i.items_logged THEN 'fully_completed'
    WHEN COALESCE(i.items_ticked, 0) > 0                                      THEN 'partially_completed'
    ELSE 'abandoned'
  END AS completion_status
FROM trigger_by_instance AS t
FULL OUTER JOIN item_by_instance AS i
  ON  i.user_id         = t.user_id
  AND i.conversation_id = t.conversation_id
  AND i.checklist_id    = t.checklist_id
LEFT JOIN dim_checklist AS c
  ON c.checklist_id = COALESCE(t.checklist_id, i.checklist_id)
WHERE COALESCE(t.reporting_date, i.reporting_date) BETWEEN start_date AND end_date;


-- =============================================================================
-- BLOCK 5b - Checklist activity per contact
-- =============================================================================
CREATE TEMP TABLE checklist_by_contact AS
SELECT
  user_id,
  conversation_id,
  reporting_date,
  COUNT(*) AS checklists_launched,
  SUM(trigger_events) AS checklist_trigger_events,
  COUNTIF(completion_status = 'fully_completed')     AS checklists_fully_completed,
  COUNTIF(completion_status = 'partially_completed') AS checklists_partially_completed,
  COUNTIF(completion_status = 'abandoned')           AS checklists_abandoned,
  SUM(items_logged)     AS checklist_items_logged,
  SUM(items_ticked)     AS checklist_items_ticked,
  SUM(items_configured) AS checklist_items_configured,
  SUM(checklist_time_spent_seconds) AS checklist_time_spent_seconds
FROM checklist_instance
GROUP BY
  user_id,
  conversation_id,
  reporting_date;


-- =============================================================================
-- BLOCK 6 - Contact-grain output: int_agent_ai_contact
--
-- One row per agent per customer contact, carrying the AI usage flags next to
-- the performance timers. This is the table to use for anything that needs a
-- filter the agent-day grain cannot hold (queue, call type, journey) and for
-- validating the mart.
-- =============================================================================
CREATE OR REPLACE TABLE `your_project.your_reporting_dataset.int_agent_ai_contact`
PARTITION BY `date`
CLUSTER BY user_id, conversation_id
AS
SELECT
  c.reporting_date AS `date`,
  c.user_id,
  c.conversation_id,
  c.team_id,
  c.media_type,
  c.contact_start,
  c.contact_end,
  c.agent_sessions,

  -- Routing / journey attributes (NULL until vw_conversation_attributes is mapped)
  a.queue_name,
  a.call_type,
  a.journey,
  a.outcome,
  a.is_resolved,
  c.is_multi_agent_contact,

  -- Performance
  c.handle_time_seconds,
  c.talk_time_seconds,
  c.hold_time_seconds,
  c.acw_time_seconds,

  -- Agent Assist
  c.has_agent_assistant,
  COALESCE(k.articles_presented, 0) AS articles_presented,
  COALESCE(k.articles_clicked, 0)   AS articles_clicked,
  COALESCE(k.distinct_articles, 0)  AS distinct_articles,

  -- Checklists
  COALESCE(l.checklists_launched, 0)             AS checklists_launched,
  COALESCE(l.checklist_trigger_events, 0)        AS checklist_trigger_events,
  COALESCE(l.checklists_fully_completed, 0)      AS checklists_fully_completed,
  COALESCE(l.checklists_partially_completed, 0)  AS checklists_partially_completed,
  COALESCE(l.checklists_abandoned, 0)            AS checklists_abandoned,
  COALESCE(l.checklist_items_logged, 0)          AS checklist_items_logged,
  COALESCE(l.checklist_items_ticked, 0)          AS checklist_items_ticked,
  COALESCE(l.checklist_items_configured, 0)      AS checklist_items_configured,
  COALESCE(l.checklist_time_spent_seconds, 0)    AS checklist_time_spent_seconds,

  -- Usage flags. Agent Assist counts as used when an article was surfaced or
  -- opened; an assistant merely being configured is reported separately.
  COALESCE(k.articles_presented, 0) + COALESCE(k.articles_clicked, 0) > 0 AS used_agent_assist,
  COALESCE(k.articles_clicked, 0) > 0 AS clicked_agent_assist,
  COALESCE(l.checklists_launched, 0) > 0 AS used_checklist,
  (
    COALESCE(k.articles_presented, 0) + COALESCE(k.articles_clicked, 0) > 0
    OR COALESCE(l.checklists_launched, 0) > 0
  ) AS used_any_ai
FROM agent_contact AS c
LEFT JOIN knowledge_by_contact AS k
  ON  k.user_id         = c.user_id
  AND k.conversation_id = c.conversation_id
  AND k.reporting_date  = c.reporting_date
LEFT JOIN checklist_by_contact AS l
  ON  l.user_id         = c.user_id
  AND l.conversation_id = c.conversation_id
  AND l.reporting_date  = c.reporting_date
LEFT JOIN `your_project.your_reporting_dataset.vw_conversation_attributes` AS a
  ON a.conversation_id = c.conversation_id;


-- =============================================================================
-- BLOCK 7 - Agent-day spine and nested arrays
--
-- The spine is every agent-day that has either conversation activity or AI
-- activity. Building it as a union means AI activity is never lost because the
-- matching conversation segment has not landed yet - such rows show up with
-- zero contacts and are caught by the QA checks.
-- =============================================================================
CREATE TEMP TABLE agent_day_spine AS
SELECT user_id, reporting_date FROM agent_contact
UNION DISTINCT
SELECT user_id, reporting_date FROM knowledge_event
UNION DISTINCT
SELECT user_id, reporting_date FROM checklist_instance;


-- Article roll-up per agent-day, plus the nested list of articles used.
-- Utterances stay inside the article struct so the presented / clicked counts
-- are not multiplied by the number of phrases that surfaced the article.
CREATE TEMP TABLE knowledge_by_agent_day AS
WITH article_agg AS (
  SELECT
    user_id,
    reporting_date,
    COALESCE(article_id, article_name, knowledge_base_id, '(unattributed)') AS article_key,
    ANY_VALUE(article_name) AS article_name,
    ANY_VALUE(knowledge_base_id) AS knowledge_base_id,
    ARRAY_AGG(DISTINCT utterance_phrase IGNORE NULLS ORDER BY utterance_phrase) AS utterances,
    SUM(is_presented) AS articles_presented,
    SUM(is_clicked)   AS articles_clicked
  FROM knowledge_event
  GROUP BY
    user_id,
    reporting_date,
    article_key
)
SELECT
  user_id,
  reporting_date,
  SUM(articles_presented) AS articles_presented,
  SUM(articles_clicked)   AS articles_clicked,
  COUNT(*) AS distinct_articles_presented,
  COUNTIF(articles_clicked > 0) AS distinct_articles_clicked,
  ARRAY_AGG(
    STRUCT(
      article_key,
      article_name,
      knowledge_base_id,
      utterances,
      articles_presented,
      articles_clicked
    )
    ORDER BY articles_clicked DESC, articles_presented DESC, article_key
  ) AS agent_assist_articles
FROM article_agg
GROUP BY
  user_id,
  reporting_date;


-- Checklist roll-up per agent-day, plus the nested list of checklists used
CREATE TEMP TABLE checklist_by_agent_day AS
WITH checklist_agg AS (
  SELECT
    user_id,
    reporting_date,
    checklist_id,
    ANY_VALUE(checklist_name) AS checklist_name,
    COUNT(*) AS checklists_launched,
    SUM(trigger_events) AS checklist_trigger_events,
    COUNTIF(completion_status = 'fully_completed')     AS checklists_fully_completed,
    COUNTIF(completion_status = 'partially_completed') AS checklists_partially_completed,
    COUNTIF(completion_status = 'abandoned')           AS checklists_abandoned,
    SUM(items_logged)     AS items_logged,
    SUM(items_ticked)     AS items_ticked,
    SUM(items_configured) AS items_configured,
    SUM(checklist_time_spent_seconds) AS checklist_time_spent_seconds
  FROM checklist_instance
  GROUP BY
    user_id,
    reporting_date,
    checklist_id
)
SELECT
  user_id,
  reporting_date,
  SUM(checklists_launched)             AS checklists_launched,
  SUM(checklist_trigger_events)        AS checklist_trigger_events,
  SUM(checklists_fully_completed)      AS checklists_fully_completed,
  SUM(checklists_partially_completed)  AS checklists_partially_completed,
  SUM(checklists_abandoned)            AS checklists_abandoned,
  SUM(items_logged)                    AS checklist_items_logged,
  SUM(items_ticked)                    AS checklist_items_ticked,
  SUM(items_configured)                AS checklist_items_configured,
  SUM(checklist_time_spent_seconds)    AS checklist_time_spent_seconds,
  COUNT(*)                             AS distinct_checklists_used,
  ARRAY_AGG(
    STRUCT(
      checklist_id,
      checklist_name,
      checklists_launched,
      checklist_trigger_events,
      checklists_fully_completed,
      checklists_partially_completed,
      checklists_abandoned,
      items_logged,
      items_ticked,
      items_configured,
      checklist_time_spent_seconds
    )
    ORDER BY checklists_launched DESC, checklist_name
  ) AS checklists
FROM checklist_agg
GROUP BY
  user_id,
  reporting_date;


-- Contact-level measures aggregated to the agent-day, including the
-- with / without splits that drive the efficiency comparisons
CREATE TEMP TABLE contact_by_agent_day AS
SELECT
  user_id,
  `date` AS reporting_date,
  ANY_VALUE(team_id) AS team_id,

  -- Volume
  COUNT(DISTINCT conversation_id) AS contacts_handled,
  SUM(agent_sessions) AS agent_sessions,
  COUNTIF(media_type = 'voice') AS voice_contacts,
  COUNTIF(has_agent_assistant) AS contacts_with_assistant_configured,
  COUNTIF(is_multi_agent_contact) AS contacts_transferred_or_conferenced,
  SUM(COALESCE(is_resolved, 0)) AS contacts_resolved,

  -- Usage
  COUNTIF(used_agent_assist)        AS contacts_with_agent_assist,
  COUNTIF(NOT used_agent_assist)    AS contacts_without_agent_assist,
  COUNTIF(clicked_agent_assist)     AS contacts_with_article_click,
  COUNTIF(used_checklist)           AS contacts_with_checklist,
  COUNTIF(NOT used_checklist)       AS contacts_without_checklist,
  COUNTIF(checklists_fully_completed > 0) AS contacts_with_checklist_completed,
  COUNTIF(used_any_ai)              AS contacts_with_any_ai,

  -- Performance totals
  SUM(handle_time_seconds) AS handle_time_seconds,
  SUM(talk_time_seconds)   AS talk_time_seconds,
  SUM(hold_time_seconds)   AS hold_time_seconds,
  SUM(acw_time_seconds)    AS acw_time_seconds,

  -- Split by Agent Assist usage
  SUM(IF(used_agent_assist, handle_time_seconds, 0)) AS handle_time_with_agent_assist_seconds,
  SUM(IF(used_agent_assist, talk_time_seconds,   0)) AS talk_time_with_agent_assist_seconds,
  SUM(IF(used_agent_assist, hold_time_seconds,   0)) AS hold_time_with_agent_assist_seconds,
  SUM(IF(used_agent_assist, acw_time_seconds,    0)) AS acw_time_with_agent_assist_seconds,
  SUM(IF(NOT used_agent_assist, handle_time_seconds, 0)) AS handle_time_without_agent_assist_seconds,
  SUM(IF(NOT used_agent_assist, talk_time_seconds,   0)) AS talk_time_without_agent_assist_seconds,
  SUM(IF(NOT used_agent_assist, hold_time_seconds,   0)) AS hold_time_without_agent_assist_seconds,
  SUM(IF(NOT used_agent_assist, acw_time_seconds,    0)) AS acw_time_without_agent_assist_seconds,

  -- Split by Checklist usage
  SUM(IF(used_checklist, handle_time_seconds, 0)) AS handle_time_with_checklist_seconds,
  SUM(IF(used_checklist, talk_time_seconds,   0)) AS talk_time_with_checklist_seconds,
  SUM(IF(used_checklist, hold_time_seconds,   0)) AS hold_time_with_checklist_seconds,
  SUM(IF(used_checklist, acw_time_seconds,    0)) AS acw_time_with_checklist_seconds,
  SUM(IF(NOT used_checklist, handle_time_seconds, 0)) AS handle_time_without_checklist_seconds,
  SUM(IF(NOT used_checklist, talk_time_seconds,   0)) AS talk_time_without_checklist_seconds,
  SUM(IF(NOT used_checklist, hold_time_seconds,   0)) AS hold_time_without_checklist_seconds,
  SUM(IF(NOT used_checklist, acw_time_seconds,    0)) AS acw_time_without_checklist_seconds,

  -- Queues / journeys touched that day, kept nested so the agent-day grain holds
  ARRAY_AGG(DISTINCT queue_name IGNORE NULLS ORDER BY queue_name) AS queues,
  ARRAY_AGG(DISTINCT call_type  IGNORE NULLS ORDER BY call_type)  AS call_types,
  ARRAY_AGG(DISTINCT journey    IGNORE NULLS ORDER BY journey)    AS journeys
FROM `your_project.your_reporting_dataset.int_agent_ai_contact`
WHERE `date` BETWEEN start_date AND end_date
GROUP BY
  user_id,
  `date`;


-- =============================================================================
-- BLOCK 8 - Agent-day mart: rpt_agent_assist_checklist_agent_day
--
-- One row per agent per day. Every AI and performance measure is additive so
-- Looker can roll up to team, department, site or period by SUM and derive
-- rates from the summed numerator and denominator. The per-row rate columns are
-- provided for single-agent-day inspection only.
-- =============================================================================
CREATE OR REPLACE TABLE `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
PARTITION BY `date`
CLUSTER BY department, team, user_id
AS
SELECT
  -- ---- Identity and hierarchy -------------------------------------------
  s.reporting_date AS `date`,
  s.user_id,
  COALESCE(st.agent_name, CONCAT('(unmapped user ', s.user_id, ')')) AS agent_name,
  st.login_id,
  COALESCE(CAST(st.team_id AS STRING), CAST(c.team_id AS STRING)) AS team,
  st.department,
  st.site,
  c.team_id,
  st.user_id IS NOT NULL AS staff_matched,

  -- ---- AI adoption flags -------------------------------------------------
  CASE
    WHEN COALESCE(k.articles_presented, 0) > 0 AND COALESCE(cl.checklists_launched, 0) > 0
      THEN 'Knowledge & Checklists'
    WHEN COALESCE(k.articles_presented, 0) > 0 THEN 'Knowledge'
    WHEN COALESCE(cl.checklists_launched, 0) > 0 THEN 'Checklists'
    ELSE 'None'
  END AS ai_capability,
  IF(COALESCE(k.articles_presented, 0) + COALESCE(k.articles_clicked, 0) > 0, 'Yes', 'No') AS agent_assist_used,
  IF(COALESCE(k.articles_clicked, 0) > 0, 'Yes', 'No') AS agent_assist_clicked,
  IF(COALESCE(cl.checklists_launched, 0) > 0, 'Yes', 'No') AS checklists_used,
  IF(
    COALESCE(k.articles_presented, 0) + COALESCE(k.articles_clicked, 0) > 0
    OR COALESCE(cl.checklists_launched, 0) > 0,
    'Yes',
    'No'
  ) AS any_ai_used,
  COALESCE(c.contacts_handled, 0) > 0 AS has_conversation_data,

  -- ---- Volume ------------------------------------------------------------
  COALESCE(c.contacts_handled, 0) AS contacts_handled,
  COALESCE(c.agent_sessions, 0) AS agent_sessions,
  COALESCE(c.voice_contacts, 0) AS voice_contacts,
  COALESCE(c.contacts_with_assistant_configured, 0) AS contacts_with_assistant_configured,
  COALESCE(c.contacts_transferred_or_conferenced, 0) AS contacts_transferred_or_conferenced,
  COALESCE(c.contacts_resolved, 0) AS contacts_resolved,
  COALESCE(c.contacts_with_agent_assist, 0) AS contacts_with_agent_assist,
  COALESCE(c.contacts_without_agent_assist, 0) AS contacts_without_agent_assist,
  COALESCE(c.contacts_with_article_click, 0) AS contacts_with_article_click,
  COALESCE(c.contacts_with_checklist, 0) AS contacts_with_checklist,
  COALESCE(c.contacts_without_checklist, 0) AS contacts_without_checklist,
  COALESCE(c.contacts_with_checklist_completed, 0) AS contacts_with_checklist_completed,
  COALESCE(c.contacts_with_any_ai, 0) AS contacts_with_any_ai,

  -- ---- Agent Assist knowledge -------------------------------------------
  -- articles_presented = suggestions generated, articles_clicked = accepted
  COALESCE(k.articles_presented, 0) AS articles_presented,
  COALESCE(k.articles_clicked, 0) AS articles_clicked,
  COALESCE(k.distinct_articles_presented, 0) AS distinct_articles_presented,
  COALESCE(k.distinct_articles_clicked, 0) AS distinct_articles_clicked,
  COALESCE(k.agent_assist_articles, []) AS agent_assist_articles,
  ARRAY_TO_STRING(
    ARRAY(
      SELECT COALESCE(art.article_name, art.article_key)
      FROM UNNEST(COALESCE(k.agent_assist_articles, [])) AS art
    ),
    ' | '
  ) AS agent_assist_article_names,
  ARRAY_TO_STRING(
    ARRAY(
      SELECT DISTINCT utt
      FROM UNNEST(COALESCE(k.agent_assist_articles, [])) AS art,
           UNNEST(art.utterances) AS utt
    ),
    ' | '
  ) AS agent_assist_utterances,

  -- ---- Checklists --------------------------------------------------------
  COALESCE(cl.checklists_launched, 0) AS checklists_launched,
  COALESCE(cl.checklist_trigger_events, 0) AS checklist_trigger_events,
  COALESCE(cl.checklists_fully_completed, 0) AS checklists_fully_completed,
  COALESCE(cl.checklists_partially_completed, 0) AS checklists_partially_completed,
  COALESCE(cl.checklists_abandoned, 0) AS checklists_abandoned,
  COALESCE(cl.checklist_items_logged, 0) AS checklist_items_logged,
  COALESCE(cl.checklist_items_ticked, 0) AS checklist_items_ticked,
  COALESCE(cl.checklist_items_configured, 0) AS checklist_items_configured,
  COALESCE(cl.checklist_time_spent_seconds, 0) AS checklist_time_spent_seconds,
  COALESCE(cl.distinct_checklists_used, 0) AS distinct_checklists_used,
  COALESCE(cl.checklists, []) AS checklists,
  ARRAY_TO_STRING(
    ARRAY(SELECT ck.checklist_name FROM UNNEST(COALESCE(cl.checklists, [])) AS ck),
    ' | '
  ) AS checklist_names,

  -- ---- Performance totals (seconds) -------------------------------------
  COALESCE(c.talk_time_seconds, 0) AS talk_time_seconds,
  COALESCE(c.hold_time_seconds, 0) AS hold_time_seconds,
  COALESCE(c.acw_time_seconds, 0) AS acw_time_seconds,
  COALESCE(c.handle_time_seconds, 0) AS handle_time_seconds,

  -- ---- Split totals for with / without comparisons ----------------------
  COALESCE(c.handle_time_with_agent_assist_seconds, 0) AS handle_time_with_agent_assist_seconds,
  COALESCE(c.talk_time_with_agent_assist_seconds, 0) AS talk_time_with_agent_assist_seconds,
  COALESCE(c.hold_time_with_agent_assist_seconds, 0) AS hold_time_with_agent_assist_seconds,
  COALESCE(c.acw_time_with_agent_assist_seconds, 0) AS acw_time_with_agent_assist_seconds,
  COALESCE(c.handle_time_without_agent_assist_seconds, 0) AS handle_time_without_agent_assist_seconds,
  COALESCE(c.talk_time_without_agent_assist_seconds, 0) AS talk_time_without_agent_assist_seconds,
  COALESCE(c.hold_time_without_agent_assist_seconds, 0) AS hold_time_without_agent_assist_seconds,
  COALESCE(c.acw_time_without_agent_assist_seconds, 0) AS acw_time_without_agent_assist_seconds,
  COALESCE(c.handle_time_with_checklist_seconds, 0) AS handle_time_with_checklist_seconds,
  COALESCE(c.talk_time_with_checklist_seconds, 0) AS talk_time_with_checklist_seconds,
  COALESCE(c.hold_time_with_checklist_seconds, 0) AS hold_time_with_checklist_seconds,
  COALESCE(c.acw_time_with_checklist_seconds, 0) AS acw_time_with_checklist_seconds,
  COALESCE(c.handle_time_without_checklist_seconds, 0) AS handle_time_without_checklist_seconds,
  COALESCE(c.talk_time_without_checklist_seconds, 0) AS talk_time_without_checklist_seconds,
  COALESCE(c.hold_time_without_checklist_seconds, 0) AS hold_time_without_checklist_seconds,
  COALESCE(c.acw_time_without_checklist_seconds, 0) AS acw_time_without_checklist_seconds,

  -- ---- Per-agent-day averages and rates ---------------------------------
  -- For any roll-up above one agent-day, divide the summed numerator by the
  -- summed denominator in Looker instead of averaging these columns.
  SAFE_DIVIDE(c.handle_time_seconds, c.contacts_handled) AS aht_seconds,
  SAFE_DIVIDE(c.talk_time_seconds,   c.contacts_handled) AS avg_talk_time_seconds,
  SAFE_DIVIDE(c.hold_time_seconds,   c.contacts_handled) AS avg_hold_time_seconds,
  SAFE_DIVIDE(c.acw_time_seconds,    c.contacts_handled) AS avg_acw_seconds,
  SAFE_DIVIDE(c.handle_time_with_agent_assist_seconds, c.contacts_with_agent_assist) AS aht_with_agent_assist_seconds,
  SAFE_DIVIDE(c.handle_time_without_agent_assist_seconds, c.contacts_without_agent_assist) AS aht_without_agent_assist_seconds,
  SAFE_DIVIDE(c.hold_time_with_agent_assist_seconds, c.contacts_with_agent_assist) AS avg_hold_with_agent_assist_seconds,
  SAFE_DIVIDE(c.hold_time_without_agent_assist_seconds, c.contacts_without_agent_assist) AS avg_hold_without_agent_assist_seconds,
  SAFE_DIVIDE(c.acw_time_with_agent_assist_seconds, c.contacts_with_agent_assist) AS avg_acw_with_agent_assist_seconds,
  SAFE_DIVIDE(c.acw_time_without_agent_assist_seconds, c.contacts_without_agent_assist) AS avg_acw_without_agent_assist_seconds,
  SAFE_DIVIDE(c.handle_time_with_checklist_seconds, c.contacts_with_checklist) AS aht_with_checklist_seconds,
  SAFE_DIVIDE(c.handle_time_without_checklist_seconds, c.contacts_without_checklist) AS aht_without_checklist_seconds,
  SAFE_DIVIDE(c.hold_time_with_checklist_seconds, c.contacts_with_checklist) AS avg_hold_with_checklist_seconds,
  SAFE_DIVIDE(c.hold_time_without_checklist_seconds, c.contacts_without_checklist) AS avg_hold_without_checklist_seconds,
  SAFE_DIVIDE(k.articles_presented, c.contacts_handled) AS articles_per_contact,
  SAFE_DIVIDE(k.articles_clicked, k.articles_presented) AS article_click_through_rate,
  SAFE_DIVIDE(c.contacts_with_agent_assist, c.contacts_handled) AS agent_assist_contact_rate,
  SAFE_DIVIDE(c.contacts_with_checklist, c.contacts_handled) AS checklist_launch_rate,
  SAFE_DIVIDE(cl.checklists_fully_completed, cl.checklists_launched) AS checklist_completion_rate,
  SAFE_DIVIDE(cl.checklists_partially_completed, cl.checklists_launched) AS checklist_partial_rate,
  SAFE_DIVIDE(cl.checklists_abandoned, cl.checklists_launched) AS checklist_abandonment_rate,
  SAFE_DIVIDE(cl.checklist_items_ticked, cl.checklist_items_logged) AS checklist_item_tick_rate,
  -- Productivity: contacts completed per hour of handling time
  SAFE_DIVIDE(c.contacts_handled * 3600, c.handle_time_seconds) AS contacts_per_handled_hour,

  -- ---- Attributes touched that day --------------------------------------
  COALESCE(c.queues, []) AS queues,
  COALESCE(c.call_types, []) AS call_types,
  COALESCE(c.journeys, []) AS journeys,

  -- ---- Lineage -----------------------------------------------------------
  start_date AS report_window_start,
  end_date AS report_window_end,
  CURRENT_TIMESTAMP() AS built_at
FROM agent_day_spine AS s
LEFT JOIN contact_by_agent_day AS c
  ON  c.user_id        = s.user_id
  AND c.reporting_date = s.reporting_date
LEFT JOIN knowledge_by_agent_day AS k
  ON  k.user_id        = s.user_id
  AND k.reporting_date = s.reporting_date
LEFT JOIN checklist_by_agent_day AS cl
  ON  cl.user_id        = s.user_id
  AND cl.reporting_date = s.reporting_date
LEFT JOIN dim_staff AS st
  ON st.user_id = s.user_id
  AND st.staff_month = DATE_TRUNC(s.reporting_date, MONTH);
