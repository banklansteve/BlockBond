# End-to-end process: Agent Assist and Checklist reporting

This is the working note for how the report is built, why it is shaped this way, and how Looker should consume it. The SQL itself lives in `analytics/bigquery/`.

## 1. What the business asked for

Customer Operations invested in Genesys Agent Assist (knowledge articles) and Checklists. There was no reliable way to see adoption, usage, or whether the tools improved handle time and hold time.

The report must answer, for any date range, team, department, site or agent:

- How many contacts did each agent handle, and what were talk / hold / ACW / AHT?
- Did the agent use Agent Assist that day (Yes / No), and which articles were presented, clicked, and triggered by which phrase?
- How many checklists were launched, fully completed, partially completed, or abandoned, and by checklist name?
- Did agents who used the tools handle contacts faster or hold customers for less time than agents who did not?

Looker examples that must fall out of additive measures:

- Team X had 5,215 Agent Assist articles presented
- Team X used Agent Assist articles 250 times
- Checklist XYZ fully completed 110 times, partially completed 357 times

Grain required: **one row per agent per day**.

## 2. What data we actually have

| Table | What it is | Used for |
| --- | --- | --- |
| `CONVERSATIONS_SEGMENT_FACT` | Sessional fact of everyone in a conversation | Contacts, talk, hold, ACW, handle time, assistant id |
| `AGENT_CHECKLISTS` | Versioned checklist names | Display name of each checklist |
| `AGENT_CHECKLIST_ITEMS` | Versioned item catalogue | How many items a checklist is configured with |
| `AGENT_CHECKLIST_ITEM_FACT` | Items ticked / unticked on a live contact | Completion, partial, abandoned |
| `AGENT_CHECKLIST_TRIGGER_FACT` | When and why a checklist fired | Launches (`ConversationStart` or `Intent`) |
| `customer_data.staff_list` | One row per agent per month | Name, login, department, team_id, site |
| Agent Assist knowledge events | Article name, click, utterance | **Not in the extracts** — isolated behind a contract view |
| `AGENT_CHECKLIST_FACT` | Checklist presented | **Not in the extracts** — trigger fact stands in |
| Queue / call type / journey | Routing attributes | **Not on the segment extract** — isolated behind a contract view |

`CONVERSATIONS_SEGMENT_FACT` is sessional: the same `CONVERSATION_ID` + `USER_ID` can appear several times (hold, consult, transfer back). Genesys stamps the session-level timers on every segment of a session, so summing raw segments would inflate AHT, and taking `MAX()` would drop a genuine second handle of the same customer.

`customer_data.staff_list` is monthly. A join on `user_id` alone over a year would multiply every contact by 12.

`KNOWLEDGE_BASEIDS` on the segment extract is empty. `AGENT_ASSISTANT_ID` is populated and means an assistant was *configured*, not that an article was used.

## 3. What the code produces

Two published tables and two Looker-facing views:

1. **`int_agent_ai_contact`** — one row per agent per customer contact. Audit layer, and the table to filter by queue / call type / journey once those attributes are mapped.
2. **`rpt_agent_assist_checklist_agent_day`** — one row per agent per day. This is the Looker explore for almost everything else.
3. **`vw_agent_assist_articles_unnest`** — one row per agent per day per article (most / least used, utterance).
4. **`vw_checklists_unnest`** — one row per agent per day per checklist type (completion by name).

All measures on the mart are **additive**. Looker sums numerators and denominators, then divides. It must not average the per-row rate columns (`aht_seconds`, `checklist_completion_rate`, …), or the figure becomes an unweighted average of averages.

## 4. How the build runs (end to end)

The build is one BigQuery **script**, not one giant SELECT. Each stage writes a TEMP table so BigQuery materialises it once. CTEs are used only inside a stage, where the steps are the same piece of logic.

```
start_date / end_date
        |
        v
Block 1  dim_checklist          latest name + configured item counts
Block 2  dim_staff              one row per user_id per month (window only)
Block 3  agent_contact          one agent session per customer contact
Block 3b contact_date           (user_id, conversation_id) -> reporting date
Block 4  knowledge_event        articles presented / clicked
Block 4b knowledge_by_contact
Block 5  checklist_instance     launched / full / partial / abandoned
Block 5b checklist_by_contact
Block 6  int_agent_ai_contact   published contact grain
Block 7  agent-day roll-ups     nested article and checklist arrays
Block 8  rpt_..._agent_day      published agent-day mart
        |
        v
06_qa_checks.sql                13 ASSERTs; job fails if grain or maths break
```

### Block 0 — reporting window

Declared variables, not hardcoded dates:

- `end_date` = yesterday (London)
- `start_date` = first day of the month, three months back

Run on 15 Aug 2026 that is **2026-05-01 to 2026-08-14**. Timestamp bounds are widened by a day so a contact that starts late on the previous day is still found on the partition column (`CONVERSATION_START`).

### Block 1 — checklist dimension

`AGENT_CHECKLISTS` and `AGENT_CHECKLIST_ITEMS` keep history. The same `CHECKLIST_ID` appears with several names. `QUALIFY ROW_NUMBER() ... ORDER BY LAST_MODIFIED DESC` keeps the latest version only, so joining the fact cannot fan out.

### Block 2 — staff

`customer_data.staff_list` is filtered to months that overlap the window, then reduced to one row per `user_id` per calendar month. Block 8 joins on **`user_id` and `DATE_TRUNC(reporting_date, MONTH)`**. The month-key column is `month_date`; if the real column is named differently, that one expression is the only change.

### Block 3 — one agent session per contact

1. Keep `PURPOSE = 'agent'` inside the date window.
2. Group segments that share the same timer set (`HANDLE_TIME`, `TALK_TIME`, `HELD_TIME`, `ACW_TIME`) for the same agent and conversation. Repeated segments of one session collapse; a genuine second session stays.
3. Sum those distinct sessions back to one row per `user_id` + `CONVERSATION_ID` + day.

That is the unique agent session per customer the brief asked for. Transfers still produce one row per agent on that conversation.

### Block 4 — Agent Assist

Reads `vw_agent_assist_article_events` (stub until the knowledge fact is mapped). Falls back to `KNOWLEDGE_BASEIDS` on the segment, skipped for any contact already covered by mapped events so the two cannot double count.

Until the view is mapped, `agent_assist_used` is `No` and article counts are zero, except where `KNOWLEDGE_BASEIDS` is populated. `contacts_with_assistant_configured` still shows how many contacts had an assistant attached.

### Block 5 — checklists

An instance is one checklist for one agent on one contact.

- Trigger rows = launched.
- Item rows = ticked or not.
- `FULL OUTER JOIN` so a checklist still counts if only one side landed.
- Re-triggers are collapsed; the raw count is kept as `checklist_trigger_events` so a re-fire never inflates completion.
- An item is ticked if the **agent or the model** marked it `Ticked` (the extracts show model-ticked / agent-unticked).
- Fully completed = every logged item ticked; partial = some; abandoned = none.

### Blocks 6–8 — publish

Contact grain first (so AHT/hold can be split *with vs without* even on a mixed agent-day), then agent-day with nested arrays of articles and checklists. The mart is partitioned by `date` and clustered by `department, team, user_id` so Looker filters read little data.

## 5. How this stays cheap and fast on BigQuery

| Choice | Why it is cheaper / faster |
| --- | --- |
| Declared 3-month window | Caps bytes scanned; do not query all history every run |
| Filter `CONVERSATION_START` with timestamps | Prunes the partition column before applying the London date |
| TEMP tables per stage | Each expensive aggregation is computed once, not re-expanded in a CTE tree |
| `QUALIFY` on versioned dimensions **before** joining facts | Stops a many-to-many fan-out that would explode slots and cost |
| Aggregate facts to contact grain before joining each other | Joins stay 1:1 |
| Staff restricted to window months, then joined on user + month | Avoids a 12× cartesian product and a fat join |
| Output partitioned by `date`, clustered on Looker filters | Dashboard queries read one partition slice, not the whole mart |
| Additive measures, rates in Looker | The mart does not pre-compute every team/department cut |

Do not wrap the partition column in `DATE()` as the only filter — the script filters the timestamp first, then the London date.

## 6. How Looker should use it

Primary explore: `rpt_agent_assist_checklist_agent_day`.

| Question | Measure |
| --- | --- |
| Contacts handled | `SUM(contacts_handled)` |
| Agent Assist used Yes/No | `agent_assist_used` |
| Suggestions generated | `SUM(articles_presented)` |
| Suggestions accepted | `SUM(articles_clicked)` |
| Adoption (contacts) | `SUM(contacts_with_agent_assist) / SUM(contacts_handled)` |
| Adoption (agents) | distinct `user_id` where `agent_assist_used = 'Yes'` |
| Article name / utterance | unnest view |
| Checklists launched / full / partial / abandoned | `SUM(...)` |
| Completion by checklist type | `vw_checklists_unnest` grouped by `checklist_name` |
| AHT / hold / ACW with vs without | `SUM(handle_time_with_*) / SUM(contacts_with_*)` vs the without pair |
| Team / department / site / date | group by those columns |

Times are **seconds**. Convert in Looker if the report shows minutes.

Queue, call type and journey filters belong on `int_agent_ai_contact`. Applying them at agent-day grain would split the row.

## 7. What was tested

`analytics/tests/run_bigquery_tests.py` runs the **shipped SQL** against a local BigQuery emulator (real ZetaSQL parser), twice:

- Contract views unmapped (today’s production state)
- Contract views mapped (after the knowledge and routing feeds land)

Each pass checks:

1. The 13 production `ASSERT`s (grain, window, no negative times, with/without splits add back, nested arrays match flat counts, flags agree with counts)
2. The declared window resolves to the 1st of the month three months back through yesterday
3. **Every agent-day row** against a Python reference written independently of the SQL, so a mistake in the SQL cannot confirm itself
4. Monthly `staff_list` (six months per agent) does not fan out the mart

Last run: **89/89 passed** on synthetic fixtures and on the real CSV extracts.

## 8. What still has to happen in the warehouse

1. Replace `your_project.your_reporting_dataset` with the dataset the mart should land in.
2. Set the scheduled query’s default dataset to the Genesys warehouse dataset (`CONVERSATIONS_SEGMENT_FACT`, `AGENT_CHECKLISTS`, …).
3. Confirm the staff month column is `month_date`; rename the expression in Block 2 if it is not.
4. Map `vw_agent_assist_article_events` to the knowledge event fact so article name, click and utterance populate.
5. Map `vw_conversation_attributes` when queue / journey / outcome are needed.
6. Run `06_qa_checks.sql` after every scheduled build.
