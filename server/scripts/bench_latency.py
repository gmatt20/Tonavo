"""Benchmarks the intent pipeline's real latency against a synthetic calendar.

This isolates the one thing most worth investing in — the
intent model call — from everything around it that's either noisy and
external (a real Google Calendar round trip) or not ours to optimize
(Deepgram STT). The calendar here is a fake, in-memory stand-in that
answers instantly, so the only genuinely slow network call left is the
real Claude request. That makes this number comparable run over run as the
system prompt, model, or context size changes — a real Google Calendar
benchmark would mostly measure Google's API that day.

This is NOT the full "key release to calendar change" number from
the client — that one also includes STT finalization and a real Calendar
write, both end-to-end/client-side concerns. See client/.../AppDelegate's
dev latency logging for that half.

Usage (from server/, so .env and the app package both resolve):
    uv run python scripts/bench_latency.py
    uv run python scripts/bench_latency.py --runs 5 --json
"""

import argparse
import asyncio
import json
import statistics
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app import main as server_main  # noqa: E402  (path must be set up first)
from app.config import settings  # noqa: E402

UTC = timezone.utc

#: Rough provider rates in USD. Update when pricing changes — the point is a
#: real per-command number to price against, not perfect precision.
LLM_INPUT_PER_MTOK = 3.0
LLM_OUTPUT_PER_MTOK = 15.0
LLM_CACHE_READ_PER_MTOK = 0.30
LLM_CACHE_WRITE_PER_MTOK = 3.75
STT_PER_MINUTE = 0.0043
TTS_PER_1K_CHARS = 0.03

#: Fallbacks for the per-command estimate: roughly how long a spoken command
#: is, and how many characters a short reply runs. Overridable on the CLI.
DEFAULT_AUDIO_SECONDS = 5.0
DEFAULT_REPLY_CHARS = 90


class _FakeCalendar:
    """Answers instantly — stands in for a real Google Calendar round trip,
    which this benchmark deliberately excludes (see module docstring).
    """

    def apply(self, action) -> dict:
        return {"undo": {"type": "noop"}}


def _synthetic_context(now: datetime) -> tuple[dict, set[str]]:
    """A small, realistic week of events — enough that "my 3pm," "Thursday,"
    and "my dentist appointment" all resolve to something real, the same
    way the headline demo flow expects.
    """
    today_3pm = now.replace(hour=15, minute=0, second=0, microsecond=0)
    if today_3pm < now:
        today_3pm += timedelta(days=1)

    def event(id_: str, title: str, start: datetime, hours: float, **extra) -> dict:
        end = start + timedelta(hours=hours)
        body = {
            "id": id_, "summary": title,
            "start": {"dateTime": start.isoformat()}, "end": {"dateTime": end.isoformat()},
        }
        body.update(extra)
        return body

    events = [
        event("evt_3pm", "1:1 with Sam", today_3pm, 1),
        event("evt_standup", "Standup", now.replace(hour=9, minute=30), 0.25,
              recurringEventId="series_standup"),
        event("evt_dentist", "Dentist appointment", today_3pm + timedelta(days=3, hours=-3), 1),
        event("evt_review", "Design review", today_3pm + timedelta(days=1), 1.5,
              attendees=[{"self": True}, {"self": False, "email": "lee@example.com"}]),
    ]
    return {"now": now.isoformat(), "events": events}, {e["id"] for e in events}


TRANSCRIPTS = [
    # The headline demo command — exercises two actions in
    # one call (update_event + create_event), the realistic worst case.
    "Move my 3pm to Thursday and block focus time Friday morning.",
    "What do I have today?",
    "When am I free for an hour this week?",
    "Cancel my dentist appointment.",
    "Schedule a call with Sam tomorrow at 2pm.",
]


async def _run_once(transcript: str, user_timezone: str) -> dict:
    now = datetime.now(UTC)
    calendar_context, existing_ids = _synthetic_context(now)

    intent_ms: list[float] = []
    stage_marks: list[tuple[str, float]] = []
    server_main._intent_parser.last_usage = None
    t_start = time.monotonic()

    original_parse = server_main._intent_parser.parse

    async def timed_parse(*args, **kwargs):
        t0 = time.monotonic()
        result = await original_parse(*args, **kwargs)
        intent_ms.append((time.monotonic() - t0) * 1000)
        return result

    async def on_status(message: str) -> None:
        stage_marks.append((message, (time.monotonic() - t_start) * 1000))

    server_main._intent_parser.parse = timed_parse
    try:
        result = await server_main._resolve_command(
            transcript, _FakeCalendar(), calendar_context, existing_ids, user_timezone,
            [], None, False, on_status=on_status,
        )
    finally:
        server_main._intent_parser.parse = original_parse

    total_ms = (time.monotonic() - t_start) * 1000
    return {
        "transcript": transcript,
        "total_ms": total_ms,
        "intent_model_ms": intent_ms[0] if intent_ms else None,
        "overhead_ms": total_ms - (intent_ms[0] if intent_ms else 0),
        "stages": stage_marks,
        "reply": result["reply"],
        "usage": server_main._intent_parser.last_usage or {},
    }


def _llm_cost(usage: dict) -> float:
    """The intent call's cost from its real token counts."""
    return (
        usage.get("input_tokens", 0) / 1_000_000 * LLM_INPUT_PER_MTOK
        + usage.get("output_tokens", 0) / 1_000_000 * LLM_OUTPUT_PER_MTOK
        + usage.get("cache_read_input_tokens", 0) / 1_000_000 * LLM_CACHE_READ_PER_MTOK
        + usage.get("cache_creation_input_tokens", 0) / 1_000_000 * LLM_CACHE_WRITE_PER_MTOK
    )


def _percentile(values: list[float], p: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    index = min(int(len(ordered) * p), len(ordered) - 1)
    return ordered[index]


async def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs", type=int, default=3, help="Iterations per transcript.")
    parser.add_argument("--timezone", default="America/Los_Angeles")
    parser.add_argument("--json", action="store_true", help="Print raw results as JSON instead of a table.")
    parser.add_argument("--model", help="Override settings.intent_model for this run.")
    parser.add_argument(
        "--audio-seconds", type=float, default=DEFAULT_AUDIO_SECONDS,
        help="Assumed spoken-command length, for the Deepgram STT cost estimate.",
    )
    parser.add_argument(
        "--reply-chars", type=int, default=DEFAULT_REPLY_CHARS,
        help="Assumed reply length, for the TTS cost estimate.",
    )
    args = parser.parse_args()

    if args.model:
        settings.intent_model = args.model

    all_results: list[dict] = []
    for transcript in TRANSCRIPTS:
        for _ in range(args.runs):
            all_results.append(await _run_once(transcript, args.timezone))

    if args.json:
        print(json.dumps(all_results, indent=2))
        return

    print(f"{'transcript':<55} {'total ms':>9} {'intent ms':>10}")
    print("-" * 78)
    for transcript in TRANSCRIPTS:
        runs = [r for r in all_results if r["transcript"] == transcript]
        totals = [r["total_ms"] for r in runs]
        intents = [r["intent_model_ms"] for r in runs if r["intent_model_ms"] is not None]
        label = transcript if len(transcript) <= 53 else transcript[:52] + "…"
        print(f"{label:<55} {statistics.median(totals):>9.0f} {statistics.median(intents):>10.0f}")

    all_totals = [r["total_ms"] for r in all_results]
    all_intents = [r["intent_model_ms"] for r in all_results if r["intent_model_ms"] is not None]
    print("-" * 78)
    print(
        f"{'ALL (p50 / p95)':<55} "
        f"{_percentile(all_totals, 0.5):>4.0f}/{_percentile(all_totals, 0.95):>4.0f} "
        f"{_percentile(all_intents, 0.5):>5.0f}/{_percentile(all_intents, 0.95):>4.0f}"
    )
    print(
        "\n'total ms' = everything _resolve_command does, with a fake calendar "
        "(no real Google round trip). 'intent ms' = just the Claude call — "
        "the number to watch when the system prompt or model changes."
    )

    usages = [result["usage"] for result in all_results if result.get("usage")]
    if usages:
        stt_cost = args.audio_seconds / 60 * STT_PER_MINUTE
        tts_cost = args.reply_chars / 1000 * TTS_PER_1K_CHARS
        avg_llm = statistics.mean(_llm_cost(usage) for usage in usages)
        print("\nCost per command (estimate)")
        print(
            "  tokens  in {:.0f} / out {:.0f} / cache-read {:.0f} / cache-write {:.0f}".format(
                statistics.mean(u.get("input_tokens", 0) for u in usages),
                statistics.mean(u.get("output_tokens", 0) for u in usages),
                statistics.mean(u.get("cache_read_input_tokens", 0) for u in usages),
                statistics.mean(u.get("cache_creation_input_tokens", 0) for u in usages),
            )
        )
        print(f"  LLM ${avg_llm:.5f} + STT ${stt_cost:.5f} + TTS ${tts_cost:.5f}")
        print(
            f"  voice, no TTS: ${avg_llm + stt_cost:.5f}    "
            f"with spoken reply: ${avg_llm + stt_cost + tts_cost:.5f}"
        )


if __name__ == "__main__":
    asyncio.run(main())
