# Checklist reporting process

## Objective

Create a BigQuery mart with exactly one row per agent per day, combining:

- distinct conversations handled;
- handle, talk, hold and after-call-work time;
- checklists presented;
- checklists used through agent or model ticks;
- full, partial and not-used outcomes; and
- a nested list of the checklist types shown to the agent.

This lets Looker compare checklist adoption across teams and identify groups
that may need training or investigation.

## Source-to-output flow

```text
CONVERSATIONS_SEGMENT_FACT
        │
        ├─ filter PURPOSE = agent and date range
        └─ collapse repeated segments to user + conversation + day
                           │
                           ├───────────────────────────────┐
                           │                               │
AGENT_CHECKLIST_FACT                                      performance
        │                                                  totals
        └─ deduplicate presentation instances              │
                           │                               │
AGENT_CHECKLIST_TRIGGER_FACT
        └─ trigger timing and trigger type context
                           │                               │
AGENT_CHECKLIST_ITEM_FACT │                               │
        └─ latest state per checklist item                 │
                           │                               │
AGENT_CHECKLISTS + AGENT_CHECKLIST_ITEMS                  │
        └─ latest names and configured item counts         │
                           │                               │
                           ▼                               │
                checklist instance                         │
                (presented / used /                         │
                 full / partial / not used)                 │
                           │                               │
                           ├─ contact-level usage ──────────┤
                           └─ nested agent-day checklist    │
                                                           ▼
                                         rpt_checklist_agent_day
                                         (one agent per day)
```

## Business definitions

| Metric | Definition |
| --- | --- |
| Distinct conversations handled | Distinct `CONVERSATION_ID` for a `USER_ID` and day where `PURPOSE = 'agent'` |
| Checklist presented | One distinct `USER_ID + CONVERSATION_ID + SESSION_ID + CHECKLIST_ID` in `AGENT_CHECKLIST_FACT` |
| Checklist used | A presented checklist with at least one item ticked by the agent or model |
| Used by agent | At least one `STATE_FROM_AGENT = 'Ticked'` |
| Used by model | At least one `STATE_FROM_MODEL = 'Ticked'` |
| Fully completed | All item rows logged for the presented instance are ticked by either source |
| Partially completed | At least one, but not all, logged items are ticked |
| Not used | No item is ticked, including presentations with no item rows |

Agent and model usage overlap by design. If both tick items on the same
checklist, it contributes to both measures and to `checklists_used_by_both`.
Exclusive agent-only and model-only measures are also included.

`AGENT_CHECKLIST_ITEMS` contains configured item metadata; it does **not**
prove presentation. `AGENT_CHECKLIST_FACT` is the presentation spine.
`AGENT_CHECKLIST_TRIGGER_FACT` adds trigger type and timing only, and cannot
create a presented checklist by itself.

## Conversation deduplication

The conversation source is sessional. The same agent and conversation can have
several segment rows. The focused query groups to:

```text
reporting_date + USER_ID + CONVERSATION_ID
```

and takes the maximum timer value across those rows. This matches the supplied
extract, where session-level timers are repeated across segments, and prevents
inflated AHT. A transfer to another agent still produces a separate contact for
that second `USER_ID`.

## Nested checklist structure

The `checklists` array contains one struct per checklist type shown to the agent
that day:

- checklist id and name;
- configured item count;
- presentation and trigger counts;
- conversations on which it appeared;
- used, agent-used, model-used, both, agent-only and model-only;
- fully completed, partially completed and not used;
- item tick counts; and
- trigger types.

The query aggregates checklist instances before building the array, so item
rows cannot multiply presentation counts.

## BigQuery efficiency

1. The default window is the first day of the month three months back through
   yesterday.
2. Timestamp/epoch predicates are applied directly to `CONVERSATION_START`,
   `START_DATE_TIME_KEY` and `TRIGGER_DATE` for partition pruning.
3. Item facts are restricted with the epoch key before aggregation.
4. Versioned dimensions and item facts are deduplicated before joining.
5. Each large fact is reduced to contact/checklist grain before it meets another
   fact.
6. Temporary tables materialise expensive stages once.
7. The output is partitioned by `reporting_date` and clustered by
   `team_id, user_id`.
8. The final nested arrays are built from checklist-type summaries, not raw
   items.

For the initial load, run the three-month `CREATE OR REPLACE` build. If the
table becomes large and is refreshed daily, change the scheduled process to
replace only recent date partitions (for example, the last three days for late
arrivals) instead of rebuilding all history.

## Looker usage

Use `rpt_checklist_agent_day` as the primary explore.

At team or period level, calculate rates as ratios of sums:

```text
Checklist usage rate
= SUM(checklists_used) / SUM(checklists_presented)

Checklist contact adoption
= SUM(conversations_with_checklist_used)
 / SUM(distinct_conversations_handled)

Checklist completion rate
= SUM(checklists_fully_completed) / SUM(checklists_presented)

AHT with checklist
= SUM(handle_time_with_checklist_seconds)
 / SUM(conversations_with_checklist_used)

AHT without checklist
= SUM(handle_time_without_checklist_seconds)
 / SUM(conversations_without_checklist_used)
```

Do not average daily rate/AHT fields: that would give every agent-day equal
weight regardless of contact volume.

Useful team views:

- presentations, usage and usage rate by `team_id`;
- agent vs model usage by team;
- least-used checklist types by unnesting `checklists`;
- full/partial/not-used by checklist name;
- AHT, hold and ACW with checklist usage versus without; and
- agents with high presentation volume but low usage.

## Staff enrichment

The focused model uses `TEAM_ID` from `CONVERSATIONS_SEGMENT_FACT`. The exact
monthly date column on `customer_data.staff_list` has not been supplied, so the
query does not guess it. Once confirmed, enrich the final mart by joining:

```text
staff.user_id = mart.user_id
AND staff_month = DATE_TRUNC(mart.reporting_date, MONTH)
```

Joining only on `user_id` is incorrect because it would multiply every metric
by the number of monthly staff rows.

## Quality checks

The SQL fails if:

- more than one row exists for an agent-day;
- used checklists exceed presented checklists;
- full + partial + not used does not equal presented;
- performance with + without checklist does not equal the total; or
- nested checklist counts disagree with flat measures.

The dedicated test also verifies repeated conversation segments do not
multiply contacts/timers, model and agent ticks are counted independently,
item activity without a checklist fact does not invent a presentation, and the nested
array reconciles to headline metrics.
