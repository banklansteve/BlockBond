#!/usr/bin/env python3
"""Execute the focused checklist agent-day SQL against deterministic fixtures."""

from __future__ import annotations

import datetime as dt
import importlib.util
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HARNESS_PATH = ROOT / "analytics" / "tests" / "run_bigquery_tests.py"

spec = importlib.util.spec_from_file_location("bq_harness", HARNESS_PATH)
if spec is None or spec.loader is None:
    raise RuntimeError(f"Cannot load {HARNESS_PATH}")
harness = importlib.util.module_from_spec(spec)
spec.loader.exec_module(harness)


def check(name: str, condition: bool, detail: str = "") -> None:
    if not condition:
        raise AssertionError(f"{name}: {detail}")
    print(f"[PASS] {name}")


def main() -> int:
    anchor = dt.date.today() - dt.timedelta(days=20)
    fixtures = harness.build_synthetic_fixtures(anchor)
    # Simulate the rare case where the team changes during a transaction. The
    # transaction and agent-day must retain the team at the transaction start.
    c1_segments = [
        row
        for row in fixtures["segments"]
        if row["CONVERSATION_ID"] == "c1" and row["USER_ID"] == "agent-1"
    ]
    c1_segments[0]["TEAM_ID"] = "team-at-transaction-start"
    for row in c1_segments[1:]:
        row["TEAM_ID"] = "team-changed-mid-transaction"
    # AGENT_CHECKLIST_FACT is now the presentation spine. Build one fact row
    # per trigger instance, deliberately excluding c5, which has item activity
    # but no presentation fact.
    checklist_names = {
        "cl-open": "Loyalty - Call Opening",
        "cl-claims": "HH Claims FNOL",
        "cl-orphan": "Unknown checklist",
    }
    seen_instances = set()
    checklist_fact = []
    for trigger in fixtures["trigger_fact"]:
        key = (
            trigger["USER_ID"],
            trigger["CONVERSATION_ID"],
            trigger["SESSION_ID"],
            trigger["CHECKLIST_ID"],
        )
        if key in seen_instances:
            continue
        seen_instances.add(key)
        checklist_fact.append(
            {
                "START_DATE_TIME_KEY": trigger["START_DATE_TIME_KEY"],
                "CONVERSATION_ID": trigger["CONVERSATION_ID"],
                "SESSION_ID": trigger["SESSION_ID"],
                "USER_ID": trigger["USER_ID"],
                "ASSISTANT_ID": "assistant-1",
                "CHECKLIST_ID": trigger["CHECKLIST_ID"],
                "DIRECTION": "Inbound",
                "EVALUATION_START_DATE": trigger["TRIGGER_DATE"],
                "EVALUATION_LAST_MODIFIED_DATE": trigger["TRIGGER_DATE"],
                "EVALUATION_FINALIZED_DATE": None,
                "EXIT_REACTION": None,
                "LANGUAGE": "en-gb",
                "MEDIA_TYPE": "voice",
                "NAME": checklist_names[trigger["CHECKLIST_ID"]],
                "QUEUE_ID": "queue-1",
                "STATUS": "Active",
                "CREATE_AUDIT_KEY": "1",
                "UPDATE_AUDIT_KEY": "0",
                "TRACKING_HASH": f"hash-{trigger['CONVERSATION_ID']}",
                "LAST_MODIFIED": trigger["TRIGGER_DATE"],
            }
        )
    fixtures["checklist_fact"] = checklist_fact
    fixtures["staff"] = harness.build_staff(fixtures)
    fixtures["article_events"] = harness.build_article_events(fixtures)
    fixtures["attributes"] = harness.build_attributes(fixtures)

    seed_path = Path(tempfile.gettempdir()) / "bq_checklist_agent_day_seed.json"
    harness.write_seed(seed_path, fixtures)

    emulator = harness.Emulator(9092, seed_path)
    try:
        # read_sql rewrites the reporting placeholder and qualifies source
        # tables for the emulator; the production SQL itself remains unchanged.
        sql = harness.read_sql("07_checklist_agent_day.sql")
        emulator.query(sql)
        check("focused checklist SQL executed without syntax/runtime errors", True)
        emulator.query(harness.read_sql("08_vw_checklist_agent_day_detail.sql"))
        check("Looker checklist-type view executed without errors", True)

        mart = (
            f"`{harness.PROJECT}.{harness.REPORTING_DS}."
            "rpt_checklist_agent_day`"
        )

        duplicates = int(
            emulator.scalar(
                f"""
                SELECT COUNT(*)
                FROM (
                  SELECT reporting_date, user_id
                  FROM {mart}
                  GROUP BY reporting_date, user_id
                  HAVING COUNT(*) > 1
                )
                """
            )
        )
        check("exactly one row per agent per day", duplicates == 0, str(duplicates))

        row_count = int(emulator.scalar(f"SELECT COUNT(*) FROM {mart}"))
        check("conversation-led mart contains five agent-days", row_count == 5, str(row_count))

        contact_count = int(
            emulator.scalar(
                f"SELECT SUM(distinct_conversations_handled) FROM {mart}"
            )
        )
        check(
            "distinct agent conversations are not multiplied by segment rows",
            contact_count == 9,
            str(contact_count),
        )

        # Agent 1 has c1 repeated three times (300 seconds), c2 represented by
        # two segment rows (MAX=240), and c3 with no timers: 300 + 240 + 0 = 540.
        agent_1 = emulator.query(
            f"""
            SELECT
              distinct_conversations_handled,
              total_handle_time_seconds,
              checklists_presented,
              checklists_used,
              checklists_used_by_agent,
              checklists_used_by_model,
              checklists_fully_completed,
              checklists_partially_completed,
              checklists_not_used,
              ARRAY_LENGTH(checklists) AS nested_checklist_types,
              team_id
            FROM {mart}
            WHERE user_id = 'agent-1'
              AND reporting_date = DATE '{anchor.isoformat()}'
            """
        )[0]
        expected = {
            "distinct_conversations_handled": 3,
            "total_handle_time_seconds": 540,
            "checklists_presented": 2,
            "checklists_used": 2,
            "checklists_used_by_agent": 2,
            "checklists_used_by_model": 1,
            "checklists_fully_completed": 1,
            "checklists_partially_completed": 1,
            "checklists_not_used": 0,
            "nested_checklist_types": 1,
        }
        for field, value in expected.items():
            actual = int(agent_1[field] or 0)
            check(
                f"agent-1 {field} is correct",
                actual == value,
                f"actual={actual}, expected={value}",
            )
        check(
            "team at the start of the transaction is retained",
            agent_1["team_id"] == "team-at-transaction-start",
            str(agent_1["team_id"]),
        )

        totals = emulator.query(
            f"""
            SELECT
              SUM(checklists_presented) AS presented,
              SUM(checklists_used) AS used,
              SUM(checklists_fully_completed) AS full_count,
              SUM(checklists_partially_completed) AS partial,
              SUM(checklists_not_used) AS not_used,
              SUM(handle_time_with_checklist_seconds)
                + SUM(handle_time_without_checklist_seconds) AS split_handle,
              SUM(total_handle_time_seconds) AS total_handle
            FROM {mart}
            """
        )[0]
        check("four presented checklist instances", int(totals["presented"]) == 4)
        check("two used checklist instances", int(totals["used"]) == 2)
        check("one fully completed checklist instance", int(totals["full_count"]) == 1)
        check("one partially completed checklist instance", int(totals["partial"]) == 1)
        check("two presented but not used checklist instances", int(totals["not_used"]) == 2)
        check(
            "with/without checklist handle time reconciles",
            int(totals["split_handle"]) == int(totals["total_handle"]),
        )
        detail_presented = int(
            emulator.scalar(
                "SELECT SUM(checklists_presented) "
                f"FROM `{harness.PROJECT}.{harness.REPORTING_DS}."
                "vw_checklist_agent_day_detail`"
            )
        )
        check(
            "Looker detail view reconciles to the agent-day mart",
            detail_presented == int(totals["presented"]),
        )

        # c5 has an item fact but no trigger. It must not become a presentation,
        # because the model is deliberately presentation-led.
        agent_2 = emulator.query(
            f"""
            SELECT checklists_presented, checklists_used
            FROM {mart}
            WHERE user_id = 'agent-2'
              AND reporting_date = DATE '{anchor.isoformat()}'
            """
        )[0]
        check(
            "item activity without a checklist fact does not invent a presentation",
            int(agent_2["checklists_presented"]) == 1
            and int(agent_2["checklists_used"]) == 0,
        )

        print("\nFocused checklist agent-day checks passed.")
        return 0
    finally:
        emulator.close()


if __name__ == "__main__":
    sys.exit(main())
