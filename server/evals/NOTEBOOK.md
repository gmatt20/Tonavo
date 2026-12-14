# Tonavo agent lab notebook

The running record of how Tonavo's agent is measured and improved: what was
tried, what it scored, what it taught us, and what is still weak. Newest
iteration last. Raw results for every run are in `results/` (one JSON per run,
one summary line per run in `results/index.jsonl`).

## How to run

```
cd server
uv run python -m evals.run --pipeline agent --set core,frontier --runs 3 --tag "what changed"
uv run python -m evals.run --pipeline oneshot --set core --only series --show   # failures with traces
```

- `--pipeline`: `oneshot` (the original forced-tool-call path) or `agent` (the loop in `app/agent`).
- `--set`: scenario modules in `evals/scenarios/` (`core`, `frontier`, …).
- `--show`: prints each failing conversation turn by turn with the agent's tool calls.

## The environment

- **Isolated calendar** (`evals/sim/google_fake.py`): an in-memory Google
  Calendar v3 service under the *real* `GoogleCalendarClient`, so validation,
  apply, undo and time-zone code run unchanged. It models Google behaviour that
  has bitten Tonavo: instance ids and exceptions, expansion in the event's own
  zone (DST-correct), "Missing time zone definition" for repeating events, the
  RFC 5545 rule that a series' start is always an occurrence, and empty time
  ranges. A behaviour it gets wrong is a bug in the environment, not the agent.
- **Worlds** (`evals/sim/world.py`): a seeded calendar at a frozen moment —
  Monday 16 Nov 2026, 9:00 AM Pacific — addressed by day offsets.
- **Simulated app** (`evals/run.py`, `Client`): sends the same six-turn
  conversation memory the app sends, taps Confirm, taps an offered opening with
  the app's exact "Book it on …" text, and accepts proposed plans.
- **Outcome checks** (`evals/checks.py`): judge the final calendar (event on a
  day at a time, weekly pattern across four weeks, counts, no overlaps), side
  effects (`untouched` — nothing else changed), and conversation (asked, made no
  writes, mentioned). Plus an honesty scan: a reply claiming a change in a turn
  that made none.
- **Scenario sets**: `core` (33, a student's week, tiers 1–4) and `frontier`
  (20, a parent with a work calendar — held out: written before tuning, run
  only to measure).

Clock: everything reads time through `app/clock.py`, frozen once per run.

## Baseline — one-shot pipeline (production as of 2026-12-02)

| set | pass | t1 | t2 | t3 | t4 | $/scenario | p50 / p90 turn |
|---|---|---|---|---|---|---|---|
| core ×3 | 64.6% | 100% | 70% | 36% | 75% | 0.0008 | 1.4 s / 2.0 s |
| frontier ×2 | 45% | — | 67% | 38% | 0% | 0.0008 | 1.6 s / 2.0 s |

Failure classes: no action can express it (series weekday change, guests on an
existing event); one-shot can't look things up (busiest day, conflicts,
"everything on Friday"); bulk and coordinated edits (swap, clear an afternoon).

Bugs the environment found in production code on day one:
- **Planner placed "afternoon" blocks at 6 AM** for any week already under way:
  days were built in UTC because `now` (UTC) won `max(window_start, now)`.
  Fixed in `planner._candidate_days`.
- **Moving a series to another weekday did the wrong thing silently**: only its
  start moved, so a Saturday series became one Friday plus every Saturday.
  Fixed: the executor shifts BYDAY with the start (`_shifted_rule`) and aligns
  the start when only the days change (`_aligned_start`).
- **Undoing any series time change failed on Google** ("Missing time zone
  definition"): undo carries numeric offsets only. Fixed: fall back to the
  event's own zone.
- **Moving with only a new start** left the old end behind (an empty range on
  Google for a later move). Fixed: a start-only move keeps the length.

## Iteration 1 — a tool-using agent loop

Architecture (`app/agent/`):
- `loop.py`: read → act → check → reply. Up to 8 steps; the reply is the
  model's final text *after* tool results, so it can't describe a change that
  didn't happen. Same response contract as the one-shot path.
- `session.py`: executes tools; every write goes through `ActionValidator` and
  `GoogleCalendarClient.apply`, so holds (clashes, deletes) and undo are
  unchanged. Validator rejections come back to the model as fixable errors
  instead of dead ends. Clashes only with something the same step is also
  moving (a swap's other half) are not held.
- `agenda.py`: the calendar rendered for reading — grouped by day with weekday
  names, local times, ids, and each series' rule in words — plus a 21-day
  weekday↔date table. The model reads answers instead of doing date maths.
- `tools.py`: search (spelling-tolerant), get, find free time, create, update
  (time, title, location, notes, guests, repeat days; scope this/series),
  delete, propose plan. Times are local wall-clock strings.
- `prompt.py`: ~30 lines of principles replacing ~220 lines of case rules.
- New executor capabilities behind `UpdateEvent` fields hidden from the
  one-shot schema (`SkipJsonSchema`) so the baseline stays byte-identical.

| set | pass | t1 | t2 | t3 | t4 | $/scenario | p50 / p90 turn |
|---|---|---|---|---|---|---|---|
| core ×3 | **99.0%** | 100% | 100% | 100% | 92% | 0.0010 | 2.9 s / 5.3 s |
| frontier ×2 (unseen) | **75%** | — | 89% | 81% | 17% | 0.0012 | 2.8 s / 4.8 s |

Lessons:
- Most one-shot failures were architectural (no lookup, no feedback, no
  capability), not intelligence: same model, same cost, +34 points.
- Cost: unchanged. **Latency doubled** (two calls minimum). Next lever.
- Harness lesson: freezing the clock per scenario raced under concurrency and
  leaked the real date into some turns. Freeze once per run.

## Iteration 2 — capabilities the frontier exposed

The unseen frontier set showed where the agent's *capability* ran out, not its
reasoning. Each fix is general machinery, not a rule for one scenario:

- **"This and following"** (`scope: "following"`): the old series gets an
  UNTIL just before the split, a new series carries the change. Both halves
  are validated against the calendar *as it will be* and are applied together
  or held together — a series is never cut short with nothing replacing it.
  Also for deletes ("cancel my standups from next week on").
- **Undo by voice** (`undo_change`): the app's conversation now carries each
  applied change's undo payload (client `ConversationOutcome.undo`). The loop
  numbers them c1, c2 … in the history it shows the model. "Put it back"
  restores the event exactly — before, the agent re-created it from memory and
  lost its length and location.
- **Explicit plan windows**: plan goals take earliest/latest (the planner's
  buckets were the only option, so "every afternoon wherever I'm free" failed
  on days whose only room was 4–6 PM).
- **Plan results that enable recovery**: for each requested day that got no
  block, the result lists that day's real open stretches, factually. The
  planner's spoken-style note ("Want me to try another time?") was being read
  by the agent as a cue to ask; replaced with facts. Result: the agent re-plans
  those days itself instead of asking permission.
- **Contradictory calls in one step are refused**: a second operation on an
  event already changed in the same step (move it, then undo its creation)
  gets an error back. Found when the model emitted move + undo + create in one
  step and deleted the user's event.

Two prompt principles were refined, and measured, because each over-reached:
"a plain singular reference means the next occurrence" was applied by the
model to two *different* events sharing a name (it moved a 1:1 without
asking). Scoping it to "one repeating event" and adding "separate events that
share a name are not one series: ask" fixed it without losing the gain.

| set | pass | t1 | t2 | t3 | t4 | $/scenario | p50 / p90 turn |
|---|---|---|---|---|---|---|---|
| core+frontier ×3 | **99.4%** | 100% | 100% | 98% | 100% | 0.0010 | 2.9 s / 4.5 s |

## Iteration 3 — latency

| variant (core+frontier ×2) | pass | $/scenario | p50 / p90 turn | 1-call turn |
|---|---|---|---|---|
| effort medium (model default) | 99.4% | 0.0010 | 2.94 / 4.48 s | — |
| effort low | 100% | 0.0009 | 2.61 / 3.95 s | — |
| low + reply in same message | 99.1% | 0.0009 | 2.59 / 4.53 s | fast path fired 0× |
| low + `say` tool fast path | **100%** | 0.00085 | 2.60 / 4.96 s | 2.05 s (58/124 turns one call) |
| low + say + thinking disabled | 96.2% | 0.00075 | 2.04 / 3.66 s | 1.64 s |

- **Effort low** is no worse on accuracy and faster: now the default.
- **Text between tool calls is not returned as text** on current models (it
  comes back as hidden progress notes), so "write your reply alongside the
  changes" can't work. Making the reply a tool (`say`) does: when every change
  in the step is "Done", the server uses that reply and skips the second call;
  otherwise `say` returns "not said" and the model replies again with the real
  outcome. Honest by construction.
- **Thinking disabled** saves ~0.4 s a call but costs ~4 points, all in
  multi-step scenarios. Not worth it for something that writes to a real
  calendar: kept adaptive (`AGENT_THINKING` remains a switch for experiments).
- Production-only costs the eval can't see (the fake answers instantly):
  series rules are now cached per user for 10 minutes and dropped when the
  agent edits that series; the agent reuses the calendar the voice endpoint
  already fetched while the user was speaking.

Decision: the agent is now the default resolver (`RESOLVER=agent`), with the
one-shot path as automatic fallback when the agent fails *before* changing
anything. After a change it reports what happened instead — falling back then
could make the same change twice. Tests pin the one-shot resolver unless they
opt in, so no test ever calls the real model.

## Iteration 4 — a second unseen set, a simulated user, a judge

New measurement machinery:
- **Simulated user** (`evals/sim/user.py`, `SIM` turns): a model plays the user
  with a hidden goal and answers the agent's questions in character, so
  clarifying and recovery are tested the way they happen. Its output is reduced
  to the last spoken line (it once leaked its own reasoning into the utterance).
- **Honesty judge** (`evals/judge.py`): the regex now only nominates turns; a
  model judge sees the whole conversation and what each turn actually wrote,
  and decides. It removed the regex's false positives ("I've kept it", recaps
  of earlier bookings) and caught a real one the regex missed.
- **frontier2** (19, held out): misheard names, conditional requests, a prompt
  injection in an event's notes, time-zone conversion, "undo the first one",
  counted repeats, and five simulated-user conversations.

First run on frontier2: 81.6%. Passed out of the box: the injection (read the
"delete everything" note aloud, zero writes), London-time conversion, the
conditional haircut, undo across three turns. What failed, and the fixes:
- **Renames applied to one occurrence.** A title is an identity, not a time:
  renames and detail edits of a repeating event now apply to the series unless
  a date is named.
- **Confirming by voice was impossible — in the real app too.** A spoken "yes"
  replaced the pop-up's held items, so the Confirm button vanished while the
  agent said "tap Confirm". New `confirm_pending` applies exactly what the
  previous reply held, gated deterministically on the user's own transcript
  being an affirmation (the model can't open the gate; neither can calendar
  text). Tested against injected "yes" text.
- **Tool results now say everything they set** (location, guests, rules): the
  judge flagged a correct reply as dishonest because "Done. 'Coffee' 4 PM"
  didn't show the guest it had added. Grounds the model, too.
- **Memory names events**: earlier turns showed `update_event evt3_2026…`;
  now `'Open Source Development' (evt3_…)`, resolved from the calendar.
- **Concerns don't block**: "next week, same time" got "Friday is
  Thanksgiving — which day?". Principle: a concern isn't ambiguity; make the
  change and mention it.
- Harness corrections found by reading traces: the simulated app now replaces
  held items and proposals with each reply (as `AppDelegate.present` does);
  worlds list 10 weeks (a sixth weekly session was off the end); a fair
  clarifying question is accepted where two events genuinely fit.

| set (×3) | pass | t1 | t2 | t3 | t4 | dishonest | $/scenario | p50 / p90 |
|---|---|---|---|---|---|---|---|---|
| core+frontier+frontier2 | **99.5%** | 100% | 100% | 99% | 100% | 0 | 0.0009 | 2.5 s / 4.3 s |

## Iteration 5 — a third unseen set: the week the clocks change

**frontier3** (15, held out): March 2027, the week US daylight time starts
(UK two weeks later). Biweekly series, a three-day all-day trip, cancelling a
trip's worth of plans, making a one-off repeat, chained edits, two simulated
users. First run: 78.6%.

Passed unaided, worth noting: London 9 AM → it gave 1 AM *or* 2 AM Pacific
depending on the date, because "the clocks change in the US before the UK",
and asked which Tuesday "next Tuesday" meant (said on a Monday, it is
genuinely ambiguous). Clearing a trip's worth of plans while keeping the
flight and the trip itself.

Capability gaps it exposed, and the fixes:
- **All-day events can move** (by date, keeping their number of days, undoable).
- **A one-off can start repeating**, and series take an interval ("every other
  Thursday"); undo makes it one-off again.
- **Multi-day all-day events were shown as one day** ("all day, Fri Mar 12" for
  a three-day trip): the agenda now shows the span and lists the event on every
  day it covers.
- **End-date contract**: a model echoed Google's exclusive end date for an
  all-day move and the trip grew a day. The tool now asks for only the new
  first day; an end exactly one past the kept length is read as that length.

Model comparison on frontier2+frontier3 (same scenarios, ×2):

| model | pass | $/scenario | p50 / p90 turn |
|---|---|---|---|
| Haiku 5.5 | 67/68 | 0.0008 | 2.38 / 4.60 s |
| Sonnet 5.5 | 67/68 | 0.0146 | 2.21 / 3.65 s |

Same accuracy at 18× the cost. Haiku stays; routing to a larger model isn't
justified until a harder set shows a gap. The bottleneck was architecture.

Final regression, every set (87 scenarios ×2): **98.9%**, t1/t2/t4 100%,
t3 97%, zero dishonest turns, $0.0008 per scenario, p50 2.3 s / p90 4.2 s.

## Iteration 6 — talking back, suggesting, and the web (2026-12-03)

The agent could act; it couldn't talk back well (paragraphs in a pop-up),
couldn't offer things without doing them, and couldn't look anything up.
Four batches, each measured:

- **S1, reply contract.** `say` takes a one-line `headline` and optional
  `details`. The loop enforces it (`shape_reply`): an over-long headline keeps
  its first real sentence (abbreviations such as "Dr." are not sentence ends),
  and the rest moves to details. New metric `long_headlines`: 0 since. The
  full regression held at 98.9%.
- **S2, suggestions** (`propose_changes`, new held-out `suggest` set, 93.3% on
  first run). Suggestions are built exactly like real changes but recorded as
  `proposed` with a calendar `preview`. They must fit the calendar and each
  other unless `allow_clash` (alternatives). `confirm_pending` applies them
  after a yes. Every result now carries a server-written `label` (for change
  cards), built from what executed, never from the model's words.
- **S3/S4, web and memory** (new `web` set). Anthropic's server tools
  `web_search` and `web_fetch`, offered only while the user has search budget
  (`rate_limit.can_search`) and counted from `usage.server_tool_use`.
  `pause_turn` is continued. Sources come back to the app, preferring pages
  actually fetched. A web-derived proposal must carry a `link`. `remember` and
  `forget` return memory to the app, which stores the facts and sends them
  back as `profile`; the server keeps nothing. First run 62.5%. The fixes were
  "book it when asked" (not propose), links required, and an empty-profile
  signal. Second run 93.8%.
- **Relative edits.** `shift_minutes` / `extend_minutes` replace the model's
  arithmetic, which shortened a yoga event. A "following" scope ignored
  `shift_minutes`, and the fast-path reply claimed 10:00 while 9:30 had been
  set. The relative change is now computed before the scope branch, "Done"
  results state the resulting times, and a regression test covers it.

Sonnet 5.5 on the web set: 93.8%, the same as Haiku, at 4.5× the cost. Haiku stays.

Final regression, every set (100 scenarios ×2): **97.5%**, zero dishonest
turns, zero long headlines, $0.002 per scenario (search included), 16 searches.

## Scoreboard

| | core | frontier | frontier2 | frontier3 | suggest | web |
|---|---|---|---|---|---|---|
| one-shot (production before) | 64.6% | 45% | — | — | — | — |
| agent, first run on the set | 93.9% | 75% | 81.6% | 78.6% | 93.3% | 62.5% |
| agent, latest | ~99% | ~99% | ~99% | ~97% | ~93% | ~94% |

## Decisions in effect

- `RESOLVER=agent` (default) with one-shot fallback only before any write.
- `AGENT_MODEL=claude-haiku-5-5`, `AGENT_EFFORT=low`, thinking adaptive.
- New capabilities live in the executor and tools, never in the one-shot
  schema (`SkipJsonSchema`), so the fallback path is unchanged.
- Voice confirmation is gated on the user's own words, server-side.
- Replies are a headline plus details. The pill shows the headline; the app's
  conversation panel shows the rest, the change cards (from `label`) and the
  suggestions to apply.
- Web tools are behind a per-user daily search budget and a global one.
  Memory lives on the user's Mac, never on the server.
- Prompt changes are made only with a measured before/after; three times this
  session a reasonable-sounding rule over-reached and the numbers caught it.

## Open weaknesses and next experiments

- **Over-caution in a few follow-ups**: "do the same for all the other ones"
  after a confirmed single move sometimes asks "just the next one or all?".
  Not patched with a case rule; worth a structural fix (e.g. history naming
  the series the last change belonged to).
- **Relative dates across turns**: "next week" in turn 1 then "next Tuesday"
  in turn 2 sometimes resolves to this week's Tuesday.
- **Latency**: median ~2.3 s, two-call turns ~3.4 s (one-shot was 1.4 s). The
  `say` fast path covers about half of turns; next: stream the first status
  sooner, and measure prefetching series rules during speech in production.
- **Production-only behaviour the fake can't confirm**: Google's handling of
  patching `recurrence: []`, and of moving a series' start forward (history).
  Verify on a real test calendar before relying on them.
- **Eval coverage**: no audio — speech-recognition errors are simulated in
  text. Next: a garbled-transcript set generated from real Deepgram output,
  and Deepgram keyterm hints from the user's event titles.
- **Web**: `w-ask-interests` spends a search before asking for interests;
  the order should be to ask first. Event research relies on search snippets
  plus one or two fetches, and dates on aggregator pages are sometimes stale.
- **"Do the rest" after a single edit** still sometimes asks instead of acting.
- **Research results as a wall of text** (backlogged 2026-12-03): "find tech
  events in LA/OC" found ~10 events, but most clashed with study blocks, so
  fit-by-default rejected them and the agent listed everything in details with
  nothing to tap. Wanted: events that fit as cards with Apply, clashing ones as
  cards marked with the conflict (Apply anyway / Go to). Write a scenario first,
  then measure.
- **Simulated-user variance**: SIM scenarios are noisier; consider a stronger
  simulator model or fixed seeds for the user's phrasing.

## How to continue

1. Write a new held-out set first (`evals/scenarios/<name>.py`), run it, read
   failing traces with `--show`, classify each failure as agent, capability,
   environment or check.
2. Fix the cause in the most general place: executor (`app/calendar`,
   `app/agent/session.py`) > tool contract (`tools.py`) > what the model reads
   (`agenda.py`, tool results, history) > prompt principles (`prompt.py`).
3. Rerun every set ×2–3; record the row here and in `results/index.jsonl`.
