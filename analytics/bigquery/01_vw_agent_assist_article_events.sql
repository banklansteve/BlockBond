-- =============================================================================
-- View: vw_agent_assist_article_events
-- Grain: one row per Agent Assist knowledge event (presented or clicked)
--
-- WHY THIS FILE EXISTS
-- Conversation segment fact in this warehouse has AGENT_ASSISTANT_ID (assistant
-- assigned to the interaction) but KNOWLEDGE_BASEIDS is currently unpopulated
-- and there is no article name / utterance / click table in the extracts.
-- Point this view at the Genesys Agent Assist knowledge event table once it is
-- landed. Until then the view returns zero rows with a stable schema so the
-- agent-day model still compiles.
--
-- Replace the empty SELECT with your warehouse table, mapping columns to the
-- contract below. Typical Genesys Cloud names are noted in comments.
-- =============================================================================

CREATE OR REPLACE VIEW `your_project.your_reporting_dataset.vw_agent_assist_article_events` AS

SELECT
  CAST(NULL AS STRING)  AS conversation_id,
  CAST(NULL AS STRING)  AS session_id,
  CAST(NULL AS STRING)  AS user_id,
  CAST(NULL AS TIMESTAMP) AS event_ts,
  CAST(NULL AS STRING)  AS knowledge_base_id,
  CAST(NULL AS STRING)  AS article_id,
  CAST(NULL AS STRING)  AS article_name,
  CAST(NULL AS STRING)  AS utterance_phrase,
  CAST(NULL AS STRING)  AS event_type,          -- Presented / Clicked / Copied / Feedback
  CAST(NULL AS INT64)   AS is_presented,        -- 1 if the article was surfaced
  CAST(NULL AS INT64)   AS is_clicked           -- 1 if the agent opened / used it
FROM (SELECT 1 AS _dummy)
WHERE FALSE

/*
-- ---------------------------------------------------------------------------
-- TEMPLATE: uncomment and map once the knowledge event fact is available.
-- ---------------------------------------------------------------------------
SELECT
  conversation_id,
  session_id,
  user_id,
  event_ts,
  knowledge_base_id,
  article_id,
  article_name,
  utterance_phrase,
  event_type,
  IF(UPPER(event_type) IN ('PRESENTED', 'SURFACED', 'SUGGESTED', 'SEARCH'), 1, 0) AS is_presented,
  IF(UPPER(event_type) IN ('CLICKED', 'OPENED', 'VIEWED', 'COPIED', 'USED', 'DOCUMENTVIEWED'), 1, 0) AS is_clicked
FROM `your_project.your_genesys_dataset.AGENT_ASSIST_ARTICLE_FACT`
WHERE event_ts IS NOT NULL
*/
;
