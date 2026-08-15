-- =============================================================================
-- vw_conversation_attributes
-- Grain : one row per conversation_id
-- Used by: 03_build_agent_assist_checklist_report.sql
--
-- WHY THIS VIEW EXISTS
--   The acceptance criteria ask for breakdowns by queue, call type / journey
--   and business area, and for customer outcome measures. None of those live on
--   CONVERSATIONS_SEGMENT_FACT, so they are isolated behind this one contract.
--   Map it to whatever holds routing and outcome attributes (typically a
--   conversation summary fact joined to the queue and wrap-up dimensions).
--
--   While unmapped it returns zero rows. The report LEFT JOINs it, so the
--   queue / call type / journey columns are simply NULL and everything else is
--   unaffected.
--
-- CONTRACT
--   conversation_id STRING
--   queue_name      STRING  routing queue that delivered the contact
--   call_type       STRING  e.g. Sales, Service, Claims
--   journey         STRING  customer journey / intent grouping
--   business_area   STRING  optional conversation-level business area
--   outcome         STRING  wrap-up / disposition, used for outcome measures
--   is_resolved     INT64   1 when the wrap-up indicates a resolved contact
--
--   Must be unique on conversation_id. If the source can emit several rows per
--   conversation, deduplicate here (see the commented template) rather than in
--   the report, so the report never fans out.
-- =============================================================================

CREATE OR REPLACE VIEW `your_project.your_reporting_dataset.vw_conversation_attributes` AS

SELECT
  CAST(NULL AS STRING) AS conversation_id,
  CAST(NULL AS STRING) AS queue_name,
  CAST(NULL AS STRING) AS call_type,
  CAST(NULL AS STRING) AS journey,
  CAST(NULL AS STRING) AS business_area,
  CAST(NULL AS STRING) AS outcome,
  CAST(NULL AS INT64)  AS is_resolved
FROM UNNEST([STRUCT(TRUE AS placeholder)])
WHERE FALSE

/*
-- ---------------------------------------------------------------------------
-- TEMPLATE - one row per conversation, latest attributes win.
-- ---------------------------------------------------------------------------
SELECT
  c.conversation_id,
  q.queue_name,
  c.call_type,
  c.journey,
  c.business_area,
  w.wrapup_name AS outcome,
  IF(w.wrapup_name IN ('Resolved', 'Query Answered', 'Sale Completed'), 1, 0) AS is_resolved
FROM `your_project.your_genesys_dataset.CONVERSATIONS_FACT` AS c
LEFT JOIN `your_project.your_genesys_dataset.QUEUES` AS q
  ON q.queue_id = c.queue_id
LEFT JOIN `your_project.your_genesys_dataset.WRAPUP_CODES` AS w
  ON w.wrapup_id = c.wrapup_id
QUALIFY ROW_NUMBER() OVER (
  PARTITION BY c.conversation_id
  ORDER BY c.last_modified DESC
) = 1
*/
;
