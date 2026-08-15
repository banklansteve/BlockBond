-- =============================================================================
-- vw_checklists_unnest
-- Grain : agent + date + checklist type
--
-- Flattens the nested checklist list on the agent-day mart. Point Looker here
-- for completion by checklist type, e.g. "Checklist XYZ fully completed 110
-- times, partially completed 357 times".
--
-- Additive measures: SUM(checklists_launched), SUM(checklists_fully_completed),
-- SUM(checklists_partially_completed), SUM(checklists_abandoned).
-- The rate columns are per row; above one agent-day derive them from the sums.
-- =============================================================================

CREATE OR REPLACE VIEW `your_project.your_reporting_dataset.vw_checklists_unnest` AS
SELECT
  r.`date`,
  r.user_id,
  r.agent_name,
  r.team,
  r.department,
  r.site,
  r.business_area,
  ck.checklist_id,
  ck.checklist_name,
  ck.checklists_launched,
  ck.checklist_trigger_events,
  ck.checklists_fully_completed,
  ck.checklists_partially_completed,
  ck.checklists_abandoned,
  ck.items_logged,
  ck.items_ticked,
  ck.items_configured,
  ck.checklist_time_spent_seconds,
  SAFE_DIVIDE(ck.checklists_fully_completed, ck.checklists_launched) AS checklist_completion_rate,
  SAFE_DIVIDE(ck.checklists_partially_completed, ck.checklists_launched) AS checklist_partial_rate,
  SAFE_DIVIDE(ck.checklists_abandoned, ck.checklists_launched) AS checklist_abandonment_rate,
  SAFE_DIVIDE(ck.items_ticked, ck.items_logged) AS checklist_item_tick_rate,
  -- Stricter basis: ticked items against every item the checklist is configured with
  SAFE_DIVIDE(ck.items_ticked, ck.items_configured) AS checklist_configured_item_tick_rate
FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day` AS r
CROSS JOIN UNNEST(r.checklists) AS ck
;
