-- =============================================================================
-- vw_checklists_unnest
-- Grain: agent + date + checklist type
--
-- Use in Looker for checklist launch / completion / abandonment by type,
-- e.g. "Checklist XYZ fully completed 110 times, partially completed 357".
-- Additive measures: SUM(checklists_launched / fully_completed / partial /
-- abandoned). Rates are derived in Looker from those sums.
-- =============================================================================

CREATE OR REPLACE VIEW `your_project.your_reporting_dataset.vw_checklists_unnest` AS
SELECT
  r.date,
  r.user_id,
  r.agent_name,
  r.team,
  r.department,
  r.site,
  r.business_area,
  r.checklists_used,
  ck.checklist_id,
  ck.checklist_name,
  ck.checklists_launched,
  ck.checklists_fully_completed,
  ck.checklists_partially_completed,
  ck.checklists_abandoned,
  ck.items_ticked,
  ck.items_total,
  ck.checklist_time_spent_seconds,
  SAFE_DIVIDE(ck.checklists_fully_completed, ck.checklists_launched) AS checklist_completion_rate,
  SAFE_DIVIDE(ck.checklists_abandoned, ck.checklists_launched) AS checklist_abandonment_rate
FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day` AS r
INNER JOIN UNNEST(r.checklists) AS ck
;
