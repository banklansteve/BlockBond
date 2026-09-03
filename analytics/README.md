# Agent Assist and Checklist reporting (BigQuery)

Reporting backend for Genesys **Agent Assist (knowledge)** and **Checklists**, rolled up to **one row per agent per day** and shaped for Looker so adoption, engagement, content usage and the AHT / hold / ACW impact can all be reported from the same mart.

For the checklist-first implementation, use:

- `bigquery/07_checklist_agent_day.sql` — focused, one-agent-per-day checklist mart;
- `CHECKLIST_PROCESS.md` — end-to-end checklist definitions, flow, cost controls and Looker measures; and
- `tests/run_checklist_agent_day_tests.py` — executable grain and metric tests.

## Files, in run order

| Order | File | Object | Notes |
| --- | --- | --- | --- |
| 1 | `bigquery/01_vw_agent_assist_article_events.sql` | `vw_agent_assist_article_events` | Contract for knowledge events. Ships as an empty stub. |
| 2 | `bigquery/02_vw_conversation_attributes.sql` | `vw_conversation_attributes` | Contract for queue / call type / journey / outcome. Ships as an empty stub. |
| 3 | `bigquery/03_build_agent_assist_checklist_report.sql` | `int_agent_ai_contact`, `rpt_agent_assist_checklist_agent_day` | The build. One script, temp table per stage. |
| 4 | `bigquery/04_vw_agent_assist_articles_unnest.sql` | `vw_agent_assist_articles_unnest` | Article / utterance grain for Looker. |
| 5 | `bigquery/05_vw_checklists_unnest.sql` | `vw_checklists_unnest` | Checklist type grain for Looker. |
| 6 | `bigquery/06_qa_checks.sql` | assertions + summary | Run after every build; fails the job on a broken mart. |
|  | `tests/run_bigquery_tests.py` | local test run | Executes the shipped SQL against a BigQuery emulator. |

Replace this placeholder before the first run:

- `your_project.your_reporting_dataset` - the dataset the mart and views will be written to (not created yet)

The Genesys source tables are referenced by the names on the extracts. Set the scheduled query's **default dataset** to the warehouse dataset that holds them. Staff is fully qualified.

| Table | Dataset | Columns used |
| --- | --- | --- |
| `CONVERSATIONS_SEGMENT_FACT` | default (Genesys warehouse) | `CONVERSATION_ID`, `CONVERSATION_START`, `USER_ID`, `PURPOSE`, `MEDIA_TYPE`, `SEGMENT_START`, `SEGMENT_END`, `HANDLE_TIME`, `TALK_TIME`, `HELD_TIME`, `ACW_TIME`, `KNOWLEDGE_BASEIDS`, `TEAM_ID`, `AGENT_ASSISTANT_ID` |
| `AGENT_CHECKLISTS` | default | `CHECKLIST_ID`, `CHECKLIST_NAME`, `LANGUAGE`, `DATE_MODIFIED`, `LAST_MODIFIED` |
| `AGENT_CHECKLIST_ITEMS` | default | `CHECKLIST_ID`, `CHECKLIST_ITEM_ID`, `IMPORTANT`, `LAST_MODIFIED` |
| `AGENT_CHECKLIST_ITEM_FACT` | default | `START_DATE_TIME_KEY`, `CONVERSATION_ID`, `USER_ID`, `CHECKLIST_ID`, `CHECKLIST_ITEM_ID`, `ITEM_NAME`, `STATE_FROM_AGENT`, `STATE_FROM_MODEL`, `IMPORTANT`, `LAST_MODIFIED_IN_ACW`, `DATE_LAST_MODIFIED_BY_AGENT` |
| `AGENT_CHECKLIST_TRIGGER_FACT` | default | `CONVERSATION_ID`, `SESSION_ID`, `USER_ID`, `CHECKLIST_ID`, `TRIGGER_TYPE`, `TRIGGER_DATE` |
| `customer_data.staff_list` | `customer_data` | `user_id`, `name`, `login_id`, `department`, `team_id`, `site`, plus the month key (`month_date`) |

`AGENT_CHECKLIST_FACT` was listed in the original brief but was not in the extracts, so launches come from `AGENT_CHECKLIST_TRIGGER_FACT`.

## Reporting window

Declared at the top of the build script, so a period change is a two line edit:

```sql
SET end_date   = DATE_SUB(report_today, INTERVAL 1 DAY);                        -- yesterday
SET start_date = DATE_TRUNC(DATE_SUB(report_today, INTERVAL 3 MONTH), MONTH);   -- 1st of the month, 3 months back
```

Run on 15 Aug 2026 that gives **2026-05-01 to 2026-08-14**. For a fixed period or a backfill, uncomment the two example `SET` lines and set the dates. `reporting_timezone` defaults to `Europe/London`, so days match the UK working day rather than UTC.

The script uses `CREATE OR REPLACE TABLE`, so each run republishes the whole window. To keep history longer than the window, either widen `start_date` to the AI go-live date or convert Block 8 to a `MERGE` on `date` + `user_id` and keep the rolling window as the incremental slice.

## How the build is organised

One script, one temp table per stage, so each stage is materialised once and reused instead of being re-evaluated inside a long CTE chain. CTEs are still used inside a block where the steps are part of the same piece of logic.

| Block | Temp table | What it does |
| --- | --- | --- |
| 0 | - | Declares the window variables |
| 1 | `dim_checklist` | Latest version per checklist, plus configured item counts |
| 2 | `dim_staff` | `customer_data.staff_list`, one row per user per month |
| 3 | `agent_contact` | Collapses the sessional segment fact to one agent session per contact |
| 3b | `contact_date` | Contact date lookup, so AI activity lands on the contact's day |
| 4 / 4b | `knowledge_event`, `knowledge_by_contact` | Articles presented / clicked, per event and per contact |
| 5 / 5b | `checklist_instance`, `checklist_by_contact` | Launches, ticks, completion status |
| 6 | - | Writes `int_agent_ai_contact` (contact grain) |
| 7 | `agent_day_spine`, `knowledge_by_agent_day`, `checklist_by_agent_day`, `contact_by_agent_day` | Agent-day roll-ups and nested arrays |
| 8 | - | Writes `rpt_agent_assist_checklist_agent_day` (agent-day grain) |

Efficiency choices: the segment scan is pruned on `conversation_start` (the partition column) as well as filtered on the reporting date; the versioned dimensions are reduced with `QUALIFY` before any join, so nothing fans out; each fact is aggregated to contact grain before it meets another fact; and the two published tables are partitioned by `date` and clustered on the columns Looker filters on.

## Grain rules

**Contacts.** `CONVERSATIONS_SEGMENT_FACT` is sessional: one conversation appears several times for the same agent (hold, consult, transfer back). Genesys stamps the session-level timers on every segment of a session, so the build groups segments by their timer set per agent and conversation. Segments of one session collapse to a single row; a genuinely separate session for the same agent and customer keeps its own timers and is added. `MAX()` would silently drop the second session and `SUM()` over raw segments would multiply one session by its segment count. `contacts_handled` counts distinct conversations, `agent_sessions` counts sessions.

Transfers keep one row per agent per conversation, which is the requested unique agent session per contact. `contacts_transferred_or_conferenced` flags contacts that involved more than one agent.

**Checklist instances.** One checklist per agent per contact. Trigger rows give launches, item rows give completion, joined with `FULL OUTER JOIN` so a checklist still counts when only one side landed. Re-triggers are collapsed into the instance and counted separately as `checklist_trigger_events`, so a re-fire never inflates completion rates.

| Status | Rule |
| --- | --- |
| `fully_completed` | Every logged item ticked |
| `partially_completed` | At least one logged item ticked, but not all |
| `abandoned` | Launched (or present) with nothing ticked |

An item counts as ticked when **the agent or the model** marked it `Ticked`. The extracts contain items the model ticked while the agent column stayed `Unticked`, so counting the agent column alone understates completion. Both are kept separately (`items_ticked_by_agent`, `items_ticked_by_model`).

`AGENT_CHECKLIST_ITEM_FACT` only logs the items that were evaluated during the conversation, not the whole checklist, so completion is measured against logged items. `checklist_items_configured` is carried through if you prefer the stricter "against every configured item" basis; `vw_checklists_unnest` exposes both.

## Source tables and known gaps

| Source | Used for | State |
| --- | --- | --- |
| `CONVERSATIONS_SEGMENT_FACT` | contacts, talk / hold / ACW / handle, assistant id | available |
| `AGENT_CHECKLIST_TRIGGER_FACT` | checklist launches | available |
| `AGENT_CHECKLIST_ITEM_FACT` | ticks, completion, time spent | available |
| `AGENT_CHECKLISTS` / `AGENT_CHECKLIST_ITEMS` | checklist and item names, configured counts | available |
| `customer_data.staff_list` | agent name, login, department, team_id, site | monthly grain: joined on `user_id` + calendar month |
| `AGENT_CHECKLIST_FACT` | checklist presented | **not in the extracts** - trigger fact stands in |
| Agent Assist knowledge events | article name, click, utterance | **not available** - map `vw_agent_assist_article_events` |
| Queue / call type / journey / outcome | filters and outcome measures | **not available** - map `vw_conversation_attributes` |

Until the knowledge feed is mapped, `agent_assist_used` reports `No` and article measures are zero, except where `KNOWLEDGE_BASEIDS` on the segment fact is populated - that is used as a fallback "presented" signal and is skipped for any contact already covered by mapped events, so the two can never double count. `AGENT_ASSISTANT_ID` is populated today and is reported separately as `contacts_with_assistant_configured` (an assistant was attached, which is not the same as an article being used).

## Acceptance criteria mapping

Everything below is additive at agent-day grain. In Looker, sum the numerator and the denominator, then divide.

### Agent Assist

| Requirement | How |
| --- | --- |
| Number of Agent Assist interactions | `SUM(contacts_with_agent_assist)` |
| Suggestions generated | `SUM(articles_presented)` |
| Suggestions accepted / used | `SUM(articles_clicked)` |
| Adoption rate (contacts) | `SUM(contacts_with_agent_assist) / SUM(contacts_handled)` |
| Adoption rate (agents) | `COUNT(DISTINCT user_id WHERE agent_assist_used = 'Yes') / COUNT(DISTINCT user_id)` |
| Usage by agent / team / department / site | group by `agent_name`, `team`, `department`, `site` |
| Usage trend over time | group by `date` |
| Articles per call | `SUM(articles_presented) / SUM(contacts_handled)` |
| Number of articles clicked | `SUM(articles_clicked)` |
| Article name | `vw_agent_assist_articles_unnest.article_name` |
| Phrase / utterance that called the article | `vw_agent_assist_articles_unnest.utterance_phrases` |
| Most / least used articles | `vw_agent_assist_articles_unnest`, order by `SUM(articles_presented)` or `SUM(articles_clicked)` |

### Checklists

| Requirement | How |
| --- | --- |
| Total number of checklists | `SUM(checklists_launched)` |
| Launch rate | `SUM(contacts_with_checklist) / SUM(contacts_handled)` |
| Completion rate | `SUM(checklists_fully_completed) / SUM(checklists_launched)` |
| Abandonment rate | `SUM(checklists_abandoned) / SUM(checklists_launched)` |
| Fully completed | `SUM(checklists_fully_completed)` |
| Partially completed | `SUM(checklists_partially_completed)` |
| Completion by checklist type | `vw_checklists_unnest`, group by `checklist_name` |
| Name of checklist | `vw_checklists_unnest.checklist_name`, or nested `checklists` on the mart |
| Usage by agent / team | group by `agent_name` / `team` |
| Time spent on checklist | `SUM(checklist_time_spent_seconds)` |

### Operational performance

| Requirement | How |
| --- | --- |
| AHT | `SUM(handle_time_seconds) / SUM(contacts_handled)` |
| AHT comparison | `SUM(handle_time_with_agent_assist_seconds) / SUM(contacts_with_agent_assist)` against the `without` pair |
| Hold time comparison | same pattern on `hold_time_with_/without_*` |
| After call work comparison | same pattern on `acw_time_with_/without_*` |
| Talk time | `SUM(talk_time_seconds)` |
| Hold time saving | hold without minus hold with, on the same filters |
| Productivity | `SUM(contacts_handled) * 3600 / SUM(handle_time_seconds)` contacts per handled hour |
| Customer outcome | `SUM(contacts_resolved) / SUM(contacts_handled)`, plus `contacts_transferred_or_conferenced`. Resolution needs `vw_conversation_attributes` mapped. |

Because the with / without split is calculated per contact and then summed, an agent who used the tools on some calls and not others is still counted correctly on both sides. The splits reconcile exactly to the totals, which QA check 6 asserts.

### Filters and breakdowns

| Filter | Where |
| --- | --- |
| Date range, department, team, agent, site, business area | mart columns |
| Checklist type | `vw_checklists_unnest.checklist_name` |
| Queue, call type / journey | nested `queues` / `call_types` / `journeys` on the mart for display; filter on `int_agent_ai_contact` for a true per-queue cut |
| Agent Assist used yes / no | `agent_assist_used`, `checklists_used`, `any_ai_used`, `ai_capability` |

A queue or journey filter cannot be applied at agent-day grain without splitting the row, which is why `int_agent_ai_contact` exists: same measures, contact grain, one row per agent per conversation. Use it for queue-level or call-type-level explores and keep the mart for everything else.

## Looker guidance

Times are **seconds**; divide by 60 in Looker if the report shows minutes.

Define AHT, hold, ACW, adoption and completion as **ratios of two sums**, never as `AVG` of the per-row rate columns (`aht_seconds`, `checklist_completion_rate` and friends). Those columns are correct for a single agent-day and become an unweighted average of averages the moment they are aggregated.

Example tiles from the brief:

- Team X had 5,215 Agent Assist articles presented - `SUM(articles_presented)`, filtered to the team
- Team X used Agent Assist articles 250 times - `SUM(articles_clicked)`
- Checklist XYZ fully completed 110 times - `SUM(checklists_fully_completed)` on `vw_checklists_unnest`, filtered to the name
- Checklist XYZ partially completed 357 times - `SUM(checklists_partially_completed)`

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
| Article name | nested `agent_assist_articles.article_name` |
| Phrase / utterance | nested `agent_assist_articles.utterances` |
| Total number of checklists | `checklists_launched` |
| Checklists fully completed | `checklists_fully_completed` |
| Checklists partially completed | `checklists_partially_completed` |
| Name of checklist | nested `checklists.checklist_name` |
| Talk Time | `talk_time_seconds` |
| Hold Time | `hold_time_seconds` |
| ACW | `acw_time_seconds` |
| AHT | `handle_time_seconds`, `aht_seconds` |

## QA and testing

`bigquery/06_qa_checks.sql` runs 13 `ASSERT` checks after each build: agent-day and contact grain uniqueness, no NULL keys, rows inside the declared window, no negative durations, talk + hold + ACW within handle time, with / without splits reconciling to totals, completion statuses summing to launches, nested arrays agreeing with the flat columns, clicks not exceeding presentations, flags agreeing with counts, and mart-to-contact-table reconciliation. A failed assertion fails the job, so a scheduled run stops instead of publishing a broken mart. The trailing `SELECT` is a run summary; watch `agent_days_without_conversation_data` (AI activity whose segments have not landed) and `unmapped_staff_days` (staff table gaps).

`tests/run_bigquery_tests.py` runs the shipped SQL locally against the [goccy BigQuery emulator](https://github.com/goccy/bigquery-emulator), which uses the real ZetaSQL parser:

```bash
go install github.com/goccy/bigquery-emulator/cmd/bigquery-emulator@latest

# built-in synthetic fixtures covering the edge cases
python3 analytics/tests/run_bigquery_tests.py

# the real Genesys extracts
python3 analytics/tests/run_bigquery_tests.py --csv-dir /path/to/csv/extracts
```

Each run executes two passes - contract views unmapped (today's production state) and mapped (after the feeds land) - and checks the output three ways: the production QA assertions, the declared window resolving to the expected dates, and a comparison of **every agent-day row** against a reference implementation written independently in Python, so a mistake in the SQL cannot be confirmed by the SQL itself.

Last run: 85/85 checks passed on the real extracts, and on synthetic fixtures covering repeated segment timers, an agent handling the same customer twice, transfers, blank timers, checklists fully / partially / not completed, model-only ticks, a checklist missing from the dimension, superseded checklist versions, an agent with no AI activity, and AI activity for an agent-day with no conversation rows.

The emulator is slower and more memory hungry than BigQuery, so `--csv-dir` runs are subsampled to whole conversations (`--limit-segments`, default 2500; `0` loads everything).
