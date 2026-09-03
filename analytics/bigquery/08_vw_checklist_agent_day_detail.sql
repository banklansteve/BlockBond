-- =============================================================================
-- LOOKER CHECKLIST-TYPE VIEW
--
-- Grain: reporting_date + user_id + checklist_id
--
-- The agent-day mart stays at one row per agent/day. This view unnests its
-- checklist array so Looker can rank checklist types and teams without writing
-- UNNEST logic in every Explore. All count fields remain additive.
-- =============================================================================
CREATE OR REPLACE VIEW
  `your_project.your_reporting_dataset.vw_checklist_agent_day_detail` AS
SELECT
  mart.reporting_date,
  mart.user_id,
  mart.team_id,
  checklist.checklist_id,
  checklist.checklist_name,
  checklist.configured_items,
  checklist.presentations AS checklists_presented,
  checklist.conversations_presented,
  checklist.used AS checklists_used,
  checklist.used_by_agent AS checklists_used_by_agent,
  checklist.used_by_model AS checklists_used_by_model,
  checklist.used_by_both AS checklists_used_by_both,
  checklist.used_agent_only AS checklists_used_agent_only,
  checklist.used_model_only AS checklists_used_model_only,
  checklist.fully_completed AS checklists_fully_completed,
  checklist.partially_completed AS checklists_partially_completed,
  checklist.not_used AS checklists_not_used,
  checklist.items_logged,
  checklist.items_ticked_any,
  checklist.items_ticked_by_agent,
  checklist.items_ticked_by_model,
  checklist.trigger_types,
  SAFE_DIVIDE(
    checklist.used,
    checklist.presentations
  ) AS checklist_usage_rate,
  SAFE_DIVIDE(
    checklist.fully_completed,
    checklist.presentations
  ) AS checklist_completion_rate
FROM `your_project.your_reporting_dataset.rpt_checklist_agent_day` AS mart
CROSS JOIN UNNEST(mart.checklists) AS checklist;
