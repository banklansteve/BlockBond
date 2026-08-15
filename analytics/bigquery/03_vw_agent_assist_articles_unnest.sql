-- =============================================================================
-- vw_agent_assist_articles_unnest
-- Grain: agent + date + article
--
-- Use in Looker for most / least used articles, utterance analysis, and
-- statements such as "Team X had 5,215 articles presented and used 250".
-- Additive measures: SUM(articles_presented), SUM(articles_clicked).
--
-- Utterances stay as an array (and a pipe-delimited string) so summing
-- presented / clicked is not multiplied by the number of phrases.
-- =============================================================================

CREATE OR REPLACE VIEW `your_project.your_reporting_dataset.vw_agent_assist_articles_unnest` AS
SELECT
  r.date,
  r.user_id,
  r.agent_name,
  r.team,
  r.department,
  r.site,
  r.business_area,
  r.agent_assist_used,
  art.article_key,
  art.article_name,
  art.knowledge_base_id,
  art.articles_presented,
  art.articles_clicked,
  art.utterances,
  ARRAY_TO_STRING(art.utterances, ' | ') AS utterance_phrases
FROM `your_project.your_reporting_dataset.rpt_agent_assist_checklist_agent_day` AS r
INNER JOIN UNNEST(r.agent_assist_articles) AS art
;
