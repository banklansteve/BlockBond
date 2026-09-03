#!/usr/bin/env python3
"""Run the Agent Assist / Checklist BigQuery build against a local emulator.

The SQL under analytics/bigquery is executed exactly as written; only the
project and dataset placeholders are rewritten so it can run locally. The
script then checks the results two ways:

  1. analytics/bigquery/06_qa_checks.sql - the same assertions that guard a
     scheduled production run (grain, additivity, reconciliation).
  2. An independent reference implementation in Python that recomputes the
     expected numbers straight from the fixture rows, so a mistake in the SQL
     cannot be confirmed by the SQL itself.

Two passes are run:
  pass "stub"   - the Agent Assist / conversation attribute contract views are
                  unmapped, which is today's production state. Proves the build
                  works and reports Agent Assist usage as No.
  pass "mapped" - the contract views point at knowledge events and routing
                  attributes, which is the state after the feeds are landed.
                  Proves articles, clicks, utterances and queues all populate.

Usage:
    python3 analytics/tests/run_bigquery_tests.py                 # synthetic fixtures
    python3 analytics/tests/run_bigquery_tests.py --csv-dir DIR   # real extracts

Requires the goccy BigQuery emulator on PATH or at ~/go/bin/bigquery-emulator:
    go install github.com/goccy/bigquery-emulator/cmd/bigquery-emulator@latest
"""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from collections import defaultdict
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SQL_DIR = REPO_ROOT / "analytics" / "bigquery"

PROJECT = "testproj"
GENESYS_DS = "genesys"
REPORTING_DS = "reporting"
STAFF_DS = "customer_data"

# Production identifiers rewritten only so the same SQL can run in the emulator.
# Source Genesys tables stay as CONVERSATIONS_SEGMENT_FACT etc in the committed
# SQL; they are qualified here because the emulator has no default dataset.
REWRITES = [
    ("your_project.your_reporting_dataset", f"{PROJECT}.{REPORTING_DS}"),
    ("customer_data.staff_list", f"{PROJECT}.{STAFF_DS}.staff_list"),
    ("`CONVERSATIONS_SEGMENT_FACT`", f"`{PROJECT}.{GENESYS_DS}.CONVERSATIONS_SEGMENT_FACT`"),
    ("`AGENT_CHECKLIST_TRIGGER_FACT`", f"`{PROJECT}.{GENESYS_DS}.AGENT_CHECKLIST_TRIGGER_FACT`"),
    ("`AGENT_CHECKLIST_ITEM_FACT`", f"`{PROJECT}.{GENESYS_DS}.AGENT_CHECKLIST_ITEM_FACT`"),
    ("`AGENT_CHECKLIST_ITEMS`", f"`{PROJECT}.{GENESYS_DS}.AGENT_CHECKLIST_ITEMS`"),
    ("`AGENT_CHECKLISTS`", f"`{PROJECT}.{GENESYS_DS}.AGENT_CHECKLISTS`"),
    ("`AGENT_ASSIST_ARTICLE_FACT`", f"`{PROJECT}.{GENESYS_DS}.AGENT_ASSIST_ARTICLE_FACT`"),
]


# ---------------------------------------------------------------------------
# Emulator client
# ---------------------------------------------------------------------------
class Emulator:
    def __init__(self, port: int, seed_path: Path):
        binary = shutil.which("bigquery-emulator") or os.path.expanduser(
            "~/go/bin/bigquery-emulator"
        )
        if not Path(binary).exists():
            sys.exit(
                "bigquery-emulator not found. Install it with:\n"
                "  go install github.com/goccy/bigquery-emulator/cmd/bigquery-emulator@latest"
            )
        self.base = f"http://127.0.0.1:{port}/bigquery/v2/projects/{PROJECT}"
        self.log = open("/tmp/bq_emulator.log", "w")
        self.proc = subprocess.Popen(
            [
                binary,
                f"--project={PROJECT}",
                "--port",
                str(port),
                "--log-level=error",
                f"--data-from-yaml={seed_path}",
            ],
            stdout=self.log,
            stderr=subprocess.STDOUT,
        )
        self._wait_ready()

    def _wait_ready(self, timeout: float = 120.0) -> None:
        deadline = time.time() + timeout
        while time.time() < deadline:
            if self.proc.poll() is not None:
                sys.exit(
                    "emulator exited during start-up, see /tmp/bq_emulator.log:\n"
                    + Path("/tmp/bq_emulator.log").read_text()[-2000:]
                )
            try:
                urllib.request.urlopen(self.base + "/datasets", timeout=2).read()
                return
            except Exception:
                time.sleep(0.5)
        sys.exit("emulator did not become ready in time")

    def query(self, sql: str) -> list[dict]:
        body = json.dumps({"query": sql, "useLegacySql": False}).encode()
        req = urllib.request.Request(
            self.base + "/queries", data=body, headers={"Content-Type": "application/json"}
        )
        try:
            payload = json.loads(urllib.request.urlopen(req, timeout=1800).read())
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode()
            try:
                detail = json.loads(detail)["error"]["message"]
            except Exception:
                pass
            raise RuntimeError(detail) from None
        except Exception as exc:  # emulator process died mid-query
            if self.proc.poll() is not None:
                raise RuntimeError(
                    "the emulator process exited mid-query (usually memory). "
                    "Re-run with a smaller --limit-segments."
                ) from None
            raise RuntimeError(f"{type(exc).__name__}: {exc}") from None
        return self._rows(payload)

    @staticmethod
    def _rows(payload: dict) -> list[dict]:
        fields = [f["name"] for f in payload.get("schema", {}).get("fields", [])]
        out = []
        for row in payload.get("rows", []) or []:
            values = [cell.get("v") for cell in row.get("f", [])]
            out.append(dict(zip(fields, values)))
        return out

    def scalar(self, sql: str):
        rows = self.query(sql)
        if not rows:
            return None
        return next(iter(rows[0].values()))

    def close(self) -> None:
        self.proc.terminate()
        try:
            self.proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.proc.kill()
        self.log.close()


# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------
SEGMENT_COLUMNS = [
    ("CONVERSATION_ID", "STRING"),
    ("CONVERSATION_START", "TIMESTAMP"),
    ("CONVERSATION_END", "TIMESTAMP"),
    ("USER_ID", "STRING"),
    ("PURPOSE", "STRING"),
    ("MEDIA_TYPE", "STRING"),
    ("SEGMENT_START", "TIMESTAMP"),
    ("SEGMENT_END", "TIMESTAMP"),
    ("ACW_TIME", "STRING"),
    ("ANSWERED_TIME", "STRING"),
    ("HANDLE_TIME", "STRING"),
    ("HELD_TIME", "STRING"),
    ("TALK_TIME", "STRING"),
    ("KNOWLEDGE_BASEIDS", "STRING"),
    ("TEAM_ID", "STRING"),
    ("AGENT_ASSISTANT_ID", "STRING"),
]

CHECKLIST_COLUMNS = [
    ("CHECKLIST_ID", "STRING"),
    ("CHECKLIST_NAME", "STRING"),
    ("LANGUAGE", "STRING"),
    ("DATE_MODIFIED", "TIMESTAMP"),
    ("LAST_MODIFIED", "TIMESTAMP"),
]

CHECKLIST_ITEM_COLUMNS = [
    ("CHECKLIST_ID", "STRING"),
    ("CHECKLIST_ITEM_ID", "STRING"),
    ("ITEM_NAME", "STRING"),
    ("IMPORTANT", "STRING"),
    ("AUTOMATED_CHECK_ENABLED", "STRING"),
    ("LAST_MODIFIED", "TIMESTAMP"),
]

ITEM_FACT_COLUMNS = [
    ("START_DATE_TIME_KEY", "STRING"),
    ("CONVERSATION_ID", "STRING"),
    ("SESSION_ID", "STRING"),
    ("USER_ID", "STRING"),
    ("CHECKLIST_ID", "STRING"),
    ("CHECKLIST_ITEM_ID", "STRING"),
    ("ITEM_NAME", "STRING"),
    ("STATE_FROM_AGENT", "STRING"),
    ("STATE_FROM_MODEL", "STRING"),
    ("IMPORTANT", "STRING"),
    ("AUTOMATED_CHECK_ENABLED", "STRING"),
    ("LAST_MODIFIED_IN_ACW", "STRING"),
    ("DATE_LAST_MODIFIED_BY_AGENT", "STRING"),
    ("LAST_MODIFIED", "TIMESTAMP"),
]

TRIGGER_FACT_COLUMNS = [
    ("START_DATE_TIME_KEY", "STRING"),
    ("CONVERSATION_ID", "STRING"),
    ("SESSION_ID", "STRING"),
    ("USER_ID", "STRING"),
    ("CHECKLIST_ID", "STRING"),
    ("TRIGGER_TYPE", "STRING"),
    ("TRIGGER_DATE", "TIMESTAMP"),
]

CHECKLIST_FACT_COLUMNS = [
    ("START_DATE_TIME_KEY", "STRING"),
    ("CONVERSATION_ID", "STRING"),
    ("SESSION_ID", "STRING"),
    ("USER_ID", "STRING"),
    ("ASSISTANT_ID", "STRING"),
    ("CHECKLIST_ID", "STRING"),
    ("DIRECTION", "STRING"),
    ("EVALUATION_START_DATE", "TIMESTAMP"),
    ("EVALUATION_LAST_MODIFIED_DATE", "TIMESTAMP"),
    ("EVALUATION_FINALIZED_DATE", "TIMESTAMP"),
    ("EXIT_REACTION", "STRING"),
    ("LANGUAGE", "STRING"),
    ("MEDIA_TYPE", "STRING"),
    ("NAME", "STRING"),
    ("QUEUE_ID", "STRING"),
    ("STATUS", "STRING"),
    ("CREATE_AUDIT_KEY", "STRING"),
    ("UPDATE_AUDIT_KEY", "STRING"),
    ("TRACKING_HASH", "STRING"),
    ("LAST_MODIFIED", "TIMESTAMP"),
]

STAFF_COLUMNS = [
    ("user_id", "STRING"),
    ("name", "STRING"),
    ("login_id", "STRING"),
    ("department", "STRING"),
    ("team_id", "STRING"),
    ("site", "STRING"),
    ("month_date", "DATE"),
]

ARTICLE_FACT_COLUMNS = [
    ("conversation_id", "STRING"),
    ("session_id", "STRING"),
    ("user_id", "STRING"),
    ("event_ts", "TIMESTAMP"),
    ("knowledge_base_id", "STRING"),
    ("article_id", "STRING"),
    ("article_name", "STRING"),
    ("utterance_phrase", "STRING"),
    ("event_type", "STRING"),
    ("is_presented", "INTEGER"),
    ("is_clicked", "INTEGER"),
]

ATTRIBUTE_COLUMNS = [
    ("conversation_id", "STRING"),
    ("queue_name", "STRING"),
    ("call_type", "STRING"),
    ("journey", "STRING"),
    ("business_area", "STRING"),
    ("outcome", "STRING"),
    ("is_resolved", "INTEGER"),
]

ARTICLES = [
    ("kb-motor", "art-excess", "Motor excess explained", "what is my excess"),
    ("kb-motor", "art-ncd", "No claims discount", "no claims discount"),
    ("kb-home", "art-escape", "Escape of water cover", "water leak"),
    ("kb-home", "art-fnol", "Home claim first notification", "i need to claim"),
    ("kb-loyalty", "art-renewal", "Renewal price explanation", "why has my price gone up"),
]


def _ts(value: str | dt.datetime) -> str | None:
    """Normalise a timestamp to RFC3339 for the emulator seed file."""
    if value in (None, ""):
        return None
    if isinstance(value, dt.datetime):
        return value.strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"
    text = str(value).strip().replace(" UTC", "").replace("+00:00", "")
    text = text.replace(" ", "T")
    if not text.endswith("Z"):
        text += "Z"
    return text


def _parse_ts(value: str) -> dt.datetime:
    text = str(value).strip().replace(" UTC", "").replace("Z", "")
    for fmt in ("%Y-%m-%d %H:%M:%S.%f", "%Y-%m-%dT%H:%M:%S.%f", "%Y-%m-%d %H:%M:%S", "%Y-%m-%dT%H:%M:%S"):
        try:
            return dt.datetime.strptime(text, fmt)
        except ValueError:
            continue
    raise ValueError(f"unparsable timestamp: {value!r}")


def subsample(fixtures: dict[str, list[dict]], max_segments: int) -> dict[str, list[dict]]:
    """Trim the extracts to whole conversations, keeping the dedupe cases intact.

    Whole conversations are kept or dropped together, never split, so multi
    segment sessions and transfers still appear. The emulator is far slower and
    hungrier than BigQuery, so this keeps a local run to a few minutes.
    """
    if max_segments <= 0 or len(fixtures["segments"]) <= max_segments:
        return fixtures

    by_conversation: dict[str, list[dict]] = defaultdict(list)
    for row in fixtures["segments"]:
        by_conversation[row["CONVERSATION_ID"]].append(row)

    kept_segments: list[dict] = []
    kept_conversations: set[str] = set()
    for conversation, rows in by_conversation.items():
        if len(kept_segments) + len(rows) > max_segments:
            continue
        kept_segments.extend(rows)
        kept_conversations.add(conversation)

    trimmed = dict(fixtures)
    trimmed["segments"] = kept_segments
    # Keep checklist facts for the kept conversations, plus a slice of the rest
    # so activity that has no matching segment is still exercised.
    for key in ("item_fact", "trigger_fact"):
        matched = [row for row in fixtures[key] if row["CONVERSATION_ID"] in kept_conversations]
        unmatched = [row for row in fixtures[key] if row["CONVERSATION_ID"] not in kept_conversations]
        trimmed[key] = matched + unmatched[:50]
    return trimmed


def load_csv_fixtures(csv_dir: Path) -> dict[str, list[dict]]:
    """Load the real Genesys extracts, matching files by their table shape."""

    def find(*required: str) -> Path:
        for path in sorted(csv_dir.glob("*.csv")):
            with path.open() as handle:
                header = next(csv.reader(handle), [])
            if all(column in header for column in required):
                return path
        raise SystemExit(f"no CSV in {csv_dir} with columns {required}")

    def read(path: Path) -> list[dict]:
        with path.open() as handle:
            return list(csv.DictReader(handle))

    segments = read(find("CONVERSATION_ID", "PURPOSE", "HANDLE_TIME"))
    checklists = read(find("CHECKLIST_ID", "CHECKLIST_NAME"))
    items = read(find("CHECKLIST_ITEM_ID", "ITEM_NAME", "AUTOMATED_CHECK_ENABLED"))
    item_fact = read(find("CHECKLIST_ITEM_ID", "STATE_FROM_AGENT"))
    trigger_fact = read(find("TRIGGER_TYPE", "TRIGGER_DATE"))

    def project(rows: list[dict], columns) -> list[dict]:
        out = []
        for row in rows:
            record = {}
            for name, kind in columns:
                value = row.get(name)
                if value == "":
                    value = None
                record[name] = _ts(value) if kind == "TIMESTAMP" and value else value
            out.append(record)
        return out

    return {
        "segments": project(segments, SEGMENT_COLUMNS),
        "checklists": project(checklists, CHECKLIST_COLUMNS),
        "checklist_items": project(items, CHECKLIST_ITEM_COLUMNS),
        "item_fact": project(item_fact, ITEM_FACT_COLUMNS),
        "trigger_fact": project(trigger_fact, TRIGGER_FACT_COLUMNS),
    }


def build_synthetic_fixtures(anchor: dt.date) -> dict[str, list[dict]]:
    """Deterministic fixtures that cover the edge cases the SQL has to survive.

    Included on purpose:
      * a session whose timers repeat across several segments (must collapse)
      * one agent handling the same customer twice (must stay two sessions)
      * a transferred contact with two different agents
      * segments with blank timers
      * checklists fully completed, partially completed and abandoned
      * a checklist ticked only by the model
      * an agent with contacts but no AI activity at all
      * checklist activity for an agent-day with no conversation rows
      * a checklist id missing from the checklist dimension
      * two versions of the same checklist in the dimension
    """
    day = dt.datetime.combine(anchor, dt.time(9, 0))
    segments: list[dict] = []
    trigger_fact: list[dict] = []
    item_fact: list[dict] = []

    def add_segment(conv, user, start, handle, talk, hold, acw, assistant="asst-1", kb=None, purpose="agent"):
        segments.append(
            {
                "CONVERSATION_ID": conv,
                "CONVERSATION_START": _ts(start),
                "CONVERSATION_END": _ts(start + dt.timedelta(seconds=(handle or 0) + 60)),
                "USER_ID": user,
                "PURPOSE": purpose,
                "MEDIA_TYPE": "voice",
                "SEGMENT_START": _ts(start),
                "SEGMENT_END": _ts(start + dt.timedelta(seconds=(handle or 0))),
                "ACW_TIME": None if acw is None else str(acw),
                "ANSWERED_TIME": "5",
                "HANDLE_TIME": None if handle is None else str(handle),
                "HELD_TIME": None if hold is None else str(hold),
                "TALK_TIME": None if talk is None else str(talk),
                "KNOWLEDGE_BASEIDS": kb,
                "TEAM_ID": f"team-{user[-1]}",
                "AGENT_ASSISTANT_ID": assistant,
            }
        )

    # agent-1: three contacts. c1 has repeated segments for one session,
    # c2 is handled twice by the same agent, c3 has blank timers.
    for offset in range(3):
        add_segment("c1", "agent-1", day + dt.timedelta(minutes=offset), 300, 200, 40, 60)
    add_segment("c2", "agent-1", day + dt.timedelta(hours=1), 120, 100, 0, 20)
    add_segment("c2", "agent-1", day + dt.timedelta(hours=2), 240, 200, 10, 30)
    add_segment("c3", "agent-1", day + dt.timedelta(hours=3), None, None, None, None)

    # agent-2: transferred contact plus one of their own, and a knowledge base id
    add_segment("c4", "agent-2", day + dt.timedelta(minutes=5), 400, 300, 50, 50)
    add_segment("c4", "agent-3", day + dt.timedelta(minutes=20), 260, 200, 20, 40)
    add_segment("c5", "agent-2", day + dt.timedelta(hours=4), 180, 150, 0, 30, kb="kb-motor, kb-home")

    # agent-4: contacts but no AI activity at all
    add_segment("c6", "agent-4", day + dt.timedelta(hours=1), 500, 400, 60, 40, assistant=None)
    add_segment("c7", "agent-4", day + dt.timedelta(hours=5), 200, 180, 0, 20, assistant=None)

    # non-agent participation that must be filtered out
    add_segment("c1", "customer-x", day, 300, 200, 40, 60, purpose="customer")

    # a second day for agent-1 so trends have more than one point
    next_day = day + dt.timedelta(days=1)
    add_segment("c8", "agent-1", next_day, 150, 120, 0, 30)

    def add_trigger(conv, user, checklist, when, trigger_type="Intent"):
        trigger_fact.append(
            {
                "START_DATE_TIME_KEY": str(int(when.replace(tzinfo=dt.timezone.utc).timestamp())),
                "CONVERSATION_ID": conv,
                "SESSION_ID": f"sess-{conv}",
                "USER_ID": user,
                "CHECKLIST_ID": checklist,
                "TRIGGER_TYPE": trigger_type,
                "TRIGGER_DATE": _ts(when),
            }
        )

    def add_item(conv, user, checklist, item, when, agent_state, model_state, important="false"):
        item_fact.append(
            {
                "START_DATE_TIME_KEY": str(int(when.replace(tzinfo=dt.timezone.utc).timestamp())),
                "CONVERSATION_ID": conv,
                "SESSION_ID": f"sess-{conv}",
                "USER_ID": user,
                "CHECKLIST_ID": checklist,
                "CHECKLIST_ITEM_ID": item,
                "ITEM_NAME": f"Item {item}",
                "STATE_FROM_AGENT": agent_state,
                "STATE_FROM_MODEL": model_state,
                "IMPORTANT": important,
                "LAST_MODIFIED_IN_ACW": "false",
                "DATE_LAST_MODIFIED_BY_AGENT": _ts(when + dt.timedelta(seconds=30)),
            }
        )

    # c1: fully completed (both items ticked)
    add_trigger("c1", "agent-1", "cl-open", day, "ConversationStart")
    add_item("c1", "agent-1", "cl-open", "i1", day, "Ticked", "Unticked", "true")
    add_item("c1", "agent-1", "cl-open", "i2", day, "Unticked", "Ticked")

    # c2: partially completed
    add_trigger("c2", "agent-1", "cl-open", day + dt.timedelta(hours=1))
    add_item("c2", "agent-1", "cl-open", "i1", day + dt.timedelta(hours=1), "Ticked", "Unticked", "true")
    add_item("c2", "agent-1", "cl-open", "i2", day + dt.timedelta(hours=1), "Unticked", "Unticked")

    # c4: abandoned - triggered twice, nothing ticked
    add_trigger("c4", "agent-2", "cl-claims", day + dt.timedelta(minutes=6))
    add_trigger("c4", "agent-2", "cl-claims", day + dt.timedelta(minutes=9))

    # c5: item activity with no trigger row, ticked by the model only
    add_item("c5", "agent-2", "cl-claims", "i9", day + dt.timedelta(hours=4), "Unticked", "Ticked")

    # c7: checklist id that is missing from the dimension
    add_trigger("c7", "agent-4", "cl-orphan", day + dt.timedelta(hours=5))

    # checklist activity for an agent-day with no conversation rows at all
    add_trigger("c99", "agent-9", "cl-open", day + dt.timedelta(hours=6))
    add_item("c99", "agent-9", "cl-open", "i1", day + dt.timedelta(hours=6), "Ticked", "Ticked", "true")
    add_item("c99", "agent-9", "cl-open", "i2", day + dt.timedelta(hours=6), "Ticked", "Unticked")

    checklists = [
        # two versions of the same checklist: only the newer name may survive
        {
            "CHECKLIST_ID": "cl-open",
            "CHECKLIST_NAME": "Loyalty - Call Opening (old)",
            "LANGUAGE": "en-gb",
            "DATE_MODIFIED": _ts(day - dt.timedelta(days=40)),
            "LAST_MODIFIED": _ts(day - dt.timedelta(days=40)),
        },
        {
            "CHECKLIST_ID": "cl-open",
            "CHECKLIST_NAME": "Loyalty - Call Opening",
            "LANGUAGE": "en-gb",
            "DATE_MODIFIED": _ts(day - dt.timedelta(days=5)),
            "LAST_MODIFIED": _ts(day - dt.timedelta(days=5)),
        },
        {
            "CHECKLIST_ID": "cl-claims",
            "CHECKLIST_NAME": "HH Claims FNOL",
            "LANGUAGE": "en-gb",
            "DATE_MODIFIED": _ts(day - dt.timedelta(days=10)),
            "LAST_MODIFIED": _ts(day - dt.timedelta(days=10)),
        },
    ]

    checklist_items = [
        {"CHECKLIST_ID": "cl-open", "CHECKLIST_ITEM_ID": "i1", "ITEM_NAME": "Item i1", "IMPORTANT": "true", "LAST_MODIFIED": _ts(day)},
        {"CHECKLIST_ID": "cl-open", "CHECKLIST_ITEM_ID": "i2", "ITEM_NAME": "Item i2", "IMPORTANT": "false", "LAST_MODIFIED": _ts(day)},
        {"CHECKLIST_ID": "cl-open", "CHECKLIST_ITEM_ID": "i3", "ITEM_NAME": "Item i3", "IMPORTANT": "false", "LAST_MODIFIED": _ts(day)},
        {"CHECKLIST_ID": "cl-claims", "CHECKLIST_ITEM_ID": "i9", "ITEM_NAME": "Item i9", "IMPORTANT": "true", "LAST_MODIFIED": _ts(day)},
    ]

    return {
        "segments": segments,
        "checklists": checklists,
        "checklist_items": checklist_items,
        "item_fact": item_fact,
        "trigger_fact": trigger_fact,
    }


def build_staff(fixtures: dict[str, list[dict]]) -> list[dict]:
    """Monthly staff_list rows: several months per agent, one agent left unmapped.

    Emitting more than one month per agent is the point - a naive join on
    user_id alone would multiply every contact by the number of months.
    """
    users = sorted(
        {row["USER_ID"] for row in fixtures["segments"] if row.get("USER_ID")}
        | {row["USER_ID"] for row in fixtures["trigger_fact"] if row.get("USER_ID")}
        | {row["USER_ID"] for row in fixtures["item_fact"] if row.get("USER_ID")}
    )
    departments = ["Customer Operations", "Claims Operations"]
    sites = ["Leeds", "Glasgow", "Remote"]
    today = dt.date.today()
    months = []
    year, month = today.year, today.month
    for _ in range(6):
        months.append(dt.date(year, month, 1))
        month -= 1
        if month == 0:
            month = 12
            year -= 1
    staff = []
    for index, user in enumerate(users):
        if index % 37 == 5:
            continue
        for month_date in months:
            staff.append(
                {
                    "user_id": user,
                    "name": f"Agent {index:04d}",
                    "login_id": f"login.{index:04d}",
                    "department": departments[index % len(departments)],
                    "team_id": f"team-{index % 4}",
                    "site": sites[index % len(sites)],
                    "month_date": month_date.isoformat(),
                }
            )
    return staff


def build_article_events(fixtures: dict[str, list[dict]]) -> list[dict]:
    """Synthetic Agent Assist knowledge events for the mapped pass.

    Deterministic: every third agent contact gets articles, and every second of
    those gets a click, so the reference implementation can predict the totals.
    """
    contacts = sorted(
        {
            (row["USER_ID"], row["CONVERSATION_ID"], row["SEGMENT_START"])
            for row in fixtures["segments"]
            if (row.get("PURPOSE") or "").lower() == "agent"
        }
    )
    seen: set[tuple[str, str]] = set()
    events: list[dict] = []
    for index, (user, conversation, segment_start) in enumerate(contacts):
        if (user, conversation) in seen:
            continue
        seen.add((user, conversation))
        if index % 3 != 0:
            continue
        article_count = 1 + (index % 3)
        for slot in range(article_count):
            kb, article_id, article_name, utterance = ARTICLES[(index + slot) % len(ARTICLES)]
            clicked = 1 if (index // 3) % 2 == 0 and slot == 0 else 0
            events.append(
                {
                    "conversation_id": conversation,
                    "session_id": f"sess-{conversation}",
                    "user_id": user,
                    "event_ts": segment_start,
                    "knowledge_base_id": kb,
                    "article_id": article_id,
                    "article_name": article_name,
                    "utterance_phrase": utterance,
                    "event_type": "Clicked" if clicked else "Presented",
                    "is_presented": 1,
                    "is_clicked": clicked,
                }
            )
    # An event with no matching conversation segment, and no article name, so the
    # agent-day spine and the '(unattributed)' fallback are both exercised.
    if events:
        events.append(
            {
                "conversation_id": "conv-orphan",
                "session_id": "sess-orphan",
                "user_id": "agent-orphan",
                "event_ts": events[0]["event_ts"],
                "knowledge_base_id": "kb-motor",
                "article_id": None,
                "article_name": None,
                "utterance_phrase": None,
                "event_type": "Presented",
                "is_presented": 1,
                "is_clicked": 0,
            }
        )
    return events


def build_attributes(fixtures: dict[str, list[dict]]) -> list[dict]:
    queues = ["Motor Service", "Home Claims", "Loyalty Retention"]
    call_types = ["Service", "Claims", "Retention"]
    journeys = ["Policy Change", "New Claim", "Renewal"]
    conversations = sorted({row["CONVERSATION_ID"] for row in fixtures["segments"] if row.get("CONVERSATION_ID")})
    rows = []
    for index, conversation in enumerate(conversations):
        rows.append(
            {
                "conversation_id": conversation,
                "queue_name": queues[index % len(queues)],
                "call_type": call_types[index % len(call_types)],
                "journey": journeys[index % len(journeys)],
                "business_area": "Retail",
                "outcome": "Resolved" if index % 4 else "Follow Up",
                "is_resolved": 1 if index % 4 else 0,
            }
        )
    return rows


def write_seed(path: Path, fixtures: dict[str, list[dict]]) -> None:
    """Emit the emulator seed file (JSON is valid YAML)."""

    def table(table_id: str, columns, rows: list[dict]) -> dict:
        return {
            "id": table_id,
            "columns": [{"name": name, "type": kind} for name, kind in columns],
            "data": [{name: row.get(name) for name, _ in columns} for row in rows],
        }

    seed = {
        "projects": [
            {
                "id": PROJECT,
                "datasets": [
                    {
                        "id": GENESYS_DS,
                        "tables": [
                            table("CONVERSATIONS_SEGMENT_FACT", SEGMENT_COLUMNS, fixtures["segments"]),
                            table("AGENT_CHECKLISTS", CHECKLIST_COLUMNS, fixtures["checklists"]),
                            table("AGENT_CHECKLIST_ITEMS", CHECKLIST_ITEM_COLUMNS, fixtures["checklist_items"]),
                            table("AGENT_CHECKLIST_ITEM_FACT", ITEM_FACT_COLUMNS, fixtures["item_fact"]),
                            table("AGENT_CHECKLIST_TRIGGER_FACT", TRIGGER_FACT_COLUMNS, fixtures["trigger_fact"]),
                            table("AGENT_CHECKLIST_FACT", CHECKLIST_FACT_COLUMNS, fixtures.get("checklist_fact", [])),
                        ],
                    },
                    {
                        "id": STAFF_DS,
                        "tables": [table("staff_list", STAFF_COLUMNS, fixtures["staff"])],
                    },
                    {
                        "id": REPORTING_DS,
                        "tables": [
                            table("AGENT_ASSIST_ARTICLE_FACT_TEST", ARTICLE_FACT_COLUMNS, fixtures["article_events"]),
                            table("CONVERSATION_ATTRIBUTES_TEST", ATTRIBUTE_COLUMNS, fixtures["attributes"]),
                        ],
                    },
                ],
            }
        ]
    }
    path.write_text(json.dumps(seed))


# ---------------------------------------------------------------------------
# Reference implementation (independent of the SQL)
# ---------------------------------------------------------------------------
def reference_agent_day(fixtures: dict[str, list[dict]], start: dt.date, end: dt.date, mapped: bool) -> dict:
    """Recompute the expected agent-day numbers straight from the fixture rows."""

    def to_int(value):
        if value in (None, ""):
            return None
        try:
            return int(str(value).strip())
        except ValueError:
            return None

    # --- contacts: collapse repeated segment timers, keep genuine re-handles ---
    sessions: dict[tuple, dict] = {}
    conversation_agents: dict[str, set[str]] = defaultdict(set)
    for row in fixtures["segments"]:
        if (row.get("PURPOSE") or "").lower() != "agent":
            continue
        if not row.get("USER_ID") or not row.get("CONVERSATION_ID"):
            continue
        segment_day = _parse_ts(row["SEGMENT_START"]).date()
        if not (start <= segment_day <= end):
            continue
        timers = (
            to_int(row.get("HANDLE_TIME")),
            to_int(row.get("TALK_TIME")),
            to_int(row.get("HELD_TIME")),
            to_int(row.get("ACW_TIME")),
        )
        key = (row["USER_ID"], row["CONVERSATION_ID"], segment_day, timers)
        session = sessions.setdefault(key, {"kb": set(), "assistant": False})
        session["assistant"] = session["assistant"] or bool(row.get("AGENT_ASSISTANT_ID"))
        for kb in (row.get("KNOWLEDGE_BASEIDS") or "").split(","):
            if kb.strip():
                session["kb"].add(kb.strip())
        conversation_agents[row["CONVERSATION_ID"]].add(row["USER_ID"])

    contacts: dict[tuple, dict] = {}
    for (user, conversation, day, timers) in sessions:
        record = contacts.setdefault(
            (user, conversation, day),
            {"handle": 0, "talk": 0, "hold": 0, "acw": 0, "sessions": 0, "kb": set()},
        )
        handle, talk, hold, acw = timers
        record["handle"] += handle or 0
        record["talk"] += talk or 0
        record["hold"] += hold or 0
        record["acw"] += acw or 0
        record["sessions"] += 1 if handle is not None else 0
        record["kb"] |= sessions[(user, conversation, day, timers)]["kb"]

    contact_day = {(user, conversation): day for (user, conversation, day) in contacts}

    # --- knowledge activity ---
    knowledge: dict[tuple, dict] = defaultdict(lambda: {"presented": 0, "clicked": 0})
    if mapped:
        for row in fixtures["article_events"]:
            user, conversation = row["user_id"], row["conversation_id"]
            day = contact_day.get((user, conversation)) or _parse_ts(row["event_ts"]).date()
            if not (start <= day <= end):
                continue
            bucket = knowledge[(user, conversation, day)]
            bucket["presented"] += row["is_presented"] or 0
            bucket["clicked"] += row["is_clicked"] or 0
    for (user, conversation, day), record in contacts.items():
        if (user, conversation, day) in knowledge:
            continue  # mapped events win, fallback is skipped
        for _ in record["kb"]:
            knowledge[(user, conversation, day)]["presented"] += 1

    # --- checklist instances ---
    triggers: dict[tuple, int] = defaultdict(int)
    for row in fixtures["trigger_fact"]:
        user, conversation = row["USER_ID"], row["CONVERSATION_ID"]
        day = contact_day.get((user, conversation)) or _parse_ts(row["TRIGGER_DATE"]).date()
        if not (start <= day <= end):
            continue
        triggers[(user, conversation, row["CHECKLIST_ID"], day)] += 1

    items: dict[tuple, dict] = defaultdict(lambda: {"logged": 0, "ticked": 0})
    for row in fixtures["item_fact"]:
        user, conversation = row["USER_ID"], row["CONVERSATION_ID"]
        item_ts = dt.datetime.fromtimestamp(int(row["START_DATE_TIME_KEY"]), tz=dt.timezone.utc).replace(tzinfo=None)
        day = contact_day.get((user, conversation)) or item_ts.date()
        if not (start <= day <= end):
            continue
        bucket = items[(user, conversation, row["CHECKLIST_ID"], day)]
        bucket["logged"] += 1
        if "ticked" in (str(row["STATE_FROM_AGENT"]).lower(), str(row["STATE_FROM_MODEL"]).lower()):
            bucket["ticked"] += 1

    instances: dict[tuple, str] = {}
    for key in set(triggers) | set(items):
        logged = items.get(key, {}).get("logged", 0)
        ticked = items.get(key, {}).get("ticked", 0)
        if logged > 0 and ticked >= logged:
            instances[key] = "fully_completed"
        elif ticked > 0:
            instances[key] = "partially_completed"
        else:
            instances[key] = "abandoned"

    # --- roll up to agent-day ---
    agent_day: dict[tuple, dict] = defaultdict(
        lambda: {
            "contacts": 0,
            "handle": 0,
            "talk": 0,
            "hold": 0,
            "acw": 0,
            "presented": 0,
            "clicked": 0,
            "launched": 0,
            "full": 0,
            "partial": 0,
            "abandoned": 0,
            "with_aa": 0,
            "without_aa": 0,
            "handle_with_aa": 0,
            "handle_without_aa": 0,
        }
    )
    for (user, conversation, day), record in contacts.items():
        bucket = agent_day[(user, day)]
        bucket["contacts"] += 1
        bucket["handle"] += record["handle"]
        bucket["talk"] += record["talk"]
        bucket["hold"] += record["hold"]
        bucket["acw"] += record["acw"]
        used_aa = knowledge.get((user, conversation, day), {}).get("presented", 0) + knowledge.get(
            (user, conversation, day), {}
        ).get("clicked", 0) > 0
        if used_aa:
            bucket["with_aa"] += 1
            bucket["handle_with_aa"] += record["handle"]
        else:
            bucket["without_aa"] += 1
            bucket["handle_without_aa"] += record["handle"]

    for (user, _conversation, day), record in knowledge.items():
        bucket = agent_day[(user, day)]
        bucket["presented"] += record["presented"]
        bucket["clicked"] += record["clicked"]

    for (user, _conversation, _checklist, day), status in instances.items():
        bucket = agent_day[(user, day)]
        bucket["launched"] += 1
        bucket["full"] += 1 if status == "fully_completed" else 0
        bucket["partial"] += 1 if status == "partially_completed" else 0
        bucket["abandoned"] += 1 if status == "abandoned" else 0

    totals = {
        "agent_day_rows": len(agent_day),
        "distinct_agents": len({user for user, _ in agent_day}),
        "contacts_handled": sum(b["contacts"] for b in agent_day.values()),
        "handle_time_seconds": sum(b["handle"] for b in agent_day.values()),
        "talk_time_seconds": sum(b["talk"] for b in agent_day.values()),
        "hold_time_seconds": sum(b["hold"] for b in agent_day.values()),
        "acw_time_seconds": sum(b["acw"] for b in agent_day.values()),
        "articles_presented": sum(b["presented"] for b in agent_day.values()),
        "articles_clicked": sum(b["clicked"] for b in agent_day.values()),
        "checklists_launched": sum(b["launched"] for b in agent_day.values()),
        "checklists_fully_completed": sum(b["full"] for b in agent_day.values()),
        "checklists_partially_completed": sum(b["partial"] for b in agent_day.values()),
        "checklists_abandoned": sum(b["abandoned"] for b in agent_day.values()),
        "agents_using_agent_assist": len({user for (user, _), b in agent_day.items() if b["presented"] + b["clicked"] > 0}),
        "contacts_with_agent_assist": sum(b["with_aa"] for b in agent_day.values()),
        "handle_time_with_agent_assist_seconds": sum(b["handle_with_aa"] for b in agent_day.values()),
    }
    return {"totals": totals, "agent_day": agent_day}


# ---------------------------------------------------------------------------
# Test run
# ---------------------------------------------------------------------------
class Results:
    def __init__(self) -> None:
        self.checks: list[tuple[str, bool, str]] = []

    def check(self, name: str, passed: bool, detail: str = "") -> None:
        self.checks.append((name, passed, detail))
        status = "PASS" if passed else "FAIL"
        print(f"  [{status}] {name}" + (f" - {detail}" if detail and not passed else ""))

    def compare(self, name: str, actual, expected) -> None:
        self.check(name, actual == expected, f"actual={actual} expected={expected}")

    @property
    def failed(self) -> int:
        return sum(1 for _, passed, _ in self.checks if not passed)


def strip_sql_comments(sql: str) -> str:
    """Remove -- and /* */ comments, leaving string literals untouched.

    Purely an emulator shim: its statement splitter mis-handles comments between
    statements, which real BigQuery has no problem with. Stripping them keeps the
    committed SQL fully commented while still being executable here.
    """
    out: list[str] = []
    index = 0
    length = len(sql)
    while index < length:
        char = sql[index]
        if char in ("'", '"'):
            quote = char
            out.append(char)
            index += 1
            while index < length:
                out.append(sql[index])
                if sql[index] == "\\":
                    index += 2
                    if index <= length:
                        out.append(sql[index - 1])
                    continue
                if sql[index] == quote:
                    index += 1
                    break
                index += 1
            continue
        if sql.startswith("--", index):
            while index < length and sql[index] != "\n":
                index += 1
            continue
        if sql.startswith("/*", index):
            end = sql.find("*/", index + 2)
            index = length if end == -1 else end + 2
            continue
        out.append(char)
        index += 1
    lines = [line.rstrip() for line in "".join(out).splitlines()]
    return "\n".join(line for line in lines if line.strip())


def read_sql(name: str, strip_comments: bool = True) -> str:
    sql = (SQL_DIR / name).read_text()
    for placeholder, replacement in REWRITES:
        sql = sql.replace(placeholder, replacement)
    return strip_sql_comments(sql) if strip_comments else sql


MAPPED_ARTICLE_VIEW = f"""
CREATE OR REPLACE VIEW `{PROJECT}.{REPORTING_DS}.vw_agent_assist_article_events` AS
SELECT
  conversation_id, session_id, user_id, event_ts, knowledge_base_id, article_id,
  article_name, utterance_phrase, event_type,
  IF(UPPER(event_type) IN ('PRESENTED','CLICKED'), 1, 0) AS is_presented,
  IF(UPPER(event_type) = 'CLICKED', 1, 0) AS is_clicked
FROM `{PROJECT}.{REPORTING_DS}.AGENT_ASSIST_ARTICLE_FACT_TEST`
WHERE event_ts IS NOT NULL AND user_id IS NOT NULL
"""

MAPPED_ATTRIBUTE_VIEW = f"""
CREATE OR REPLACE VIEW `{PROJECT}.{REPORTING_DS}.vw_conversation_attributes` AS
SELECT conversation_id, queue_name, call_type, journey, business_area, outcome, is_resolved
FROM `{PROJECT}.{REPORTING_DS}.CONVERSATION_ATTRIBUTES_TEST`
"""


def reset_objects(emulator: Emulator) -> None:
    """Drop anything a previous pass created (the emulator ignores OR REPLACE)."""
    for view in (
        "vw_agent_assist_article_events",
        "vw_conversation_attributes",
        "vw_agent_assist_articles_unnest",
        "vw_checklists_unnest",
    ):
        try:
            emulator.query(f"DROP VIEW IF EXISTS `{PROJECT}.{REPORTING_DS}.{view}`")
        except RuntimeError:
            pass
    for table in ("int_agent_ai_contact", "rpt_agent_assist_checklist_agent_day"):
        try:
            emulator.query(f"DROP TABLE IF EXISTS `{PROJECT}.{REPORTING_DS}.{table}`")
        except RuntimeError:
            pass


def run_pass(emulator: Emulator, fixtures: dict, results: Results, mapped: bool) -> None:
    label = "mapped contract views" if mapped else "unmapped contract views (current production state)"
    print(f"\n=== Pass: {label} ===")
    reset_objects(emulator)

    # Contract views
    emulator.query(read_sql("01_vw_agent_assist_article_events.sql"))
    emulator.query(read_sql("02_vw_conversation_attributes.sql"))
    if mapped:
        emulator.query(f"DROP VIEW IF EXISTS `{PROJECT}.{REPORTING_DS}.vw_agent_assist_article_events`")
        emulator.query(f"DROP VIEW IF EXISTS `{PROJECT}.{REPORTING_DS}.vw_conversation_attributes`")
        emulator.query(MAPPED_ARTICLE_VIEW)
        emulator.query(MAPPED_ATTRIBUTE_VIEW)
    results.check("contract views created", True)

    # The build script, exactly as it ships
    try:
        emulator.query(read_sql("03_build_agent_assist_checklist_report.sql"))
        results.check("build script ran without error", True)
    except RuntimeError as exc:
        results.check("build script ran without error", False, str(exc))
        return

    # Downstream views
    emulator.query(read_sql("04_vw_agent_assist_articles_unnest.sql"))
    emulator.query(read_sql("05_vw_checklists_unnest.sql"))
    results.check("unnest views created", True)

    mart = f"`{PROJECT}.{REPORTING_DS}.rpt_agent_assist_checklist_agent_day`"

    # The production QA assertions, minus the trailing summary SELECT
    qa_sql = read_sql("06_qa_checks.sql")
    assertions = [
        statement.strip() + ";"
        for statement in qa_sql.split(";")
        if statement.strip().upper().startswith("ASSERT")
    ]
    results.check("QA file contains assertions", len(assertions) >= 10, f"found {len(assertions)}")
    for index, assertion in enumerate(assertions, start=1):
        message = assertion.split("AS '")[-1].rstrip("';\n") if "AS '" in assertion else f"assertion {index}"
        try:
            emulator.query(assertion)
            results.check(f"QA assert {index}: {message}", True)
        except RuntimeError as exc:
            results.check(f"QA assert {index}: {message}", False, str(exc))

    # Window bounds actually used by the build
    window = emulator.query(
        f"SELECT CAST(MIN(report_window_start) AS STRING) AS s, CAST(MAX(report_window_end) AS STRING) AS e FROM {mart}"
    )[0]
    start = dt.date.fromisoformat(window["s"])
    end = dt.date.fromisoformat(window["e"])
    print(f"  reporting window from the script: {start} .. {end}")
    today = dt.date.today()
    month = today.month - 3
    year = today.year + (month - 1) // 12
    month = (month - 1) % 12 + 1
    results.compare("window start is the 1st of the month three months back", start, dt.date(year, month, 1))
    results.compare("window end is yesterday", end, today - dt.timedelta(days=1))

    # Grain
    duplicate_rows = int(
        emulator.scalar(
            f"SELECT COUNT(*) FROM (SELECT `date`, user_id FROM {mart} GROUP BY 1,2 HAVING COUNT(*)>1)"
        )
    )
    results.compare("one row per agent per day", duplicate_rows, 0)

    # Compare every headline total with the independent reference
    reference = reference_agent_day(fixtures, start, end, mapped)
    expected = reference["totals"]
    actual = emulator.query(
        f"""
        SELECT
          COUNT(*) AS agent_day_rows,
          COUNT(DISTINCT user_id) AS distinct_agents,
          SUM(contacts_handled) AS contacts_handled,
          SUM(handle_time_seconds) AS handle_time_seconds,
          SUM(talk_time_seconds) AS talk_time_seconds,
          SUM(hold_time_seconds) AS hold_time_seconds,
          SUM(acw_time_seconds) AS acw_time_seconds,
          SUM(articles_presented) AS articles_presented,
          SUM(articles_clicked) AS articles_clicked,
          SUM(checklists_launched) AS checklists_launched,
          SUM(checklists_fully_completed) AS checklists_fully_completed,
          SUM(checklists_partially_completed) AS checklists_partially_completed,
          SUM(checklists_abandoned) AS checklists_abandoned,
          COUNT(DISTINCT IF(agent_assist_used='Yes', user_id, NULL)) AS agents_using_agent_assist,
          SUM(contacts_with_agent_assist) AS contacts_with_agent_assist,
          SUM(handle_time_with_agent_assist_seconds) AS handle_time_with_agent_assist_seconds
        FROM {mart}
        """
    )[0]
    for key, want in expected.items():
        results.compare(f"total {key}", int(actual[key] or 0), want)

    # Row-level comparison for every agent-day, not just the totals
    rows = emulator.query(
        f"""
        SELECT CAST(`date` AS STRING) AS d, user_id, contacts_handled, handle_time_seconds,
               articles_presented, articles_clicked, checklists_launched,
               checklists_fully_completed, checklists_partially_completed, checklists_abandoned
        FROM {mart}
        """
    )
    mismatches = []
    for row in rows:
        key = (row["user_id"], dt.date.fromisoformat(row["d"]))
        want = reference["agent_day"].get(key)
        if want is None:
            mismatches.append((key, "missing from reference"))
            continue
        pairs = [
            ("contacts_handled", int(row["contacts_handled"] or 0), want["contacts"]),
            ("handle_time_seconds", int(row["handle_time_seconds"] or 0), want["handle"]),
            ("articles_presented", int(row["articles_presented"] or 0), want["presented"]),
            ("articles_clicked", int(row["articles_clicked"] or 0), want["clicked"]),
            ("checklists_launched", int(row["checklists_launched"] or 0), want["launched"]),
            ("checklists_fully_completed", int(row["checklists_fully_completed"] or 0), want["full"]),
            ("checklists_partially_completed", int(row["checklists_partially_completed"] or 0), want["partial"]),
            ("checklists_abandoned", int(row["checklists_abandoned"] or 0), want["abandoned"]),
        ]
        for name, got, wanted in pairs:
            if got != wanted:
                mismatches.append((key, f"{name} got={got} want={wanted}"))
    results.check(
        f"every agent-day row matches the reference ({len(rows)} rows)",
        not mismatches,
        "; ".join(f"{key}: {detail}" for key, detail in mismatches[:5]),
    )

    # Nested arrays must agree with the flat counts and be usable through the views
    article_rows = int(
        emulator.scalar(f"SELECT COUNT(*) FROM `{PROJECT}.{REPORTING_DS}.vw_agent_assist_articles_unnest`")
    )
    checklist_rows = int(
        emulator.scalar(f"SELECT COUNT(*) FROM `{PROJECT}.{REPORTING_DS}.vw_checklists_unnest`")
    )
    print(f"  article view rows: {article_rows}, checklist view rows: {checklist_rows}")
    view_articles = int(
        emulator.scalar(
            f"SELECT COALESCE(SUM(articles_presented),0) FROM `{PROJECT}.{REPORTING_DS}.vw_agent_assist_articles_unnest`"
        )
    )
    results.compare("article unnest view reconciles to the mart", view_articles, expected["articles_presented"])
    view_launched = int(
        emulator.scalar(
            f"SELECT COALESCE(SUM(checklists_launched),0) FROM `{PROJECT}.{REPORTING_DS}.vw_checklists_unnest`"
        )
    )
    results.compare("checklist unnest view reconciles to the mart", view_launched, expected["checklists_launched"])

    if mapped:
        results.check(
            "articles, clicks and utterances are populated when the feed is mapped",
            expected["articles_presented"] > 0
            and expected["articles_clicked"] > 0
            and int(emulator.scalar(f"SELECT COUNTIF(agent_assist_utterances != '') FROM {mart}")) > 0,
        )
        results.check(
            "queues populate from the conversation attribute view",
            int(emulator.scalar(f"SELECT COUNTIF(ARRAY_LENGTH(queues) > 0) FROM {mart}")) > 0,
        )
        results.check(
            "latest checklist name wins over the superseded version",
            int(
                emulator.scalar(
                    f"SELECT COUNTIF(checklist_names LIKE '%(old)%') FROM {mart}"
                )
            )
            == 0,
        )
    else:
        # With the knowledge feed unmapped there can be no clicks and no
        # utterances: anything reported comes from KNOWLEDGE_BASEIDS only.
        results.check(
            "no clicks or utterances while the knowledge feed is unmapped",
            int(emulator.scalar(f"SELECT COALESCE(SUM(articles_clicked),0) FROM {mart}")) == 0
            and int(emulator.scalar(f"SELECT COUNTIF(agent_assist_utterances != '') FROM {mart}")) == 0,
        )
        results.check(
            "queue attributes are empty while the attribute view is unmapped",
            int(emulator.scalar(f"SELECT COUNTIF(ARRAY_LENGTH(queues) > 0) FROM {mart}")) == 0,
        )

    # Contact table reconciliation and drill-down filters
    contact_table = f"`{PROJECT}.{REPORTING_DS}.int_agent_ai_contact`"
    contact_duplicates = int(
        emulator.scalar(
            f"SELECT COUNT(*) FROM (SELECT user_id, conversation_id FROM {contact_table} GROUP BY 1,2 HAVING COUNT(*)>1)"
        )
    )
    results.compare("one contact row per agent per conversation", contact_duplicates, 0)
    results.compare(
        "monthly staff_list did not fan out agent-days",
        int(emulator.scalar(f"SELECT COUNT(*) FROM {mart}")),
        expected["agent_day_rows"],
    )
    results.check(
        "staff login_id is populated for matched agents",
        int(emulator.scalar(f"SELECT COUNTIF(staff_matched AND login_id IS NOT NULL) FROM {mart}")) > 0,
    )

    # Sample business questions from the acceptance criteria
    print("  sample acceptance-criteria answers:")
    for question, sql in {
        "agents using Agent Assist": f"SELECT COUNT(DISTINCT user_id) FROM {mart} WHERE agent_assist_used='Yes'",
        "articles presented": f"SELECT COALESCE(SUM(articles_presented),0) FROM {mart}",
        "articles clicked": f"SELECT COALESCE(SUM(articles_clicked),0) FROM {mart}",
        "checklist completion rate": (
            f"SELECT ROUND(SAFE_DIVIDE(SUM(checklists_fully_completed), SUM(checklists_launched)), 4) FROM {mart}"
        ),
        "AHT with Agent Assist": (
            f"SELECT ROUND(SAFE_DIVIDE(SUM(handle_time_with_agent_assist_seconds), SUM(contacts_with_agent_assist)), 1) FROM {mart}"
        ),
        "AHT without Agent Assist": (
            f"SELECT ROUND(SAFE_DIVIDE(SUM(handle_time_without_agent_assist_seconds), SUM(contacts_without_agent_assist)), 1) FROM {mart}"
        ),
        "hold with Agent Assist": (
            f"SELECT ROUND(SAFE_DIVIDE(SUM(hold_time_with_agent_assist_seconds), SUM(contacts_with_agent_assist)), 1) FROM {mart}"
        ),
        "hold without Agent Assist": (
            f"SELECT ROUND(SAFE_DIVIDE(SUM(hold_time_without_agent_assist_seconds), SUM(contacts_without_agent_assist)), 1) FROM {mart}"
        ),
    }.items():
        print(f"    {question}: {emulator.scalar(sql)}")

    top_checklists = emulator.query(
        f"""
        SELECT checklist_name,
               SUM(checklists_launched) AS launched,
               SUM(checklists_fully_completed) AS fully,
               SUM(checklists_partially_completed) AS partially
        FROM `{PROJECT}.{REPORTING_DS}.vw_checklists_unnest`
        GROUP BY checklist_name
        ORDER BY launched DESC
        LIMIT 5
        """
    )
    for row in top_checklists:
        print(
            f"    checklist '{row['checklist_name']}': launched {row['launched']}, "
            f"fully completed {row['fully']}, partially completed {row['partially']}"
        )

    if mapped:
        top_articles = emulator.query(
            f"""
            SELECT COALESCE(article_name, article_key) AS article,
                   SUM(articles_presented) AS presented,
                   SUM(articles_clicked) AS clicked
            FROM `{PROJECT}.{REPORTING_DS}.vw_agent_assist_articles_unnest`
            GROUP BY article
            ORDER BY presented DESC
            LIMIT 5
            """
        )
        for row in top_articles:
            print(f"    article '{row['article']}': presented {row['presented']}, clicked {row['clicked']}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--csv-dir", type=Path, help="directory of real Genesys CSV extracts")
    parser.add_argument("--port", type=int, default=9070)
    parser.add_argument(
        "--limit-segments",
        type=int,
        default=2500,
        help="cap on segment rows loaded from --csv-dir, 0 for no cap (the emulator is memory hungry)",
    )
    args = parser.parse_args()

    if args.csv_dir:
        print(f"Loading fixtures from {args.csv_dir}")
        fixtures = load_csv_fixtures(args.csv_dir)
        before = len(fixtures["segments"])
        fixtures = subsample(fixtures, args.limit_segments)
        if len(fixtures["segments"]) != before:
            print(f"Subsampled whole conversations: {before} -> {len(fixtures['segments'])} segment rows")
    else:
        print("Using built-in synthetic fixtures")
        fixtures = build_synthetic_fixtures(dt.date.today() - dt.timedelta(days=20))

    fixtures["staff"] = build_staff(fixtures)
    fixtures["article_events"] = build_article_events(fixtures)
    fixtures["attributes"] = build_attributes(fixtures)
    print(
        "Fixture rows: "
        + ", ".join(f"{name}={len(rows)}" for name, rows in fixtures.items())
    )

    seed_path = Path(tempfile.gettempdir()) / "bq_agent_ai_seed.json"
    write_seed(seed_path, fixtures)

    results = Results()
    emulator = Emulator(args.port, seed_path)
    try:
        run_pass(emulator, fixtures, results, mapped=False)
        run_pass(emulator, fixtures, results, mapped=True)
    finally:
        emulator.close()

    total = len(results.checks)
    print(f"\n{total - results.failed}/{total} checks passed")
    return 1 if results.failed else 0


if __name__ == "__main__":
    sys.exit(main())
