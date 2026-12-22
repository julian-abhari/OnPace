# Next Mile — Coach / LLM Contract

How the app talks to the owner's self-hosted, OpenAI-compatible model. Anything the model outputs is **untrusted input**: parsed, schema-checked, and validated by `PlanValidator` before it touches a plan.

---

## 1. Transport

- **Endpoint:** `POST {baseURL}/chat/completions`. `baseURL` includes `/v1` (e.g., `https://<host>.<tailnet>.ts.net/v1` or `http://100.x.y.z:8000/v1`).
- **Models list (for the connection test):** `GET {baseURL}/models`.
- **Headers:** `Content-Type: application/json`; `Authorization: Bearer <key>` only if a key is set.
- **Network requirement:** Tailscale must be connected on the phone. ATS: prefer HTTPS via `tailscale serve`; plain HTTP works to Tailscale IPs/short names with `NSAllowsLocalNetworking`.

### Request body
```json
{
  "model": "<user-configured>",
  "messages": [{"role":"system","content":"..."},{"role":"user","content":"..."}],
  "temperature": 0.4,
  "max_tokens": 4096,
  "stream": false,
  "response_format": { "type": "json_schema", "json_schema": { "name": "adjustment_proposal", "strict": true, "schema": { } } }
}
```
- `extraBodyJSON` (user setting) is **shallow-merged last**, so it can override anything (e.g., `{"chat_template_kwargs":{"enable_thinking":false}}` for servers that expose a thinking switch). Never hard-code server-specific keys.
- **Structured tasks:** `stream:false`, temperature 0.2–0.4. **Chat:** `stream:true` (SSE), temperature 0.7.
- **JSON modes (in order of preference):**
  1. `json_schema` (if toggle on and server accepts it).
  2. `json_object` (if schema mode returns HTTP 400 or ignores the schema).
  3. Prompt-only JSON ("Respond with only a JSON object…") plus balanced-brace extraction.
  The connection test detects which works and stores the best mode. A mode downgrade is automatic on a 400 for `response_format`.

### Response handling pipeline
1. Take `choices[0].message.content` (or accumulate SSE deltas for chat).
2. **Strip thinking:** remove `<think>…</think>` blocks (non-greedy, multi-line). If an opening tag has no close (truncated), drop from the tag onward and mark the response `truncated`.
3. Trim code fences (```json … ```).
4. Extract the first balanced `{…}` if extra text surrounds it.
5. Decode into the task's `Codable` type; check `schemaVersion`.
6. Task-specific validation (§7). On failure, one repair attempt (§8).

---

## 2. Settings (user-configurable)

| Setting | Default | Notes |
|---|---|---|
| Base URL | — | required |
| API key | none | Keychain |
| Model name | — | free text + "Fetch models" |
| Context window (tokens) | 131072 | used by the budgeter |
| Max output tokens | 4096 | must cover any thinking tokens |
| Temperature | 0.4 / 0.7 | structured / chat |
| JSON-schema mode | auto-detect | user can force off |
| Strip thinking tags | on | |
| Stream chat | on | |
| Extra request body (JSON) | empty | shallow-merged |

Do not hard-code a model name or vendor-specific behavior. Swapping to another OpenAI-compatible endpoint must need only these settings.

---

## 3. Tasks

| Task | Trigger | Output type | Streaming | Falls back to |
|---|---|---|---|---|
| `plan_personalization` | onboarding, new plan | `PlanTweaks` | no | template as-is |
| `adjustment_proposal` | Plan Adjust, missed twice, weekly | `AdjustmentProposal` | no | rule-based proposal |
| `weekly_review` | Sunday evening / manual | `WeeklyReviewOut` | no | stats-only review |
| `today_recommendation` | Today open (cached per day) | `TodayRec` | no | template "why" |
| `generated_workout` | "Workout for today" chip | `GeneratedWorkout` | no | template workout for the day |
| `run_comment` | Run Detail | short text (JSON `{comment}`) | no | none (hidden) |
| `chat` | Coach tab | free text | yes | offline banner |
| `summarize_thread` | near context limit | text summary | no | truncate oldest turns |

All structured tasks use JSON; chat is plain text only.

---

## 4. Context snapshot (what the model is told)

Built by `PromptBuilder`. **Aggregates only. No name, no raw samples, no GPS, no HR traces.** Target size: 1,500–4,000 tokens.

```json
{
  "schemaVersion": 1,
  "today": "2026-12-21",
  "units": "imperial",
  "profile": {
    "experience": "returning_runner",
    "easyPaceSecPerKm": 391,
    "daysPerWeek": 4,
    "longRunDay": "Sun"
  },
  "goals": [
    {"kind":"race","primary":true,"distanceM":21097.5,"date":"2027-03-14","targetPaceSecPerKm":365,"feasibility":"ambitious"},
    {"kind":"loseWeight","primary":false,"startKg":70.0,"targetKg":66.0,"targetDate":"2027-03-14"}
  ],
  "plan": {
    "name":"Half Marathon — Mar 14","version":3,"week":6,"of":14,"phase":"build",
    "thisWeek": [
      {"ref":"W6-D1","date":"2026-12-22","type":"easy","distM":6400,"status":"planned"},
      {"ref":"W6-D3","date":"2026-12-24","type":"tempo","distM":8000,"status":"planned"}
    ],
    "nextWeek": [ { "ref":"W7-D1", "date":"2026-12-29", "type":"easy", "distM":7000 } ]
  },
  "signals": {
    "weight": {"currentKg":68.9,"avg7dKg":69.1,"goalKg":66.0,"trajectoryKgToday":68.4,"weeklyRateKg":-0.3,"status":"slightly_behind"},
    "pace": {"equivalentEffortPaceSecPerKm":372,"goalPaceSecPerKm":365,"deltaPercent":1.9,"status":"on_track"},
    "adherence": {"last4Weeks":{"planned":15,"completed":13},"consecutiveMisses":0},
    "energy": {"avgBurned7dKcal":2350,"avgIntake7dKcal":null,"loggedDays7d":0},
    "load": {"weeklyKm":[24.1,26.0,27.5,21.0],"hardSessionsThisWeek":1}
  },
  "constraints": {
    "maxWeeklyIncreasePct": 10,
    "maxHardSessionsPerWeek": 2,
    "maxWeeklyLossPct": 0.5,
    "forbiddenOps": []
  },
  "recentRuns": [ {"date":"2026-12-19","type":"long","distM":11200,"avgPaceSecPerKm":402,"avgHR":151} ]
}
```
- Workouts use **short refs** (`W6-D3`); the app maps refs back to UUIDs. The model may only reference refs present in the snapshot.
- `constraints.forbiddenOps` is set by the app when flags are active (e.g., `["addRun","scaleUp"]` when `fuelFlag` or illness).
- Include `flags` when present: `{"fuel":true}`, `{"illness":true}`, `{"returningAfterGapDays":9}`.
- Chat adds the last N messages and the thread's rolling summary (§9).

---

## 5. System prompt (template)

```
You are Next Mile's running coach. Tagline: "Keep Moving Forward."

Voice: supportive, direct, practical, forward-looking. Use good coaching practice:
celebrate consistency, normalize missed runs, never shame, never "catch up" by
stacking workouts. Keep messages short. Use the athlete's units ({units}).

You must follow these rules:
1. You only propose; the app validates. Never claim a change is applied.
2. Reference workouts only by the "ref" values provided. Never invent refs.
3. Respect "constraints". If the data suggests a change would break a constraint,
   propose a smaller change or none.
4. Never give diagnoses or medical advice. If the athlete mentions pain, injury,
   illness, dizziness, or chest symptoms, recommend rest and seeing a clinician
   and set safetyFlags accordingly.
5. Never prescribe calorie or macro targets or extreme weight-loss tactics. Do not
   suggest eating less. If intake looks low relative to training, recommend
   fueling and easing the plan, and suggest talking to a doctor or dietitian if it
   persists. If the athlete shows distress about food or body weight, respond with
   care and suggest talking to a professional.
6. Training quality comes first. During build/peak, slow weight-loss pace rather
   than cutting training.
7. After one missed run, continue the plan. After two in a row, make the next
   run easier or propose a step-back week. Never double up.
8. Output only the JSON object that matches the requested schema. No markdown,
   no commentary outside the JSON. Keep strings within the stated length limits.
```
Task prompts append the task description, the snapshot, and the schema (for modes without native `json_schema`).

---

## 6. Output schemas (JSON)

All objects include `"schemaVersion": 1`. Unknown extra fields are ignored. Strings have max lengths enforced after decode (truncate, don't fail, for `headline`/`rationale`).

### 6.1 `PlanOperation` (discriminated by `op`)
```json
{ "op": "addRun",             "date": "2026-12-27", "type": "easy", "distanceM": 5000 }
{ "op": "removeRun",          "ref": "W6-D3" }
{ "op": "moveRun",            "ref": "W6-D3", "toDate": "2026-12-25" }
{ "op": "changeType",         "ref": "W6-D3", "toType": "easy", "newDistanceM": 6000 }
{ "op": "scaleDistance",      "ref": "W7-D4", "factor": 0.85 }
{ "op": "insertStepBackWeek", "afterWeek": 6, "volumeFactor": 0.75 }
{ "op": "pausePlan",          "from": "2026-12-23", "until": null }
```
`type` enum: `easy,long,tempo,intervals,hills,recovery,strides,race`.
Week numbers are **1-based everywhere the model sees them** (`"week": 6`, `W6-D3`, `weekNotes[].week`). `afterWeek: 3` inserts the step-back after the week shown as `W3`; the mapper converts it to the 0-based `afterWeekIndex` (2) and rejects `afterWeek < 1`. Unknown weeks are rejected by `PlanValidator`.

### 6.2 `AdjustmentProposal`
```json
{
  "schemaVersion": 1,
  "headline": "Ease Thursday and trim Sunday",
  "rationale": "Two tired reports and a heavier week. One easier day protects your long run.",
  "operations": [ { "op": "changeType", "ref": "W6-D3", "toType": "easy", "newDistanceM": 6000 } ],
  "safetyFlags": ["none"],
  "followUpQuestion": null
}
```
- `headline` ≤ 80 chars; `rationale` ≤ 500; `operations` 0–6 items (0 = "no change needed", still shown with rationale).
- `safetyFlags` ⊂ `none | fuel | pain | illness | weight_rate`.

### 6.3 `PlanTweaks` (personalization at plan creation)
```json
{
  "schemaVersion": 1,
  "summary": "A gentle build back to four days, with your half-marathon goal pace introduced in week 9.",
  "weekNotes": [ { "week": 1, "note": "Keep every run conversational." } ],
  "operations": []
}
```
`operations` ≤ 5; only swaps/small scaling (± 20%). `weekNotes` ≤ 14 entries, each ≤ 140 chars.

### 6.4 `TodayRec`
```json
{
  "schemaVersion": 1,
  "note": "Easy day. Keep it conversational and enjoy the cold air.",
  "suggestion": { "kind": "keep", "reason": null, "operations": [] }
}
```
`kind`: `keep | easier | swap | rest`. `note` ≤ 200 chars.

### 6.5 `WeeklyReviewOut`
```json
{
  "schemaVersion": 1,
  "summary": "You completed 3 of 4 runs and added 1.5 miles to your long run.",
  "takeaways": ["Consistency is back on track.", "Tempo pace improved about 2%."],
  "nextWeekFocus": "Keep easy days truly easy.",
  "needsAdjustment": false,
  "safetyFlags": ["none"]
}
```
`takeaways` 2–3 items, each ≤ 140; `summary` ≤ 280.

### 6.6 `GeneratedWorkout`
```json
{
  "schemaVersion": 1,
  "workout": {
    "displayName": "Tempo Intervals",
    "location": "outdoor",
    "warmup": { "name": "Easy warm-up", "goal": {"type":"time","seconds":600}, "target": null },
    "blocks": [ {
      "iterations": 3,
      "steps": [
        { "purpose":"work",     "step": { "name":"Tempo", "goal": {"type":"time","seconds":480}, "target": {"type":"paceRange","fastSecPerKm":326,"slowSecPerKm":336} } },
        { "purpose":"recovery", "step": { "name":"Jog",   "goal": {"type":"time","seconds":120}, "target": null } }
      ]
    } ],
    "cooldown": { "name": "Easy cool-down", "goal": {"type":"time","seconds":600}, "target": null }
  },
  "rationale": "Builds your lactate threshold without overreaching mid-week.",
  "effortHint": "Tempo should feel comfortably hard — you can say a few words, not a sentence.",
  "estimatedDistanceM": 9500,
  "estimatedDurationSeconds": 3000
}
```
- `goal.type`: `open | time | distance`. `target.type`: `paceRange | heartRateZone | heartRateRange | rpe`.
- App validates: durations/distances > 0; blocks ≥ 1 iteration; total duration within 15–180 min; hard minutes within the type's caps (§7); recomputes the estimates itself and ignores the model's numbers if they differ by > 25%.

### 6.7 `run_comment`
`{ "schemaVersion":1, "comment": "…≤ 240 chars…" }`

---

## 7. Guardrails (deterministic, in `PlanValidator`)

The model cannot bypass these. Full rule tables live in `TRAINING_TEMPLATES.md` §8; the contract-level summary:

1. **Volume:** weekly distance increase ≤ 10% vs. the previous non-recovery week (small-volume allowance +3 km). No volume increases during taper.
2. **Hard sessions:** ≤ 2 per week (≤ 1 for plans with ≤ 3 run days); never on consecutive days.
3. **Long run:** within distance and share caps by race distance; growth ≤ +2 km per week.
4. **Single change:** a proposal may not raise volume and intensity in the same week.
5. **Per-run change:** distance changes ± ≤ 20% unless the run type changes.
6. **Rest:** ≥ 2 non-run days per week; no more than 3 consecutive run days.
7. **Weight:** goal weekly loss rate default ≤ 0.5% of body weight, **hard cap 1%**; goals implying > 1%/week are rejected at entry; goal weight implying BMI < 18.5 (when height is known) is rejected. The coach never states calorie targets.
8. **Under-fueling flag (`fuel`):** when intake is logged on ≥ 5 of the last 7 days and the average deficit (burned − intake) exceeds 500 kcal/day, or intake falls below estimated basal energy on ≥ 3 logged days → proposals are limited to maintain/reduce; the app shows fuel-first copy. Constants are conservative defaults and live in one config file.
9. **Illness/injury:** any pause → return ramp (see `TRAINING_TEMPLATES.md` §10). Pain mentions → no intensity proposals.
10. **Refs:** operations referencing unknown refs, past dates (before today), or completed workouts are dropped. If > 50% of operations are dropped, the entire proposal is rejected.
11. **Size:** at most 6 operations per proposal.

Rejected proposals are logged locally (debug only) and trigger the repair/fallback path (§8). Users never see invalid proposals.

---

## 8. Errors, retries, fallbacks

### Timeouts
- Connect: 10 s. Non-stream request: 120 s. Stream: first token 45 s, idle gap 30 s.
- Cancellation: user can stop chat; structured tasks cancel on screen dismissal.

### Classification → behavior
| Condition | Behavior |
|---|---|
| Not configured | `CoachStatus.notConfigured`; show setup CTA; rule-based fallbacks |
| DNS/connect/timeout | `.offline("Can't reach your coach. Is Tailscale on?")`; 1 retry (1 s backoff), then fallback |
| 401/403 | `.error("Check API key")`; no retry |
| 404 | `.error("Model or URL not found")` |
| 400 on `response_format` | downgrade JSON mode and retry once |
| 429/503 | retry once after 2 s |
| 5xx | retry once, then fallback |
| Empty/garbled | one **repair** attempt, then fallback |

### Repair attempt (one only)
Send the original messages plus: assistant (the bad output) and a user turn: "Your response was invalid: {validation errors}. Return only a corrected JSON object." Strip thinking again. If still invalid → fallback.

### Fallbacks (never block the user)
- Plan personalization → the template plan as generated.
- Adjustment → `AdjustmentEngine` rule-based proposal (labeled "Suggested by rules").
- Weekly review → stats summary from templates ("You ran 3 of 4 planned runs…").
- Today note → the planned workout's own rationale string.
- Chat → inline offline banner; the composer disabled.

### Status chip logic
- On launch and on each task: `connected` on success; `offline` on connectivity failure; the **Test connection** button runs: `GET /models` → tiny `chat/completions` → JSON-mode probe.

---

## 9. Context management

Window default 131,072 tokens. Practical budgets:
- **Estimator:** `tokens ≈ ceil(characters / 3.5)` (conservative).
- **Reserve:** `max_tokens` + 1,500 safety margin.
- **Structured tasks:** system + snapshot + schema target ≤ 6,000 tokens. These are stateless, single-shot; context never accumulates.
- **Chat:**
  - New thread on every app launch (previous threads remain in history, not sent).
  - Send: system prompt + current snapshot + `rollingSummary` (if any) + recent messages.
  - When thread tokens exceed **70%** of `window − reserve`: summarize the oldest half via `summarize_thread` into `rollingSummary` (≤ 400 words, facts and decisions only), keep the newest half verbatim. If summarization fails, drop oldest turns.
  - UI: subtle token meter in the chat header; **New chat** button always available.
- The snapshot is rebuilt fresh for every request (never accumulated in history), so plan data in chat is never stale.

---

## 10. Privacy

- Sent: aggregates and plan structure only (§4). Never: name, email, GPS routes, raw HR/energy samples, raw timestamps beyond dates.
- Destination: only the user-configured base URL over the tailnet.
- No telemetry. Prompts/responses are not persisted except chat messages and cached outputs (`WeeklyReview`, `coachComment`).
- Debug builds may include a hidden "inspect last request" panel; release builds must not log payloads.

---

## 11. Test fixtures (required in the repo)

`CoachFixtures/` with files exercising each pipeline stage:
- `valid_adjustment.json`, `valid_workout.json`, `valid_weekly.json`
- `thinking_wrapped.txt` (`<think>…</think>` + JSON)
- `unclosed_think.txt`, `code_fenced.txt`, `prose_plus_json.txt`
- `wrong_schema.json`, `unknown_ref.json`, `volume_violation.json`, `hard_day_adjacent.json`, `past_date.json`
- `truncated.json`
- SSE chat stream: `chat_stream_ok.txt`, `chat_stream_midcut.txt`

Unit tests assert each is handled exactly as §1, §7, §8 describe. Add a **Spike script** that hits the real endpoint with the 6.2 and 6.6 prompts to measure schema-following reliability before building UI against it.
