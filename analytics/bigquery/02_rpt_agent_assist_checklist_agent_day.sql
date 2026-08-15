-- =============================================================================
-- rpt_agent_assist_checklist_agent_day
-- Grain: one row per agent per reporting date (Europe/London)
--
-- Purpose
--   Combine conversation performance with Agent Assist (knowledge) and
--   Checklist activity so Looker can report adoption, engagement, most/least
--   used content, and AHT / hold / ACW comparisons for users vs non-users.
--
-- Contact grain rule
--   CONVERSATIONS_SEGMENT_FACT is sessional. The same conversation_id can
--   appear many times (transfers, consults, multiple agent segments).
--   This model collapses to one agent session per customer contact:
--     UNIQUE KEY = user_id + conversation_id
--   Handle / talk / hold / ACW are taken as MAX() across segments for that
--   pair because Genesys repeats session-level timers on each segment
--   (confirmed on sample: ~99.4% identical). Summing would inflate AHT.
--
-- Checklist presented
--   AGENT_CHECKLIST_FACT was not in the extracts. Launches are taken from
--   AGENT_CHECKLIST_TRIGGER_FACT (one row per conversation + session +
--   checklist). Swap the launches CTE if the presented fact is landed.
--
-- Agent Assist articles
--   Read from vw_agent_assist_article_events (stub until the knowledge
--   event table is mapped). KNOWLEDGE_BASEIDS on segment fact is also
--   unnested when populated, as a fallback "presented" signal.
--
-- Staff
--   LEFT JOIN dim staff on user_id. Adjust column names in dim_staff.
--
-- Times
--   Source timers are seconds. Looker should SUM seconds and SUM contacts
--   then divide (weighted AHT). Do not AVG(aht_seconds) across agents.
--
-- Replace:
--   your_project.your_genesys_dataset
--   your_project.your_reporting_dataset
--   your_project.your_staff_dataset
-- =============================================================================

CREATE OR REPLACE TABLE `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
PARTITION BY `date`
CLUSTER BY department, team, user_id
AS

WITH
params AS (
  SELECT
    'Europe/London' AS reporting_timezone,
    DATE_SUB(CURRENT_DATE('Europe/London'), INTERVAL 30 DAY) AS start_date,
    DATE_SUB(CURRENT_DATE('Europe/London'), INTERVAL 1 DAY) AS end_date
),

-- ---------------------------------------------------------------------------
-- Latest checklist metadata (SCD-style duplicates on CHECKLIST_ID)
-- ---------------------------------------------------------------------------
dim_checklist AS (
  SELECT
    checklist_id,
    checklist_name,
    language
  FROM `your_project.your_genesys_dataset.AGENT_CHECKLISTS`
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY checklist_id
    ORDER BY last_modified DESC, date_modified DESC
  ) = 1
),

-- ---------------------------------------------------------------------------
-- Staff attributes. Adjust names to the local staff table.
-- QUALIFY keeps one row per Genesys user_id.
-- ---------------------------------------------------------------------------
dim_staff AS (
  SELECT
    user_id,
    agent_name,
    team,
    department,
    site,
    business_area
  FROM `your_project.your_staff_dataset.STAFF`
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY user_id
    ORDER BY agent_name
  ) = 1
),

-- ---------------------------------------------------------------------------
-- Agent segments in the reporting window
-- ---------------------------------------------------------------------------
agent_segments AS (
  SELECT
    f.conversation_id,
    f.user_id,
    f.team_id,
    f.media_type,
    f.purpose,
    f.conversation_start,
    f.conversation_end,
    f.segment_start,
    f.segment_end,
    DATE(f.segment_start, p.reporting_timezone) AS reporting_date,
    SAFE_CAST(NULLIF(TRIM(CAST(f.handle_time AS STRING)), '') AS INT64) AS handle_time_seconds,
    SAFE_CAST(NULLIF(TRIM(CAST(f.talk_time AS STRING)), '') AS INT64) AS talk_time_seconds,
    SAFE_CAST(NULLIF(TRIM(CAST(f.held_time AS STRING)), '') AS INT64) AS hold_time_seconds,
    SAFE_CAST(NULLIF(TRIM(CAST(f.acw_time AS STRING)), '') AS INT64) AS acw_time_seconds,
    NULLIF(TRIM(CAST(f.knowledge_baseids AS STRING)), '') AS knowledge_baseids,
    NULLIF(TRIM(CAST(f.agent_assistant_id AS STRING)), '') AS agent_assistant_id
  FROM `your_project.your_genesys_dataset.CONVERSATIONS_SEGMENT_FACT` AS f
  CROSS JOIN params AS p
  WHERE DATE(f.conversation_start, p.reporting_timezone)
        BETWEEN DATE_SUB(p.start_date, INTERVAL 1 DAY) AND DATE_ADD(p.end_date, INTERVAL 1 DAY)
    AND DATE(f.segment_start, p.reporting_timezone) BETWEEN p.start_date AND p.end_date
    AND LOWER(f.purpose) = 'agent'
    AND f.user_id IS NOT NULL
    AND f.conversation_id IS NOT NULL
),

-- ---------------------------------------------------------------------------
-- One agent session per customer contact
-- ---------------------------------------------------------------------------
agent_contacts AS (
  SELECT
    user_id,
    conversation_id,
    reporting_date,
    ANY_VALUE(team_id) AS team_id,
    ANY_VALUE(media_type) AS media_type,
    MIN(segment_start) AS agent_session_start,
    MAX(segment_end) AS agent_session_end,
    MAX(handle_time_seconds) AS handle_time_seconds,
    MAX(talk_time_seconds) AS talk_time_seconds,
    MAX(hold_time_seconds) AS hold_time_seconds,
    MAX(acw_time_seconds) AS acw_time_seconds,
    MAX(agent_assistant_id) AS agent_assistant_id,
    LOGICAL_OR(agent_assistant_id IS NOT NULL) AS has_agent_assistant,
    ARRAY_CONCAT_AGG(
      IF(
        knowledge_baseids IS NULL,
        CAST([] AS ARRAY<STRING>),
        ARRAY(
          SELECT TRIM(kb)
          FROM UNNEST(SPLIT(knowledge_baseids, ',')) AS kb
          WHERE TRIM(kb) != ''
        )
      )
    ) AS knowledge_base_ids
  FROM agent_segments
  GROUP BY
    user_id,
    conversation_id,
    reporting_date
),

-- ---------------------------------------------------------------------------
-- Knowledge events from the mapped view (empty until the fact is pointed)
-- ---------------------------------------------------------------------------
knowledge_events AS (
  SELECT
    e.conversation_id,
    e.session_id,
    e.user_id,
    DATE(e.event_ts, p.reporting_timezone) AS reporting_date,
    NULLIF(TRIM(e.knowledge_base_id), '') AS knowledge_base_id,
    NULLIF(TRIM(e.article_id), '') AS article_id,
    NULLIF(TRIM(e.article_name), '') AS article_name,
    NULLIF(TRIM(e.utterance_phrase), '') AS utterance_phrase,
    e.event_type,
    COALESCE(e.is_presented, 0) AS is_presented,
    COALESCE(e.is_clicked, 0) AS is_clicked
  FROM `your_project.your_reporting_dataset.vw_agent_assist_article_events` AS e
  CROSS JOIN params AS p
  WHERE DATE(e.event_ts, p.reporting_timezone) BETWEEN p.start_date AND p.end_date
    AND e.user_id IS NOT NULL
),

-- Fallback: knowledge base IDs on the segment (no article name / click)
knowledge_from_segment AS (
  SELECT DISTINCT
    c.user_id,
    c.conversation_id,
    c.reporting_date,
    kb AS knowledge_base_id,
    CAST(NULL AS STRING) AS article_id,
    CAST(NULL AS STRING) AS article_name,
    CAST(NULL AS STRING) AS utterance_phrase,
    1 AS is_presented,
    0 AS is_clicked
  FROM agent_contacts AS c
  CROSS JOIN UNNEST(c.knowledge_base_ids) AS kb
),

knowledge_all AS (
  SELECT
    user_id,
    conversation_id,
    reporting_date,
    knowledge_base_id,
    article_id,
    article_name,
    utterance_phrase,
    is_presented,
    is_clicked
  FROM knowledge_events

  UNION ALL

  SELECT
    user_id,
    conversation_id,
    reporting_date,
    knowledge_base_id,
    article_id,
    article_name,
    utterance_phrase,
    is_presented,
    is_clicked
  FROM knowledge_from_segment
),

knowledge_by_contact AS (
  SELECT
    user_id,
    conversation_id,
    reporting_date,
    SUM(is_presented) AS articles_presented,
    SUM(is_clicked) AS articles_clicked,
    COUNT(DISTINCT COALESCE(article_id, article_name, knowledge_base_id)) AS distinct_articles
  FROM knowledge_all
  GROUP BY
    user_id,
    conversation_id,
    reporting_date
),

-- Nested article list for the agent-day (counts preserved so Looker SUM works)
knowledge_article_list AS (
  SELECT
    user_id,
    reporting_date,
    ARRAY_AGG(
      STRUCT(
        article_key,
        article_name,
        knowledge_base_id,
        utterances,
        articles_presented,
        articles_clicked
      )
      ORDER BY articles_clicked DESC, articles_presented DESC, article_name
    ) AS agent_assist_articles
  FROM (
    SELECT
      user_id,
      reporting_date,
      COALESCE(article_id, article_name, knowledge_base_id, '(unknown)') AS article_key,
      ANY_VALUE(article_name) AS article_name,
      ANY_VALUE(knowledge_base_id) AS knowledge_base_id,
      ARRAY_AGG(DISTINCT utterance_phrase IGNORE NULLS ORDER BY utterance_phrase) AS utterances,
      SUM(is_presented) AS articles_presented,
      SUM(is_clicked) AS articles_clicked
    FROM knowledge_all
    GROUP BY
      user_id,
      reporting_date,
      COALESCE(article_id, article_name, knowledge_base_id, '(unknown)')
  )
  GROUP BY
    user_id,
    reporting_date
),

knowledge_agent_day AS (
  SELECT
    user_id,
    reporting_date,
    SUM(articles_presented) AS articles_presented,
    SUM(articles_clicked) AS articles_clicked,
    SUM(distinct_articles) AS distinct_articles_per_contact_sum,
    COUNTIF(articles_presented > 0 OR articles_clicked > 0) AS contacts_with_article_activity,
    COUNTIF(articles_clicked > 0) AS contacts_with_article_click
  FROM knowledge_by_contact
  GROUP BY
    user_id,
    reporting_date
),

-- ---------------------------------------------------------------------------
-- Checklist launches (presented to the agent)
-- Use AGENT_CHECKLIST_FACT here if that table is available.
-- ---------------------------------------------------------------------------
checklist_launches AS (
  SELECT
    t.conversation_id,
    t.session_id,
    t.user_id,
    t.assistant_id,
    t.checklist_id,
    t.trigger_type,
    t.trigger_date,
    DATE(t.trigger_date, p.reporting_timezone) AS reporting_date
  FROM `your_project.your_genesys_dataset.AGENT_CHECKLIST_TRIGGER_FACT` AS t
  CROSS JOIN params AS p
  WHERE DATE(t.trigger_date, p.reporting_timezone) BETWEEN p.start_date AND p.end_date
    AND t.user_id IS NOT NULL
    AND t.checklist_id IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY t.user_id, t.conversation_id, t.session_id, t.checklist_id
    ORDER BY t.trigger_date
  ) = 1
),

-- ---------------------------------------------------------------------------
-- Item tick state during the interaction
-- An item is treated as ticked if the agent OR the model marked it Ticked.
-- Sample extracts show agent often Unticked while the model is Ticked.
-- ---------------------------------------------------------------------------
checklist_item_rows AS (
  SELECT
    i.conversation_id,
    i.session_id,
    i.user_id,
    i.checklist_id,
    i.checklist_item_id,
    i.item_name,
    LOWER(CAST(i.important AS STRING)) IN ('true', '1', 'yes') AS is_important,
    LOWER(CAST(i.last_modified_in_acw AS STRING)) IN ('true', '1', 'yes') AS is_modified_in_acw,
    DATE(
      TIMESTAMP_SECONDS(SAFE_CAST(i.start_date_time_key AS INT64)),
      p.reporting_timezone
    ) AS reporting_date,
    SAFE.PARSE_TIMESTAMP(
      '%Y-%m-%d %H:%M:%E*S %Z',
      CAST(i.date_last_modified_by_agent AS STRING)
    ) AS modified_by_agent_ts,
    (
      LOWER(COALESCE(CAST(i.state_from_agent AS STRING), '')) = 'ticked'
      OR LOWER(COALESCE(CAST(i.state_from_model AS STRING), '')) = 'ticked'
    ) AS is_ticked,
    LOWER(COALESCE(CAST(i.state_from_agent AS STRING), '')) = 'ticked' AS is_ticked_by_agent,
    LOWER(COALESCE(CAST(i.state_from_model AS STRING), '')) = 'ticked' AS is_ticked_by_model
  FROM `your_project.your_genesys_dataset.AGENT_CHECKLIST_ITEM_FACT` AS i
  CROSS JOIN params AS p
  WHERE TIMESTAMP_SECONDS(SAFE_CAST(i.start_date_time_key AS INT64))
        >= TIMESTAMP(p.start_date, p.reporting_timezone)
    AND TIMESTAMP_SECONDS(SAFE_CAST(i.start_date_time_key AS INT64))
        < TIMESTAMP(DATE_ADD(p.end_date, INTERVAL 1 DAY), p.reporting_timezone)
    AND i.user_id IS NOT NULL
    AND i.checklist_id IS NOT NULL
),

checklist_item_agg AS (
  SELECT
    user_id,
    conversation_id,
    session_id,
    checklist_id,
    ANY_VALUE(reporting_date) AS reporting_date,
    COUNT(DISTINCT checklist_item_id) AS items_total,
    COUNTIF(is_ticked) AS items_ticked,
    COUNTIF(is_important AND is_ticked) AS important_items_ticked,
    COUNTIF(is_important) AS important_items_total,
    COUNTIF(is_ticked_by_agent) AS items_ticked_by_agent,
    COUNTIF(is_ticked_by_model) AS items_ticked_by_model,
    COUNTIF(is_modified_in_acw) AS items_modified_in_acw,
    TIMESTAMP_DIFF(
      MAX(modified_by_agent_ts),
      MIN(modified_by_agent_ts),
      SECOND
    ) AS checklist_time_spent_seconds
  FROM checklist_item_rows
  GROUP BY
    user_id,
    conversation_id,
    session_id,
    checklist_id
),

-- ---------------------------------------------------------------------------
-- One checklist instance: launched (trigger) plus item completion
-- Instances with items but no trigger still count as presented.
-- ---------------------------------------------------------------------------
checklist_instances AS (
  SELECT
    COALESCE(l.user_id, i.user_id) AS user_id,
    COALESCE(l.conversation_id, i.conversation_id) AS conversation_id,
    COALESCE(l.session_id, i.session_id) AS session_id,
    COALESCE(l.checklist_id, i.checklist_id) AS checklist_id,
    COALESCE(l.reporting_date, i.reporting_date) AS reporting_date,
    l.trigger_type,
    c.checklist_name,
    COALESCE(i.items_total, 0) AS items_total,
    COALESCE(i.items_ticked, 0) AS items_ticked,
    COALESCE(i.important_items_total, 0) AS important_items_total,
    COALESCE(i.important_items_ticked, 0) AS important_items_ticked,
    COALESCE(i.items_ticked_by_agent, 0) AS items_ticked_by_agent,
    COALESCE(i.items_ticked_by_model, 0) AS items_ticked_by_model,
    i.checklist_time_spent_seconds,
    l.conversation_id IS NOT NULL AS was_triggered,
    i.checklist_id IS NOT NULL AS has_item_activity,
    CASE
      WHEN COALESCE(i.items_total, 0) > 0
        AND i.items_ticked = i.items_total
        THEN 'fully_completed'
      WHEN COALESCE(i.items_ticked, 0) > 0
        AND i.items_ticked < i.items_total
        THEN 'partially_completed'
      ELSE 'abandoned'
    END AS completion_status
  FROM checklist_launches AS l
  FULL OUTER JOIN checklist_item_agg AS i
    ON l.user_id = i.user_id
    AND l.conversation_id = i.conversation_id
    AND l.session_id = i.session_id
    AND l.checklist_id = i.checklist_id
  LEFT JOIN dim_checklist AS c
    ON c.checklist_id = COALESCE(l.checklist_id, i.checklist_id)
  CROSS JOIN params AS p
  WHERE COALESCE(l.reporting_date, i.reporting_date) BETWEEN p.start_date AND p.end_date
),

checklist_by_contact AS (
  SELECT
    user_id,
    conversation_id,
    reporting_date,
    COUNT(*) AS checklists_launched,
    COUNTIF(completion_status = 'fully_completed') AS checklists_fully_completed,
    COUNTIF(completion_status = 'partially_completed') AS checklists_partially_completed,
    COUNTIF(completion_status = 'abandoned') AS checklists_abandoned,
    SUM(COALESCE(checklist_time_spent_seconds, 0)) AS checklist_time_spent_seconds
  FROM checklist_instances
  GROUP BY
    user_id,
    conversation_id,
    reporting_date
),

checklist_name_list AS (
  SELECT
    user_id,
    reporting_date,
    ARRAY_AGG(
      STRUCT(
        checklist_id,
        checklist_name,
        checklists_launched,
        checklists_fully_completed,
        checklists_partially_completed,
        checklists_abandoned,
        items_ticked,
        items_total,
        checklist_time_spent_seconds
      )
      ORDER BY checklists_launched DESC, checklist_name
    ) AS checklists
  FROM (
    SELECT
      user_id,
      reporting_date,
      checklist_id,
      ANY_VALUE(checklist_name) AS checklist_name,
      COUNT(*) AS checklists_launched,
      COUNTIF(completion_status = 'fully_completed') AS checklists_fully_completed,
      COUNTIF(completion_status = 'partially_completed') AS checklists_partially_completed,
      COUNTIF(completion_status = 'abandoned') AS checklists_abandoned,
      SUM(items_ticked) AS items_ticked,
      SUM(items_total) AS items_total,
      SUM(COALESCE(checklist_time_spent_seconds, 0)) AS checklist_time_spent_seconds
    FROM checklist_instances
    GROUP BY
      user_id,
      reporting_date,
      checklist_id
  )
  GROUP BY
    user_id,
    reporting_date
),

checklist_agent_day AS (
  SELECT
    user_id,
    reporting_date,
    SUM(checklists_launched) AS checklists_launched,
    SUM(checklists_fully_completed) AS checklists_fully_completed,
    SUM(checklists_partially_completed) AS checklists_partially_completed,
    SUM(checklists_abandoned) AS checklists_abandoned,
    SUM(checklist_time_spent_seconds) AS checklist_time_spent_seconds,
    COUNTIF(checklists_launched > 0) AS contacts_with_checklist,
    COUNTIF(checklists_fully_completed > 0) AS contacts_with_checklist_completed
  FROM checklist_by_contact
  GROUP BY
    user_id,
    reporting_date
),

-- ---------------------------------------------------------------------------
-- Contact-level flags + timers, then roll up to agent-day
-- Split timers let Looker compare AHT/hold/ACW with vs without the tools
-- even when an agent has a mixed day.
-- ---------------------------------------------------------------------------
contact_enriched AS (
  SELECT
    c.user_id,
    c.conversation_id,
    c.reporting_date,
    c.team_id,
    c.media_type,
    c.handle_time_seconds,
    c.talk_time_seconds,
    c.hold_time_seconds,
    c.acw_time_seconds,
    c.has_agent_assistant,
    COALESCE(k.articles_presented, 0) AS articles_presented,
    COALESCE(k.articles_clicked, 0) AS articles_clicked,
    COALESCE(cl.checklists_launched, 0) AS checklists_launched,
    COALESCE(cl.checklists_fully_completed, 0) AS checklists_fully_completed,
    COALESCE(cl.checklists_partially_completed, 0) AS checklists_partially_completed,
    COALESCE(cl.checklists_abandoned, 0) AS checklists_abandoned,
    (
      COALESCE(k.articles_clicked, 0) > 0
      OR COALESCE(k.articles_presented, 0) > 0
    ) AS used_agent_assist,
    (COALESCE(cl.checklists_launched, 0) > 0) AS used_checklist
  FROM agent_contacts AS c
  LEFT JOIN knowledge_by_contact AS k
    ON c.user_id = k.user_id
    AND c.conversation_id = k.conversation_id
    AND c.reporting_date = k.reporting_date
  LEFT JOIN checklist_by_contact AS cl
    ON c.user_id = cl.user_id
    AND c.conversation_id = cl.conversation_id
    AND c.reporting_date = cl.reporting_date
),

agent_day AS (
  SELECT
    user_id,
    reporting_date,
    ANY_VALUE(team_id) AS team_id,
    COUNT(*) AS contacts_handled,
    COUNTIF(LOWER(media_type) = 'voice') AS voice_contacts,
    COUNTIF(has_agent_assistant) AS contacts_with_assistant_assigned,
    COUNTIF(used_agent_assist) AS contacts_with_agent_assist,
    COUNTIF(NOT used_agent_assist) AS contacts_without_agent_assist,
    COUNTIF(used_checklist) AS contacts_with_checklist,
    COUNTIF(NOT used_checklist) AS contacts_without_checklist,
    COUNTIF(used_agent_assist OR used_checklist) AS contacts_with_any_ai,
    SUM(COALESCE(handle_time_seconds, 0)) AS handle_time_seconds,
    SUM(COALESCE(talk_time_seconds, 0)) AS talk_time_seconds,
    SUM(COALESCE(hold_time_seconds, 0)) AS hold_time_seconds,
    SUM(COALESCE(acw_time_seconds, 0)) AS acw_time_seconds,
    SUM(IF(used_agent_assist, COALESCE(handle_time_seconds, 0), 0)) AS handle_time_with_agent_assist_seconds,
    SUM(IF(NOT used_agent_assist, COALESCE(handle_time_seconds, 0), 0)) AS handle_time_without_agent_assist_seconds,
    SUM(IF(used_agent_assist, COALESCE(hold_time_seconds, 0), 0)) AS hold_time_with_agent_assist_seconds,
    SUM(IF(NOT used_agent_assist, COALESCE(hold_time_seconds, 0), 0)) AS hold_time_without_agent_assist_seconds,
    SUM(IF(used_agent_assist, COALESCE(acw_time_seconds, 0), 0)) AS acw_time_with_agent_assist_seconds,
    SUM(IF(NOT used_agent_assist, COALESCE(acw_time_seconds, 0), 0)) AS acw_time_without_agent_assist_seconds,
    SUM(IF(used_agent_assist, COALESCE(talk_time_seconds, 0), 0)) AS talk_time_with_agent_assist_seconds,
    SUM(IF(NOT used_agent_assist, COALESCE(talk_time_seconds, 0), 0)) AS talk_time_without_agent_assist_seconds,
    SUM(IF(used_checklist, COALESCE(handle_time_seconds, 0), 0)) AS handle_time_with_checklist_seconds,
    SUM(IF(NOT used_checklist, COALESCE(handle_time_seconds, 0), 0)) AS handle_time_without_checklist_seconds,
    SUM(IF(used_checklist, COALESCE(hold_time_seconds, 0), 0)) AS hold_time_with_checklist_seconds,
    SUM(IF(NOT used_checklist, COALESCE(hold_time_seconds, 0), 0)) AS hold_time_without_checklist_seconds,
    SUM(IF(used_checklist, COALESCE(acw_time_seconds, 0), 0)) AS acw_time_with_checklist_seconds,
    SUM(IF(NOT used_checklist, COALESCE(acw_time_seconds, 0), 0)) AS acw_time_without_checklist_seconds
  FROM contact_enriched
  GROUP BY
    user_id,
    reporting_date
)

SELECT
  d.reporting_date AS date,
  d.user_id,
  COALESCE(s.agent_name, d.user_id) AS agent_name,
  COALESCE(s.team, d.team_id) AS team,
  s.department,
  s.site,
  s.business_area,
  d.team_id,

  -- AI (Knowledge / Checklists)
  CASE
    WHEN COALESCE(k.articles_presented, 0) + COALESCE(k.articles_clicked, 0) > 0
      AND COALESCE(c.checklists_launched, 0) > 0
      THEN 'Knowledge & Checklists'
    WHEN COALESCE(k.articles_presented, 0) + COALESCE(k.articles_clicked, 0) > 0
      THEN 'Knowledge'
    WHEN COALESCE(c.checklists_launched, 0) > 0
      THEN 'Checklists'
    ELSE 'None'
  END AS ai_capability,
  IF(COALESCE(k.articles_presented, 0) + COALESCE(k.articles_clicked, 0) > 0, 'Yes', 'No') AS agent_assist_used,
  IF(COALESCE(c.checklists_launched, 0) > 0, 'Yes', 'No') AS checklists_used,

  -- Operational volume
  d.contacts_handled,
  d.voice_contacts,
  d.contacts_with_assistant_assigned,
  d.contacts_with_agent_assist,
  d.contacts_without_agent_assist,
  d.contacts_with_checklist,
  d.contacts_without_checklist,
  d.contacts_with_any_ai,
  COALESCE(c.contacts_with_checklist_completed, 0) AS contacts_with_checklist_completed,

  -- Agent Assist knowledge
  COALESCE(k.articles_presented, 0) AS articles_presented,
  COALESCE(k.articles_clicked, 0) AS articles_clicked,
  COALESCE(k.contacts_with_article_activity, 0) AS contacts_with_article_activity,
  COALESCE(k.contacts_with_article_click, 0) AS contacts_with_article_click,
  COALESCE(al.agent_assist_articles, []) AS agent_assist_articles,
  ARRAY_TO_STRING(
    ARRAY(
      SELECT art.article_name
      FROM UNNEST(COALESCE(al.agent_assist_articles, [])) AS art
      WHERE art.article_name IS NOT NULL
    ),
    ' | '
  ) AS agent_assist_article_names,
  ARRAY_TO_STRING(
    ARRAY(
      SELECT utt
      FROM UNNEST(COALESCE(al.agent_assist_articles, [])) AS art,
           UNNEST(art.utterances) AS utt
      WHERE utt IS NOT NULL
    ),
    ' | '
  ) AS agent_assist_utterances,

  -- Checklists
  COALESCE(c.checklists_launched, 0) AS checklists_launched,
  COALESCE(c.checklists_fully_completed, 0) AS checklists_fully_completed,
  COALESCE(c.checklists_partially_completed, 0) AS checklists_partially_completed,
  COALESCE(c.checklists_abandoned, 0) AS checklists_abandoned,
  COALESCE(c.checklist_time_spent_seconds, 0) AS checklist_time_spent_seconds,
  COALESCE(cl.checklists, []) AS checklists,
  ARRAY_TO_STRING(
    ARRAY(
      SELECT ck.checklist_name
      FROM UNNEST(COALESCE(cl.checklists, [])) AS ck
      WHERE ck.checklist_name IS NOT NULL
    ),
    ' | '
  ) AS checklist_names,

  -- Performance totals (seconds). Looker: SUM(time) / SUM(contacts) = AHT
  d.talk_time_seconds,
  d.hold_time_seconds,
  d.acw_time_seconds,
  d.handle_time_seconds,
  SAFE_DIVIDE(d.handle_time_seconds, d.contacts_handled) AS aht_seconds,
  SAFE_DIVIDE(d.talk_time_seconds, d.contacts_handled) AS avg_talk_time_seconds,
  SAFE_DIVIDE(d.hold_time_seconds, d.contacts_handled) AS avg_hold_time_seconds,
  SAFE_DIVIDE(d.acw_time_seconds, d.contacts_handled) AS avg_acw_seconds,

  -- With vs without Agent Assist (contact-split, not whole-day attribution)
  d.handle_time_with_agent_assist_seconds,
  d.handle_time_without_agent_assist_seconds,
  d.hold_time_with_agent_assist_seconds,
  d.hold_time_without_agent_assist_seconds,
  d.acw_time_with_agent_assist_seconds,
  d.acw_time_without_agent_assist_seconds,
  d.talk_time_with_agent_assist_seconds,
  d.talk_time_without_agent_assist_seconds,
  SAFE_DIVIDE(d.handle_time_with_agent_assist_seconds, d.contacts_with_agent_assist) AS aht_with_agent_assist_seconds,
  SAFE_DIVIDE(d.handle_time_without_agent_assist_seconds, d.contacts_without_agent_assist) AS aht_without_agent_assist_seconds,
  SAFE_DIVIDE(d.hold_time_with_agent_assist_seconds, d.contacts_with_agent_assist) AS avg_hold_with_agent_assist_seconds,
  SAFE_DIVIDE(d.hold_time_without_agent_assist_seconds, d.contacts_without_agent_assist) AS avg_hold_without_agent_assist_seconds,

  -- With vs without Checklists
  d.handle_time_with_checklist_seconds,
  d.handle_time_without_checklist_seconds,
  d.hold_time_with_checklist_seconds,
  d.hold_time_without_checklist_seconds,
  d.acw_time_with_checklist_seconds,
  d.acw_time_without_checklist_seconds,
  SAFE_DIVIDE(d.handle_time_with_checklist_seconds, d.contacts_with_checklist) AS aht_with_checklist_seconds,
  SAFE_DIVIDE(d.handle_time_without_checklist_seconds, d.contacts_without_checklist) AS aht_without_checklist_seconds,
  SAFE_DIVIDE(d.hold_time_with_checklist_seconds, d.contacts_with_checklist) AS avg_hold_with_checklist_seconds,
  SAFE_DIVIDE(d.hold_time_without_checklist_seconds, d.contacts_without_checklist) AS avg_hold_without_checklist_seconds

FROM agent_day AS d
LEFT JOIN dim_staff AS s
  ON s.user_id = d.user_id
LEFT JOIN knowledge_agent_day AS k
  ON k.user_id = d.user_id
  AND k.reporting_date = d.reporting_date
LEFT JOIN knowledge_article_list AS al
  ON al.user_id = d.user_id
  AND al.reporting_date = d.reporting_date
LEFT JOIN checklist_agent_day AS c
  ON c.user_id = d.user_id
  AND c.reporting_date = d.reporting_date
LEFT JOIN checklist_name_list AS cl
  ON cl.user_id = d.user_id
  AND cl.reporting_date = d.reporting_date
;
