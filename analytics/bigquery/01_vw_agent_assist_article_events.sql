-- =============================================================================
-- vw_agent_assist_article_events
-- Grain : one row per Agent Assist knowledge event (article presented / clicked)
-- Used by: 03_build_agent_assist_checklist_report.sql
--
-- WHY THIS VIEW EXISTS
--   The conversation segment fact carries AGENT_ASSISTANT_ID (the assistant
--   attached to the interaction) but KNOWLEDGE_BASEIDS is empty in the current
--   extracts, and no table in the extracts holds article name, click or the
--   utterance that surfaced the article. This view is the single contract the
--   report reads for knowledge activity: point it at the real Genesys Agent
--   Assist knowledge event fact and every downstream metric starts populating
--   with no change to the report build.
--
--   Until it is mapped the view returns zero rows with the correct schema, so
--   the report still builds and simply reports Agent Assist usage as "No".
--
-- CONTRACT (all columns required, types must match)
--   conversation_id   STRING     joins to CONVERSATIONS_SEGMENT_FACT
--   session_id        STRING     optional, kept for lineage
--   user_id           STRING     Genesys agent id
--   event_ts          TIMESTAMP  when the article was surfaced / opened
--   knowledge_base_id STRING     knowledge base the article belongs to
--   article_id        STRING     stable article key (preferred for counting)
--   article_name      STRING     display name, shown in Looker
--   utterance_phrase  STRING     phrase / customer utterance that triggered it
--   event_type        STRING     raw source event type, kept for auditing
--   is_presented      INT64      1 when the article was surfaced to the agent
--   is_clicked        INT64      1 when the agent opened / used the article
--
--   is_presented and is_clicked are additive integers rather than booleans so
--   the report can SUM them directly ("suggestions generated" vs "accepted").
--   A single row may be 1/1 if the source emits one row per article with a
--   click indicator, or 1/0 and 0/1 if it emits separate events. Both shapes
--   work.
-- =============================================================================

CREATE OR REPLACE VIEW `your_project.your_reporting_dataset.vw_agent_assist_article_events` AS

SELECT
  CAST(NULL AS STRING)    AS conversation_id,
  CAST(NULL AS STRING)    AS session_id,
  CAST(NULL AS STRING)    AS user_id,
  CAST(NULL AS TIMESTAMP) AS event_ts,
  CAST(NULL AS STRING)    AS knowledge_base_id,
  CAST(NULL AS STRING)    AS article_id,
  CAST(NULL AS STRING)    AS article_name,
  CAST(NULL AS STRING)    AS utterance_phrase,
  CAST(NULL AS STRING)    AS event_type,
  CAST(NULL AS INT64)     AS is_presented,
  CAST(NULL AS INT64)     AS is_clicked
FROM UNNEST([STRUCT(TRUE AS placeholder)])
WHERE FALSE

/*
-- ---------------------------------------------------------------------------
-- TEMPLATE - replace the stub above with this once the fact table is landed.
-- Adjust the table name and the event_type lists to the local source values.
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
  IF(UPPER(event_type) IN ('PRESENTED', 'SURFACED', 'SUGGESTED', 'SEARCHRESULT'), 1, 0) AS is_presented,
  IF(UPPER(event_type) IN ('CLICKED', 'OPENED', 'VIEWED', 'COPIED', 'USED', 'DOCUMENTVIEWED'), 1, 0) AS is_clicked
FROM `your_project.your_genesys_dataset.AGENT_ASSIST_ARTICLE_FACT`
WHERE event_ts IS NOT NULL
  AND user_id IS NOT NULL
*/
;
