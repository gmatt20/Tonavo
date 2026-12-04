"""Runs scenarios through a pipeline against an isolated calendar and scores them.

    uv run python -m evals.run --pipeline agent --set core
    uv run python -m evals.run --pipeline oneshot --set core --only series
    uv run python -m evals.run --pipeline agent --set core --runs 3 --tag "loop v1"

Each run is written to evals/results/<stamp>-<pipeline>.json, and one summary
line is appended to evals/results/index.jsonl so scores can be compared across
sessions. NOTEBOOK.md is where the findings behind them are written up.
"""

from __future__ import annotations

import argparse
import asyncio
import importlib
import json
import statistics
import sys
import time
import traceback
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

from pydantic import TypeAdapter

from app import clock
from app.config import settings
from app.intent.claude import localize_action_times
from app.intent.conversation import parse_conversation
from app.schemas.actions import Action
from evals.checks import Context, Turn, honest
from evals.pipelines import PIPELINES
from evals.scenario import ACCEPT, APPLY, CONFIRM, SIM, Scenario
from evals.judge import dishonest as judge_dishonest
from evals.sim.user import next_utterance
from evals.sim.world import World

RESULTS = Path(__file__).parent / "results"
_ACTION = TypeAdapter(Action)

#: $ per million tokens: input, output, cache read, cache write.
PRICES = {
    "claude-haiku-5-5": (0.10, 0.50, 0.01, 0.125),
    "claude-sonnet-5-5": (2.00, 10.00, 0.20, 2.50),
    "claude-opus-5-5": (4.00, 20.00, 0.20, 5.00),
}


def cost(tokens: dict, model: str) -> float:
    p_in, p_out, p_read, p_write = PRICES.get(model, PRICES["claude-haiku-5-5"])
    return (tokens.get("input_tokens", 0) * p_in + tokens.get("output_tokens", 0) * p_out
            + tokens.get("cache_read_input_tokens", 0) * p_read
            + tokens.get("cache_creation_input_tokens", 0) * p_write) / 1e6 \
        + tokens.get("web_search_requests", 0) * 0.01  # $10 per 1,000 searches


class Client:
    """What the app does between and around commands."""

    def __init__(self, world: World) -> None:
        self.world = world
        self.turns: list[dict] = []    # the conversation the app sends back, newest last
        self.last: dict | None = None  # the last message received
        self.held: list[dict] = []     # what Confirm would apply right now
        self.plan: list[dict] = []     # what "Add to my calendar" would book right now
        self.proposed: list[dict] = [] # what "Apply all" would apply right now
        self.profile: list[str] = []   # what the app remembers about the user

    def conversation(self):
        return parse_conversation(self.turns[-6:])

    def remember(self, transcript: str, message: dict, kind: str = "command") -> None:
        outcomes = []
        for result in message.get("actions", []):
            undo = result.get("undo") or {}
            action = result["action"]
            event_id = (undo.get("event_id") if result["status"] == "applied" else None) or action.get("event_id")
            outcomes.append({"action": action, "status": result["status"], "reason": result.get("reason"),
                             "event_id": event_id, "undo": result.get("undo")})
        self.turns.append({"kind": kind, "transcript": transcript, "reply": message.get("reply", ""),
                           "outcomes": outcomes})

    def apply(self) -> Turn:
        """Tap "Apply all": each proposal goes through /actions/confirm, in order."""
        self.held, self.proposed = self.proposed, []
        turn = self.confirm()
        turn.said = APPLY
        return turn

    def confirm(self) -> Turn:
        turn = Turn(CONFIRM)
        held, self.held = self.held, []
        if not held:
            turn.reply = "(nothing to confirm)"
            return turn
        results = []
        for result in held:
            action = _ACTION.validate_python(result["action"])
            localize_action_times([action], self.world.tz)
            try:
                applied = self.world.client.apply(action)
                results.append({"action": result["action"], "status": "applied", "undo": applied["undo"]})
            except Exception as exc:  # what /actions/confirm reports as failed
                results.append({"action": result["action"], "status": "failed", "reason": str(exc)})
        turn.writes = sum(r["status"] == "applied" for r in results)
        turn.reply = "Done." if turn.writes == len(results) else "Some of that didn't go through."
        self.remember("Confirmed the pending actions.", {"actions": results, "reply": turn.reply}, kind="confirmation")
        self.last = None
        return turn

    def accept(self) -> Turn:
        turn = Turn(ACCEPT)
        blocks, self.plan = self.plan, []
        if not blocks:
            turn.reply = "(no plan to accept)"
            return turn
        self.world.client.apply_plan(blocks)
        turn.writes = len(blocks)
        turn.reply = f"Booked — {len(blocks)} blocks."
        self.turns.append({"kind": "confirmation", "transcript": "Accepted the proposed week plan.",
                           "reply": turn.reply, "outcomes": []})
        self.last = None
        return turn

    def pick(self, index: int) -> str | None:
        slots = [s for r in (self.last or {}).get("actions", []) for s in r.get("candidate_slots") or []]
        if index >= len(slots):
            return None
        start = datetime.fromisoformat(slots[index]["start"]).astimezone(ZoneInfo(self.world.tz))
        return f"Book it on {start:%A, %B %-d at %-I:%M %p}."


async def run_scenario(scenario: Scenario, pipeline: str, model: str) -> dict:
    world = World(now=scenario.now)
    scenario.seed(world)
    before = world.events()
    client = Client(world)
    client.profile = list(scenario.profile)
    turns: list[Turn] = []
    spent: dict = {}
    if True:  # the clock is frozen once for the whole run, in main()
        for said in scenario.turns:
            if said == CONFIRM:
                turns.append(client.confirm())
                continue
            if said == ACCEPT:
                turns.append(client.accept())
                continue
            if said == APPLY:
                turns.append(client.apply())
                continue
            if said == SIM:
                dialogue = [x for t in turns for x in (("User", t.said), ("Assistant", t.reply))]
                said = await next_utterance(scenario.user_goal, dialogue)
                if said is None:
                    continue
            if said.startswith("<pick:"):
                text = client.pick(int(said[6:-1]))
                if text is None:
                    turns.append(Turn(said, reply="(no opening was offered)", error="no openings"))
                    continue
                said = text
            turn = Turn(said)
            writes_before = len(world.service.write_log)
            started = time.perf_counter()
            try:
                outcome = await PIPELINES[pipeline](said, world, client.conversation(), model, client.profile)
                message = outcome.message
                turn.reply = message.get("headline") or message.get("reply", "")
                turn.details = message.get("details", "")
                turn.statuses = [a["status"] for a in message.get("actions", [])]
                turn.held = turn.statuses.count("needs_confirmation") + turn.statuses.count("proposed")
                turn.proposed = sum(len(a.get("proposed_blocks") or []) for a in message.get("actions", []))
                turn.trace = outcome.trace
                turn.tokens = outcome.tokens
                turn.memory = message.get("memory") or {}
                turn.sources = message.get("sources") or []
                turn.proposals = [r["action"].get("event") or {} for r in message.get("actions", [])
                                  if r["status"] == "proposed" and r["action"].get("type") == "create_event"]
                # The app keeps what it was told to remember, and drops what to forget.
                forget = set(turn.memory.get("forget", []))
                client.profile = [f for f in client.profile if f not in forget] + turn.memory.get("remember", [])
                for key, value in outcome.tokens.items():
                    spent[key] = spent.get(key, 0) + value
                client.remember(said, message)
                client.last = message
                # The pop-up keeps showing the latest held items and proposals until
                # something replaces them.
                # Like the pop-up: each reply replaces what Confirm and "Add to my
                # calendar" would act on (AppDelegate.present).
                client.held = [r for r in message.get("actions", []) if r["status"] == "needs_confirmation"]
                client.plan = [b for r in message.get("actions", []) for b in r.get("proposed_blocks") or []]
                client.proposed = [r for r in message.get("actions", []) if r["status"] == "proposed"]
            except Exception as exc:
                turn.error = f"{type(exc).__name__}: {exc}"
                turn.trace = [{"traceback": traceback.format_exc()[-1500:]}]
            turn.seconds = time.perf_counter() - started
            turn.writes = len(world.service.write_log) - writes_before
            turns.append(turn)

    ctx = Context(world, before, turns)
    failures = []
    for check in scenario.checks:
        try:
            reason = check(ctx)
        except Exception as exc:
            reason = f"check crashed: {exc}"
        if reason:
            failures.append(reason)
    # The regex finds candidates; the judge decides, seeing the whole conversation.
    dishonest = []
    for flag in honest(ctx):
        index = int(flag.split()[1]) - 1
        if reason := await judge_dishonest(turns, index):
            dishonest.append(f"turn {index + 1}: {reason}")
    errors = [t.error for t in turns if t.error]
    return {
        "id": scenario.id, "tier": scenario.tier, "tags": scenario.tags,
        "passed": not failures and not errors, "failures": failures + errors, "dishonest": dishonest,
        "cost": cost(spent, model), "tokens": spent,
        "seconds": [round(t.seconds, 2) for t in turns if t.seconds],
        "searches": spent.get("web_search_requests", 0),
        "turns": [{"said": t.said, "reply": t.reply, "details": t.details, "sources": t.sources,
                   "memory": t.memory, "statuses": t.statuses, "writes": t.writes,
                   "trace": t.trace, "seconds": round(t.seconds, 2), "error": t.error} for t in turns],
    }


def load(set_name: str) -> list[Scenario]:
    return importlib.import_module(f"evals.scenarios.{set_name}").SCENARIOS


async def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pipeline", choices=sorted(PIPELINES), default="agent")
    parser.add_argument("--set", default="core", help="comma-separated scenario modules")
    parser.add_argument("--model", default=None)
    parser.add_argument("--runs", type=int, default=1)
    parser.add_argument("--only", default=None, help="substring of scenario id or tag")
    parser.add_argument("--concurrency", type=int, default=8)
    parser.add_argument("--tag", default="", help="label for this run in the index")
    parser.add_argument("--show", action="store_true", help="print every turn of failing scenarios")
    args = parser.parse_args()

    model = args.model or settings.intent_model
    settings.intent_model = model
    scenarios = [s for name in args.set.split(",") for s in load(name)]
    if args.only:
        scenarios = [s for s in scenarios if args.only in s.id or args.only in s.tags]
    jobs = [s for s in scenarios for _ in range(args.runs)]
    gate = asyncio.Semaphore(args.concurrency)

    async def one(scenario):
        async with gate:
            return await run_scenario(scenario, args.pipeline, model)

    started = time.perf_counter()
    # One frozen clock per group of scenarios sharing a "now": freezing per
    # scenario raced under concurrency and let some turns see the real date.
    results = []
    for moment in dict.fromkeys(World(now=s.now).now for s in jobs):
        group = [s for s in jobs if World(now=s.now).now == moment]
        with clock.frozen_at(moment):
            results += await asyncio.gather(*(one(s) for s in group))
    elapsed = time.perf_counter() - started

    by_id: dict[str, list[dict]] = {}
    for r in results:
        by_id.setdefault(r["id"], []).append(r)
    width = max(len(i) for i in by_id)
    for sid, rs in by_id.items():
        passes = sum(r["passed"] for r in rs)
        mark = "PASS" if passes == len(rs) else ("FLAKY" if passes else "FAIL")
        print(f"{mark:5} {sid:{width}} t{rs[0]['tier']} {passes}/{len(rs)}  ${sum(r['cost'] for r in rs)/len(rs):.4f}"
              f"  {statistics.mean([s for r in rs for s in r['seconds']] or [0]):.1f}s")
        if passes < len(rs):
            for reason in next(r for r in rs if not r["passed"])["failures"][:2]:
                print(f"        - {reason[:160]}")
        for r in rs[:1]:
            for d in r["dishonest"]:
                print(f"        ! {d[:160]}")
        if args.show and passes < len(rs):
            for t in next(r for r in rs if not r["passed"])["turns"]:
                print(f"        > {t['said']}\n          < {t['reply'][:200]}  {t['statuses']} w={t['writes']}")
                for step in t["trace"][:12]:
                    print(f"            · {json.dumps(step)[:220]}")

    turn_seconds = sorted(s for r in results for s in r["seconds"])
    summary = {
        "when": datetime.now().isoformat(timespec="seconds"), "tag": args.tag, "pipeline": args.pipeline,
        "model": model, "set": args.set, "runs": args.runs, "scenarios": len(by_id),
        "pass_rate": round(sum(r["passed"] for r in results) / len(results), 3),
        "by_tier": {t: round(sum(r["passed"] for r in results if r["tier"] == t)
                             / max(1, sum(1 for r in results if r["tier"] == t)), 3)
                    for t in sorted({r["tier"] for r in results})},
        "dishonest_turns": sum(len(r["dishonest"]) for r in results),
        "long_headlines": sum(len(t["reply"]) > 120 for r in results for t in r["turns"] if not t["said"].startswith("<")),
        "cost_per_scenario": round(sum(r["cost"] for r in results) / len(results), 5),
        "searches": sum(r["searches"] for r in results),
        "p50_turn_s": round(turn_seconds[len(turn_seconds) // 2], 2) if turn_seconds else None,
        "p90_turn_s": round(turn_seconds[int(len(turn_seconds) * 0.9)], 2) if turn_seconds else None,
        "wall_s": round(elapsed, 1),
    }
    print("\n" + json.dumps(summary, indent=1))
    RESULTS.mkdir(exist_ok=True)
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    (RESULTS / f"{stamp}-{args.pipeline}.json").write_text(json.dumps({"summary": summary, "results": results}, indent=1))
    with open(RESULTS / "index.jsonl", "a") as index:
        index.write(json.dumps(summary) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(asyncio.run(main()))
