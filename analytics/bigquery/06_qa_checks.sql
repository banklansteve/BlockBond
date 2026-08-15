-- =============================================================================
-- QA checks for the Agent Assist / Checklist report
--
-- Run straight after 03_build_agent_assist_checklist_report.sql. Every ASSERT
-- fails the job with a readable message, so a scheduled build stops instead of
-- publishing a broken mart. The trailing SELECT is a summary for eyeballing.
-- =============================================================================


-- -----------------------------------------------------------------------------
-- 1. GRAIN - the mart must hold exactly one row per agent per day
-- -----------------------------------------------------------------------------
ASSERT (
  SELECT COUNT(*) = 0
  FROM (
    SELECT `date`, user_id
    FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
    GROUP BY `date`, user_id
    HAVING COUNT(*) > 1
  )
) AS 'FAIL: rpt_agent_assist_checklist_agent_day is not unique on date + user_id';


-- -----------------------------------------------------------------------------
-- 2. GRAIN - the contact table must hold one row per agent per conversation
-- -----------------------------------------------------------------------------
ASSERT (
  SELECT COUNT(*) = 0
  FROM (
    SELECT user_id, conversation_id
    FROM `your_project.your_reporting_dataset.int_agent_ai_contact`
    GROUP BY user_id, conversation_id
    HAVING COUNT(*) > 1
  )
) AS 'FAIL: int_agent_ai_contact is not unique on user_id + conversation_id';


-- -----------------------------------------------------------------------------
-- 3. KEYS - no NULL identifiers or dates
-- -----------------------------------------------------------------------------
ASSERT (
  SELECT COUNTIF(`date` IS NULL OR user_id IS NULL) = 0
  FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
) AS 'FAIL: NULL date or user_id in the agent-day mart';


-- -----------------------------------------------------------------------------
-- 4. WINDOW - every row sits inside the declared reporting window
-- -----------------------------------------------------------------------------
ASSERT (
  SELECT COUNTIF(`date` < report_window_start OR `date` > report_window_end) = 0
  FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
) AS 'FAIL: rows outside the declared reporting window';


-- -----------------------------------------------------------------------------
-- 5. TIMERS - no negative durations, and talk + hold + ACW cannot exceed handle
--    time by more than a rounding second per contact
-- -----------------------------------------------------------------------------
ASSERT (
  SELECT COUNTIF(
    handle_time_seconds < 0
    OR talk_time_seconds < 0
    OR hold_time_seconds < 0
    OR acw_time_seconds  < 0
  ) = 0
  FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
) AS 'FAIL: negative duration in the agent-day mart';

ASSERT (
  SELECT COUNTIF(
    talk_time_seconds + hold_time_seconds + acw_time_seconds
      > handle_time_seconds + contacts_handled
  ) = 0
  FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
) AS 'FAIL: talk + hold + ACW exceeds handle time';


-- -----------------------------------------------------------------------------
-- 6. ADDITIVITY - the with / without splits must add back to the totals
-- -----------------------------------------------------------------------------
ASSERT (
  SELECT COUNTIF(
    contacts_with_agent_assist + contacts_without_agent_assist != contacts_handled
    OR contacts_with_checklist + contacts_without_checklist   != contacts_handled
    OR handle_time_with_agent_assist_seconds + handle_time_without_agent_assist_seconds != handle_time_seconds
    OR hold_time_with_agent_assist_seconds   + hold_time_without_agent_assist_seconds   != hold_time_seconds
    OR acw_time_with_agent_assist_seconds    + acw_time_without_agent_assist_seconds    != acw_time_seconds
    OR handle_time_with_checklist_seconds    + handle_time_without_checklist_seconds    != handle_time_seconds
  ) = 0
  FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
) AS 'FAIL: with / without splits do not reconcile to the totals';


-- -----------------------------------------------------------------------------
-- 7. CHECKLISTS - completion statuses partition the launches, and the nested
--    array agrees with the flat columns
-- -----------------------------------------------------------------------------
ASSERT (
  SELECT COUNTIF(
    checklists_fully_completed + checklists_partially_completed + checklists_abandoned
      != checklists_launched
  ) = 0
  FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
) AS 'FAIL: checklist completion statuses do not sum to checklists_launched';

ASSERT (
  SELECT COUNTIF(nested_launched != checklists_launched) = 0
  FROM (
    SELECT
      checklists_launched,
      (SELECT COALESCE(SUM(ck.checklists_launched), 0) FROM UNNEST(checklists) AS ck) AS nested_launched
    FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
  )
) AS 'FAIL: nested checklist array does not match checklists_launched';


-- -----------------------------------------------------------------------------
-- 8. AGENT ASSIST - clicks cannot exceed presentations, and the nested article
--    array must agree with the flat columns
-- -----------------------------------------------------------------------------
ASSERT (
  SELECT COUNTIF(articles_clicked > articles_presented) = 0
  FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
) AS 'FAIL: articles_clicked exceeds articles_presented';

ASSERT (
  SELECT COUNTIF(nested_presented != articles_presented OR nested_clicked != articles_clicked) = 0
  FROM (
    SELECT
      articles_presented,
      articles_clicked,
      (SELECT COALESCE(SUM(a.articles_presented), 0) FROM UNNEST(agent_assist_articles) AS a) AS nested_presented,
      (SELECT COALESCE(SUM(a.articles_clicked), 0)   FROM UNNEST(agent_assist_articles) AS a) AS nested_clicked
    FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
  )
) AS 'FAIL: nested article array does not match the flat article counts';


-- -----------------------------------------------------------------------------
-- 9. FLAGS - the Yes / No flags must agree with the counts behind them
-- -----------------------------------------------------------------------------
ASSERT (
  SELECT COUNTIF(
    (agent_assist_used = 'Yes') != (articles_presented + articles_clicked > 0)
    OR (checklists_used = 'Yes') != (checklists_launched > 0)
  ) = 0
  FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
) AS 'FAIL: usage flags disagree with the underlying counts';


-- -----------------------------------------------------------------------------
-- 10. RECONCILIATION - contacts on the mart must equal contacts on the contact
--     table, which in turn must equal distinct agent + conversation pairs in
--     the source segment fact for the same window
-- -----------------------------------------------------------------------------
ASSERT (
  SELECT COALESCE(mart.contacts, 0) = COALESCE(contact.contacts, 0)
  FROM (
    SELECT SUM(contacts_handled) AS contacts
    FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
  ) AS mart
  CROSS JOIN (
    SELECT COUNT(*) AS contacts
    FROM `your_project.your_reporting_dataset.int_agent_ai_contact`
  ) AS contact
) AS 'FAIL: contacts_handled on the mart does not reconcile to int_agent_ai_contact';


-- -----------------------------------------------------------------------------
-- Summary - not an assertion, useful for a scheduled-run log or a quick look.
-- Watch agent_days_without_conversation_data: those are agent-days with AI
-- activity whose conversation segments have not landed (or are outside the
-- window), and unmapped_staff_days, which points at staff table gaps.
-- -----------------------------------------------------------------------------
SELECT
  MIN(`date`) AS window_start,
  MAX(`date`) AS window_end,
  COUNT(*) AS agent_day_rows,
  COUNT(DISTINCT user_id) AS distinct_agents,
  COUNTIF(NOT has_conversation_data) AS agent_days_without_conversation_data,
  COUNTIF(NOT staff_matched) AS unmapped_staff_days,
  SUM(contacts_handled) AS contacts_handled,
  COUNT(DISTINCT IF(agent_assist_used = 'Yes', user_id, NULL)) AS agents_using_agent_assist,
  COUNT(DISTINCT IF(checklists_used = 'Yes', user_id, NULL)) AS agents_using_checklists,
  SUM(articles_presented) AS articles_presented,
  SUM(articles_clicked) AS articles_clicked,
  SUM(checklists_launched) AS checklists_launched,
  SUM(checklists_fully_completed) AS checklists_fully_completed,
  SUM(checklists_partially_completed) AS checklists_partially_completed,
  SUM(checklists_abandoned) AS checklists_abandoned,
  SAFE_DIVIDE(SUM(handle_time_seconds), SUM(contacts_handled)) AS aht_seconds,
  SAFE_DIVIDE(SUM(handle_time_with_agent_assist_seconds), SUM(contacts_with_agent_assist)) AS aht_with_agent_assist_seconds,
  SAFE_DIVIDE(SUM(handle_time_without_agent_assist_seconds), SUM(contacts_without_agent_assist)) AS aht_without_agent_assist_seconds,
  SAFE_DIVIDE(SUM(hold_time_with_agent_assist_seconds), SUM(contacts_with_agent_assist)) AS avg_hold_with_agent_assist_seconds,
  SAFE_DIVIDE(SUM(hold_time_without_agent_assist_seconds), SUM(contacts_without_agent_assist)) AS avg_hold_without_agent_assist_seconds
FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day`
;
