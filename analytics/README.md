# Agent Assist and Checklist reporting (BigQuery)

One row per **agent per day**, combining Genesys conversation performance with Agent Assist (knowledge articles) and Checklist activity. Looker sits on this mart plus two unnest views for article-level and checklist-type analysis.

## What to run

| Order | File | Object |
| --- | --- | --- |
| 1 | `bigquery/01_vw_agent_assist_article_events.sql` | Knowledge event view (stub until the article fact is mapped) |
| 2 | `bigquery/02_rpt_agent_assist_checklist_agent_day.sql` | Partitioned agent-day mart |
| 3 | `bigquery/03_vw_agent_assist_articles_unnest.sql` | Article / utterance grain for Looker |
| 4 | `bigquery/04_vw_checklists_unnest.sql` | Checklist-type grain for Looker |

Replace `your_project.your_genesys_dataset`, `your_project.your_reporting_dataset`, and `your_project.your_staff_dataset` before first run.

Set `params.start_date` in the mart to the AI go-live date for the initial backfill. The default 30-day window is only for a cheap test run. A scheduled `CREATE OR REPLACE` with a 30-day window **drops older history**, so production should either:

- backfill from go-live and then MERGE the last 2–3 days each night (late-arriving Genesys facts), or
- persist the full history table and let Looker filter `date`.

## Grain and join keys

| Source | Grain used |
| --- | --- |
| `CONVERSATIONS_SEGMENT_FACT` | Collapsed to **one agent session per customer**: `user_id` + `conversation_id`. Filter `purpose = 'agent'`. |
| Handle / talk / hold / ACW | `MAX()` across segments for that pair. Session timers are repeated on each segment; summing would inflate AHT. |
| Reporting date | `DATE(segment_start, 'Europe/London')` |
| Checklists launched | `AGENT_CHECKLIST_TRIGGER_FACT` (stand-in for `AGENT_CHECKLIST_FACT`, which was not in the extracts) |
| Checklist items | `AGENT_CHECKLIST_ITEM_FACT`, ticked if **agent or model** = `Ticked` |
| Checklist names | Latest row per `checklist_id` from `AGENT_CHECKLISTS` |
| Staff | `STAFF` on `user_id` → name, team, department, site, business_area |

Transfers: the same `conversation_id` can have several agents. Each agent still gets their own contact row for that conversation, which is the intended “unique agent session per contact”.

## Staff table contract

Adjust column names in `dim_staff` if they differ.

| Column | Use |
| --- | --- |
| `user_id` | Genesys user id (join key) |
| `agent_name` | Agent Name |
| `team` | Team (falls back to `team_id` from the segment fact) |
| `department` | Department |
| `site` | Site |
| `business_area` | Optional extra breakdown |

## Agent Assist knowledge gap

The segment extract has `AGENT_ASSISTANT_ID` populated but `KNOWLEDGE_BASEIDS` empty, and there is no article name / click / utterance table in the files provided.

Until `01_vw_agent_assist_article_events.sql` is pointed at the real knowledge event fact:

- `agent_assist_used` will be **No** unless `KNOWLEDGE_BASEIDS` starts landing
- `articles_presented`, `articles_clicked`, article name, and utterance will be 0 / empty
- `contacts_with_assistant_assigned` still shows how many contacts had an assistant configured

Map the view to whatever table holds presented vs clicked events. Suggested `event_type` mapping is in that file.

**Used (Yes/No)** on the mart means the agent had at least one article presented or clicked that day. Contact-level split columns still allow AHT/hold comparison on mixed days.

## Checklist completion

| Status | Rule |
| --- | --- |
| Fully completed | Every presented item ticked (agent or model) |
| Partially completed | At least one item ticked, but not all |
| Abandoned | Launched or present with zero items ticked (includes trigger with no item activity) |

Launch rate in Looker: `SUM(contacts_with_checklist) / SUM(contacts_handled)`.

## Looker explore

**Primary explore:** `rpt_agent_assist_checklist_agent_day`

Filters: `date`, `department`, `team`, `agent_name`, `site`, `business_area`, `ai_capability`, `agent_assist_used`, `checklists_used`. Queue / journey / call type are not on the segment extract; add them to `agent_contacts` when those attributes are available.

### Measures (always SUM, then divide)

Do not average `aht_seconds` across agents. That is an unweighted average of averages.

| Business metric | Looker |
| --- | --- |
| Contacts handled | `SUM(contacts_handled)` |
| Agent Assist interactions (presented) | `SUM(articles_presented)` |
| Suggestions accepted / used | `SUM(articles_clicked)` |
| Agent Assist adoption (contacts) | `SUM(contacts_with_agent_assist) / SUM(contacts_handled)` |
| Agent Assist adoption (agent-days) | `COUNT(CASE WHEN agent_assist_used = 'Yes' THEN user_id END) / COUNT(user_id)` |
| Distinct agents using Agent Assist | `COUNT DISTINCT user_id WHERE agent_assist_used = 'Yes'` |
| Checklist launch rate | `SUM(contacts_with_checklist) / SUM(contacts_handled)` |
| Checklist completion rate | `SUM(checklists_fully_completed) / SUM(checklists_launched)` |
| Checklist abandonment rate | `SUM(checklists_abandoned) / SUM(checklists_launched)` |
| AHT | `SUM(handle_time_seconds) / SUM(contacts_handled)` |
| AHT with Agent Assist | `SUM(handle_time_with_agent_assist_seconds) / SUM(contacts_with_agent_assist)` |
| AHT without Agent Assist | `SUM(handle_time_without_agent_assist_seconds) / SUM(contacts_without_agent_assist)` |
| Hold with vs without | Same pattern on `hold_time_*` |
| ACW with vs without | Same pattern on `acw_time_*` |
| Hold-time saving | AHT/hold without minus with (same date / team filters) |

Times are **seconds**. Convert in Looker (`/ 60.0`) if the report should show minutes.

### Article and checklist type explores

- Most / least used articles, utterance that called the article: `vw_agent_assist_articles_unnest`
- Completion by checklist type: `vw_checklists_unnest`

Example tiles:

- Team X had 5,215 Agent Assist articles presented → `SUM(articles_presented)` filtered to that team
- Team X used Agent Assist articles 250 times → `SUM(articles_clicked)`
- Checklist XYZ fully completed 110 times → `SUM(checklists_fully_completed)` on the unnest view, filtered to that name
- Checklist XYZ partially completed 357 times → `SUM(checklists_partially_completed)`

Nested columns `agent_assist_articles` and `checklists` on the mart are also available if you prefer to UNNEST in Looker rather than use the views. Pipe-delimited `agent_assist_article_names` / `checklist_names` are there for table downloads.

## Required output fields

| Requested field | Mart column |
| --- | --- |
| Date | `date` |
| Agent Name | `agent_name` |
| Team | `team` |
| Department | `department` |
| Site | `site` |
| AI (Knowledge / Checklists) | `ai_capability` |
| Number of articles | `articles_presented` |
| Number clicked on | `articles_clicked` |
| Article name | nested `agent_assist_articles.article_name` (or unnest view) |
| Phrase / utterance | nested `agent_assist_articles.utterances` |
| Total checklists | `checklists_launched` |
| Fully completed | `checklists_fully_completed` |
| Partially completed | `checklists_partially_completed` |
| Name of checklist | nested `checklists.checklist_name` |
| Talk / Hold / ACW / AHT | `talk_time_seconds`, `hold_time_seconds`, `acw_time_seconds`, `handle_time_seconds` / `aht_seconds` |
