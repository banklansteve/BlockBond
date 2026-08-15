-- =============================================================================
-- vw_agent_assist_articles_unnest
-- Grain : agent + date + article
--
-- Flattens the nested article list on the agent-day mart. Point Looker here for
-- most used / least used articles and for the utterance that surfaced them.
--
-- Additive measures: SUM(articles_presented), SUM(articles_clicked).
-- Utterances stay as an array plus a pipe-delimited string, so a single article
-- surfaced by several phrases is not counted several times.
-- =============================================================================

CREATE OR REPLACE VIEW `your_project.your_reporting_dataset.vw_agent_assist_articles_unnest` AS
SELECT
  r.`date`,
  r.user_id,
  r.agent_name,
  r.team,
  r.department,
  r.site,
  r.business_area,
  art.article_key,
  art.article_name,
  art.knowledge_base_id,
  art.articles_presented,
  art.articles_clicked,
  art.utterances,
  ARRAY_TO_STRING(art.utterances, ' | ') AS utterance_phrases,
  SAFE_DIVIDE(art.articles_clicked, art.articles_presented) AS article_click_through_rate
FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day` AS r
CROSS JOIN UNNEST(r.agent_assist_articles) AS art
;
