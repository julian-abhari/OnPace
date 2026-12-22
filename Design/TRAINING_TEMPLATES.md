# Next Mile — Training Templates and Rules

Original templates built from widely accepted endurance-training principles (mostly easy running with a minority of hard work, progressive overload with planned recovery, a protected long run, specific work near the race, and a taper). They do **not** copy any commercial app's plans. All numbers are conservative starting defaults, stored as tunable constants, and the app presents them as general guidance — **not medical advice**. Consider having a qualified running coach review the constants before wider use.

All distances below are in kilometers (internal units); the UI converts.

---

## 1. Principles
1. **Easy is easy.** Roughly 75–85% of weekly running at conversational effort.
2. **Progress gradually.** Weekly volume rises ≤ 10% over the previous non-recovery week; every 3rd or 4th week is a step-back.
3. **One new stressor at a time** (volume *or* intensity).
4. **Protect the long run**, the key endurance session.
5. **Specific work arrives late.** Goal-pace work grows in the final third of the build.
6. **Taper by cutting volume, not intensity.**
7. **Consistency beats heroics.** Missed runs are skipped, never made up by stacking.
8. **Effort first, pace second.** Easy runs are guided by talk test/RPE; paces are ranges, used mainly on quality sessions.

---

## 2. Inputs (`PlanParameters`)
- `goals` (primary + secondary), `raceDistance`, `raceDate`, `targetTime/Pace`
- `baselineWeeklyKm` (last 4 weeks' average from Health, or user input; if she has been running less lately, use the **recent** average, not her peak)
- `daysPerWeek` (2–5 in v1; see ORCHESTRATION decision 2), `longRunWeekday`, `blockedWeekdays`
- `experience`: `new | returning | regular | experienced`
- `easyPaceSecPerKm`, optional reference effort (distance + time within 8 weeks), optional `maxHR`
- `startDate`, `weeksAvailable = weeks(startDate → raceDate)`
- Flags: `weightGoalActive` (→ weight-friendly modifiers), `returningAfterGapDays` (run history shows a gap > 14 days; feasibility only). `gapDays` is the measured days since the last run (0 = unknown).

Defaults for the owners: `experience = returning`, `daysPerWeek = 4` (starting at 3 if the last 4 weeks averaged ≤ 3), easy pace ≈ 391 s/km (10:30/mi).

---

## 3. Pace zones (`PaceZones`)
All zones derive from **threshold pace T** (roughly the pace sustainable for about an hour).

**Estimating T (best source wins):**
| Source | T estimate |
|---|---|
| Recent 10K time | `pace10K × 1.02` |
| Recent 5K time | `pace5K × 1.06` |
| Recent half-marathon time | `paceHalf × 0.96` |
| Best "equivalent effort" runs (tempos/time trials) from Health | median of last 3, adjusted per source |
| Fallback: easy pace only | `easyPace / 1.18` (low confidence; prompt for a time trial or race result) |

**Zone table** (multipliers of T in sec/km; larger = slower):
| Zone | Use | Range |
|---|---|---|
| Easy / long | base, recovery, long runs | T × 1.15 – 1.30 (shown as "no faster than…", effort-led) |
| Marathon pace | long-run segments (marathon plans) | T × 1.08 – 1.12 |
| Half-marathon pace | long-run segments, race-specific | T × 1.03 – 1.06 |
| Tempo / threshold | tempo runs | T × 0.99 – 1.03 |
| Interval (≈ 5K effort) | 3–5 min repeats | T × 0.94 – 0.97 |
| Repetition / strides | 20 s – 2 min fast, full recovery | T × 0.88 – 0.93 |

Use ranges, not exact paces. Display confidence ("estimated") when T comes from the fallback. Recompute T when new equivalent-effort data arrives (never mid-week unless she accepts a proposal).

---

## 4. Goal pace feasibility (`FeasibilityChecker`)

**Projection (Riegel):** `T2 = T1 × (D2 / D1)^1.06`.
1. Choose the best recent effort (distance D1, time T1) within the last 8 weeks (a race, time trial, or a hard continuous effort ≥ 3 km). If none, use T-derived estimates with low confidence.
2. Predict time at the goal distance, `Tpred`. If `D2 / D1 > 4`, mark the prediction low-confidence (e.g., 5K → half).
3. Allowed gain from training: `gain = min(0.004 × weeksAvailable, 0.06)` (0.4% per week, max 6%); halve it for `experience = regular/experienced`; add +1% if returning after a gap (fitness is temporarily below her baseline).
4. `r = Tpred / (Ttarget × (1 + gain))` — `r ≤ 1` realistic; `1 < r ≤ 1.05` **ambitious**; `r > 1.05` **unlikely for the timeline**.
5. Suggested target: `Tpred / (1 + gain)` rounded to the nearest 5 s/mi; show the user "Use suggested" or "Keep my goal."

Always display the check as guidance, not a verdict. Re-run monthly and after hard efforts.

---

## 5. Week anatomy

| Days/wk | Layout (volume share) |
|---|---|
| 2 | Quality-lite run 40% · Long 60% |
| 3 | Easy 28% · Quality 27% · Long 45% |
| 4 | Easy 22% · Quality 22–25% · Easy/recovery 17–20% · Long 36–40% |
| 5 | Easy 18% · Quality 20% · Easy 16% · Easy/recovery 12% · Long 34% |
| 6 | as 5 plus one more easy/recovery day |

- Long run on her chosen weekday; quality session ≥ 2 days away from the long run; no two hard days adjacent.
- Weeks with a race-pace long run count the long run as a hard day.
- Strides (4–6 × 20 s relaxed fast) can be added after one easy run per week from the base phase onward (they count as easy).

---

## 6. Race plans (parameters)

| Race | Typical length | Min weeks (else compress & warn) | Peak long run | Taper |
|---|---|---|---|---|
| 5K | 8–10 wk | 6 | 10–12 km | 7–10 days |
| 10K | 10–12 wk | 8 | 14–16 km | 7–10 days |
| **Half** | **12–14 wk** | 10 | **16–19 km** (cap 22 km / 2h30) | 10–14 days |
| Marathon | 16–18 wk | 14 | 30–32 km (cap 3h30) | 14–21 days |

- If `weeksAvailable` > template length → prepend a **maintain/base** block (4-week repeating cycle, §7) so the race-specific plan ends on the race date.
- If less than the minimum → compress (shorten base), show a warning, and suggest a more modest goal.
- Peak weekly volume ≈ `min(1.9 × baselineWeeklyKm, cap)` where caps by days/week: 3 days 35 km (half) / 4 days 45 km / 5 days 55 km / 6 days 65 km (half); scale for other distances (5K ≈ 70%, 10K ≈ 85%, marathon ≈ 130%).

### Phase pattern (half, 14 weeks)
- Weeks 1–3 **base** · Week 4 **recovery** · Weeks 5–7 **build** · Week 8 **recovery** · Weeks 9–11 **peak** (race-specific) · Weeks 12–13 **taper** · Week 14 **race week**.
- 5K/10K/marathon scale the same pattern (5K: 2 base + 1 recovery + 3 build + 1 recovery + 2 peak + 1 taper + race; marathon: extend base/build by 2–4 weeks and taper 3 weeks).

### Quality sessions by phase (half/10K)
| Phase | Quality menu |
|---|---|
| Base | strides; relaxed fartlek (6–8 × 1 min on/1 min off by feel); easy hill strides |
| Build | tempo 2 × 8 → 2 × 10 → 3 × 8 min @ tempo with 2 min jog; hills 6–8 × 60–90 s; intervals 5 × 3 min @ interval w/ 2 min jog |
| Peak | continuous tempo 20–25 min; intervals 5 × 1 km @ interval, 2 min jog; long run with 3–6 km at half-marathon pace |
| Taper | one short quality (e.g., 2 × 8 min tempo or 4 × 3 min), cut volume 15%/35%/race week |
| Recovery weeks | strides only, no hard session, or one easy fartlek |

---

## 7. Goal-based templates (no race)

| Goal | Structure |
|---|---|
| **Maintain** | Repeating 4-week cycle: 3 weeks at baseline volume (one quality session/week: tempo, fartlek, or hills, rotating), then 1 week at ~80%. Long run held, not grown. |
| **Get faster** | 8-week blocks: wk 1–2 strides + fartlek; wk 3–5 tempo + hills; wk 6–8 intervals + tempo; recovery week every 4th; volume flat to +5%/wk. Re-test with a time trial at the end of each block. |
| **Go farther** | Long run +1 km/week (cutback every 4th week), volume +≤ 8%/wk, quality limited to one easy tempo or fartlek; target = a new longest distance she picks (e.g., 15 km); finish with a "test day." |
| **Returning runner** (gap > 14 days or recent drop in frequency) | 3 weeks of ramp at 70% → 80% → 90% of recent weekly volume, no quality until week 3 (strides only), then standard template. |
| **Build consistency** | Fixed minimum plan: 3 short runs/week (20–40 min), same days; adding a 4th day only after 4 consecutive completed weeks. |

### Secondary-goal modifiers (applied on top of the primary template)
- **Weight loss active:** keep easy-volume progression (increase frequency before intensity), cap added quality at one session, keep hard days spaced, apply the weight-rate guardrails (§8 G7–G8). During peak/taper weeks the weight-loss pace goal may be paused, and the coach says so.
- **Pace goal (secondary):** insert one goal-pace-relevant session in build/peak.
- **Consistency goal:** minimum-run floor per week; shorter runs are acceptable substitutes.

---

## 8. Guardrails (`PlanValidator` rules)

Constants live in one `TrainingConstants` file; each rule returns a typed violation for testing.

| # | Rule | Default |
|---|---|---|
| G1 | Weekly volume increase vs. previous non-recovery week | ≤ +10%; if prior week < 25 km allow up to +3 km |
| G2 | Recovery week frequency | ≥ 1 per 4 weeks at 70–80% volume (except taper) |
| G3 | Long-run share of weekly volume | ≤ 40% (≤ 4 run days), ≤ 35% (≥ 5 run days); ≥ 25% for ≥ 3 run days |
| G3b | Long-run caps | 5K 12 km · 10K 16 km · half 22 km (≤ 2h30) · marathon 32 km (≤ 3h30); growth ≤ +2 km vs. last non-recovery long run |
| G4 | Hard sessions per week | ≤ 2 (≥ 4 run days), ≤ 1 (≤ 3 run days); none on adjacent days; race-pace long run counts as hard |
| G5 | Rest | ≥ 2 non-run days/week; ≤ 3 consecutive run days |
| G6 | Taper | no volume increases within taper weeks; intensity may remain |
| G7 | Weight-loss rate | default ≤ 0.5% bodyweight/week; hard cap 1%; reject goals implying more or target BMI < 18.5 (when height known); app never states calorie targets |
| G8 | Fuel flag | ≥ 5 logged days in last 7 and avg deficit > 500 kcal/day, or intake below estimated basal on ≥ 3 logged days → only maintain/reduce proposals |
| G9 | Single stressor | cannot raise volume and intensity in the same week |
| G10 | Per-run edit | distance change ≤ ±20% unless the type changes |
| G11 | Hard-minute caps (per session) | tempo ≤ 25 min at T; intervals ≤ 20 min total fast; hills ≤ 12 reps; total session duration ≤ 120 min unless long run |
| G12 | No operations on past dates or completed workouts | |
| G13 | Race week | no new stressors; shortest runs, keep strides |

Validator output: `valid | violations([Violation])`. For plan **generation**, violations are bugs (template tests must produce zero). For **adjustments**, violating operations are dropped or the proposal is rejected (see `LLM_CONTRACT.md` §7).

---

## 9. Workout library (maps to `WorkoutSpec`)

| Type | Template | Targets |
|---|---|---|
| Easy | continuous distance goal | effort: conversational; optional HR zone 2 |
| Long | continuous distance goal; optional final 15–25% at half/marathon pace in peak | effort; pace range on segments only |
| Recovery | short easy (20–35 min) | effort only |
| Strides | easy run + 4–6 × (20 s fast, 60–90 s walk/jog) | strides: effort "fast but relaxed" (pace range optional) |
| Tempo | 10–15 min easy WU · tempo blocks (e.g., 2 × 10 min) w/ 2 min jog · 10 min CD | T × 0.99–1.03 |
| Intervals | 10–15 min WU · 5 × 3 min or 5–6 × 1 km (≈ 5K effort) w/ 2 min jog · 10 min CD | T × 0.94–0.97 |
| Hills | 15 min WU · 6–8 × 60–90 s uphill hard, jog down · 10 min CD | effort |
| Progression | easy thirds: 1st easy, 2nd steady, 3rd moderate | effort + optional pace ranges |
| Race | race-day card with warm-up, race distance, pace plan | target pace range for first/last halves |

Time-based steps are preferred for intervals on watch workouts when distance accuracy is uncertain (GPS/treadmill); distance-based for track-style reps if she opts in.

---

## 10. Missed runs, pauses, and return ramps

### Missed runs
- **1st miss:** plan continues unchanged. Offer **Move** (only within the same week, ≤ 2 days later, must satisfy G4/G5), **Let it go**, or a reason. Quality/long runs that are skipped are not rescheduled onto easy-day slots; the plan stays as written.
- **2nd consecutive miss:** the coach (or rules) proposes one of:
  - shorten the next run ~20% and convert the next hard session to easy; or
  - insert a **step-back week** (volume ×0.75) and slide the remaining weeks by one (race-date plans compress base instead of moving the race; warn if the compression is unsafe).
- **Never** double workouts or "make up" mileage.

### Gaps (days since last run) → return ramp
| Gap | Action |
|---|---|
| ≤ 3 days | continue |
| 4–7 days | next week at ~80% volume, quality as planned only if feeling good |
| 8–14 days | week 1 back at ~60%, no intensity; week 2 ~80%; then resume |
| > 14 days | rebuild at ~50% for week 1, then the returning-runner ramp; re-run feasibility; race goals may be re-targeted |
- **A ramp applies ONLY to a measured gap** (run history shows N days since the last run, N > 3). `experience = returning`, or an unknown/empty history, never adds a ramp (owner decision Dec 22 2026). When a ramp applies, the plan preview says so ("It has been N days since your last run, so the first weeks ease you back in…").
- **Illness/injury:** plan pauses (no push messages); on return use the ramp above. Pain → "rest and see a clinician," no intensity proposals.

---

## 11. Worked example — 14-week half marathon (4 days/week)

Assumptions: baseline 20 km/week (recent 3 runs/week averaging ~ 6.7 km), long run Sunday, goal race Week 14 Sunday. Values in km.

| Wk | Phase | Volume | Long | Quality | Notes |
|---|---|---|---|---|---|
| 1 | base | 20 | 6 | strides after easy #1 | ramp to 4 days |
| 2 | base | 22 | 7 | fartlek 6 × 1 min | |
| 3 | base | 24 | 8 | fartlek 8 × 1 min | |
| 4 | recovery | 19 | 6 | strides only | −20% |
| 5 | build | 26 | 9 | tempo 2 × 8 min | vs wk 3: +8% |
| 6 | build | 28 | 10 | hills 6 × 60 s | |
| 7 | build | 30 | 11 | tempo 2 × 10 min | |
| 8 | recovery | 23 | 8 | strides only | −23% |
| 9 | peak | 32 | 12 | intervals 5 × 3 min | vs wk 7: +6.7% |
| 10 | peak | 35 | 13 | tempo 3 × 8 min | long finishes 3 km @ half pace |
| 11 | peak | 38 | 15 | intervals 5 × 1 km | long w/ 5 km @ half pace |
| 12 | taper | 32 | 11 | tempo 2 × 8 min | ~−15% |
| 13 | taper | 24 | 8 | 4 × 3 min | ~−35% |
| 14 | race | ~12 + race | — | strides, 2 short easy runs | race 21.1 km |

Week 11 (38 km) anatomy (4 days): easy 8 km · quality 8.5 km (incl. WU/CD) · easy/recovery 6.5 km · long 15 km (39.5% share, within G3).
All volume steps satisfy G1; long-run growth ≤ +2 km (G3b); hard days = quality + (race-pace long run in wks 10–11) = 2 per week, non-adjacent (G4).

**Weight-friendly modifier** for this plan: keep the same volumes (no extra intensity), schedule an optional 5th short easy run only after weeks 1–3 are completed, and hold the weight-loss rate at ≤ 0.5%/week, pausing deficit focus in weeks 10–14.

---

## 12. Template implementation notes
- Generator is pure and deterministic: same inputs → same plan; random seed only for tie-breaking variations (default none).
- Each template emits `PlanWeek`s with `phase`, `targetDistanceMeters`, and `PlannedWorkout`s with `WorkoutSpec`s.
- Every generated plan passes `PlanValidator` in unit tests across a grid of inputs (days/week × experience × baseline × weeks available × race distance). Zero violations allowed.
- Rationale strings are templated, e.g., "Easy running builds your aerobic base so tempo and interval weeks feel manageable."
- Template version stored on the plan (`templateID`, e.g., `half.4day.returning.v1`) so changes can be tracked.
