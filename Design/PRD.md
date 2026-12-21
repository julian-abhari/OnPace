# Next Mile — Product Requirements

**Tagline:** Keep Moving Forward
**Platform:** iOS 17+ (SwiftUI, SwiftData). No custom watchOS app. Workouts run in Apple's native Workout app via WorkoutKit.
**Audience:** Two users, personal use. Free, no accounts, no backend other than the owner's self-hosted LLM.
**Status:** Spec locked Dec 20, 2026. Build from these files.

---

## 1. Product summary

Next Mile is a free, Runna-style running coach for iPhone and Apple Watch. It builds a structured training plan, adapts it to real life, reads progress from Apple Health, and uses a self-hosted OpenAI-compatible LLM (reached over Tailscale) as the coach for analysis, daily recommendations, and plan adjustments.

Every workout can be sent to the Apple Watch. Starting a run means: tap Send to Watch, open Workout on the wrist, tap start.

### Design principles
1. **Works without the coach.** Plans, logging, adjustments (rule-based), and watch export all work offline. The LLM improves things; it never gates them.
2. **Plans are never silently changed.** Every adjustment is a proposal she approves or declines.
3. **Supportive, not punishing.** Missed runs are normal. No guilt copy, no doubling up to "catch up."
4. **Code enforces safety, not prompts.** The LLM proposes; deterministic validators decide what is allowed.
5. **Health data stays on device.** Only compact summaries are sent to the LLM, and only to the user-configured endpoint.
6. **The watch does the recording.** The phone app never records GPS runs.

## 2. Users and defaults

Two runners with similar profiles. Defaults for the onboarding flow ("returning runner"):
- Ran about 4 days/week for ~2 years; recently 2–3 days/week.
- Easy pace around 10:30 per mile in winter.
- Goal for both: a half marathon with a specific target pace, plus weight loss.

Each install is single-user. Data is local to each phone.

## 3. Scope

### In scope (v1)
- Multi-goal onboarding that ends with an active plan.
- Rule-based plan engine with original templates (see `TRAINING_TEMPLATES.md`), LLM-tweaked.
- Plan Adjust sheet (coach proposals with validated diffs), also a weekly review.
- Missed-run handling ("never miss twice").
- Apple Health read: workouts, energy burned, weight, heart rate, VO2 max, and dietary energy (if available).
- Weight and calorie views; goal-based recommendations with guardrails.
- Send to Apple Watch for any workout (WorkoutKit).
- Coach chat with rolling context management.
- Configurable LLM connection (base URL, key, model, context size, toggles).
- Progress: weekly volume, pace trend, adherence, run detail.

### Out of scope (v1)
- Strength, cycling, or other sports. Running only.
- Phone-side GPS recording or live workout tracking.
- Custom watchOS app or complications.
- In-app food logging (owner may build a separate food app that writes to Apple Health).
- Social features, accounts, cloud sync, subscriptions.
- Medical advice of any kind.

### Possible v1.1
Local notifications for workout reminders and missed-run check-ins; widgets; sleep as a recovery input; Live Activity.

## 4. Features

### F1. Goals (one or many)
- **Primary goal** drives plan structure: a race (5K, 10K, half marathon, marathon) with date and optional target time/pace; or a target goal: **maintain, get faster, go farther**.
- **Secondary goals** ride along: target weight by a date, weekly consistency target, a pace target. Example: primary = half marathon in a specific date at goal pace; secondary = lose weight.
- **Conflict rule:** training quality wins. During build/peak phases the coach slows the weight-loss pace instead of cutting training, and says why.
- **Pace feasibility check** when a goal pace is set: compare against predicted pace from her recent efforts (Riegel-style projection, see `TRAINING_TEMPLATES.md`). The app labels the target realistic, ambitious, or unlikely for the timeline and offers an adjusted target.

### F2. Onboarding builds the first plan
Steps: goals → fitness and schedule → permissions → plan preview → start. She lands on Today with the first workout ready. If the coach is unreachable, the rule-based plan is generated alone. Details in `SCREENS.md`.

### F3. Training plans
- Rule-based template engine: 5K, 10K, half, marathon, plus maintain / faster / farther / returning-runner / weight-loss-friendly families.
- Run types: easy, long, tempo, intervals, hills, recovery, strides, race.
- Phases: base, build, peak, taper, with recovery weeks.
- LLM role in plan creation: personalization notes, small swaps, rationale text. It never emits a whole plan without validation.
- Plan versions: every accepted adjustment creates a new plan version with history.

### F4. Plan Adjust (coach proposals)
- **Entry points:** Today banner, Plan tab button, Body & Calories shortcut, weekly review (automatic Sunday), second-consecutive-miss prompt.
- **Inputs:** weight trend vs. goal trajectory, current vs. goal weight, equivalent-effort pace trend vs. goal pace, burned vs. intake (when logged), adherence, recent load.
- **Output:** a proposal made of validated operations (add/move/remove run, change type, scale distance, insert step-back week, pause plan). She sees a before/after diff and accepts or declines.
- **Guardrails (enforced in code):** see `LLM_CONTRACT.md` §7 and `TRAINING_TEMPLATES.md` §8.

### F5. Missed runs — "never miss twice"
- **First miss:** flagged when a planned run's window passes with no matching Health workout. Supportive prompt: move it, skip it, or log why (busy, tired, sick, injured).
- **Second consecutive miss** (consecutive scheduled runs, not calendar days): coach proposes a tweak (shorter next run, or a step-back week).
- **Sick/injured:** plan pauses with no push; pain mentions get a rest-and-see-a-clinician response.
- Never doubles workouts to catch up.

### F6. Apple Health integration
Read: workouts, active and basal energy, body mass, heart rate, resting HR, VO2 max, dietary energy (optionally macros). The app writes nothing to Health. Watch workouts save to Health automatically. See `HEALTHKIT_WORKOUTKIT.md`.

### F7. Calories and weight
- Burned: always available from Health.
- Intake: optional layer from dietary energy; missing days show as "no data," not zero. If multiple sources write intake, she chooses the preferred source.
- Weight: 7-day average vs. goal trajectory, plus current vs. goal weight.
- Recommendation tone: conservative; no calorie prescriptions; weekly loss-rate cap.

### F8. Send to Apple Watch
- "Send to Watch" on Today, Workout Detail, and generated workouts.
- Default path: schedule via WorkoutScheduler. Fallback path: WorkoutKit preview sheet (more reliable). Details and caveats in `HEALTHKIT_WORKOUTKIT.md`.

### F9. Coach
- **Today recommendation:** short note and an optional swap suggestion.
- **Weekly review:** stats-driven summary plus 2–3 takeaways.
- **Chat:** free-form, with quick-action chips. New session on each app open; rolling summary near the context limit; manual "New chat."
- **Generated workouts:** "give me a workout for today" returns a structured workout she can accept and send to the watch.
- Persona: supportive, uses good coaching practice, accepts missed runs without guilt.

### F10. Progress
Weekly volume, pace trend (equivalent efforts), adherence, long-run progression, run detail with plan-vs-actual. A Body segment shows weight, calories, goal progress.

### F11. Settings
Profile and goals, Coach connection (fully configurable), Health permissions status, units (miles default), data export, about.

## 5. Coach connection requirements
- OpenAI-compatible `chat/completions`. User-supplied base URL, optional API key (Keychain), model name, context size (default 131072), JSON-schema mode toggle, strip-thinking toggle, extra request body (JSON).
- Default model at launch: Qwen-family local model served by the owner's host. Do not hard-code any model name.
- Requires Tailscale running on her phone. Offline state is first-class UI.

## 6. Non-functional requirements
- iOS 17+. Dynamic Type, VoiceOver labels, dark mode, no color-only status.
- All times local; plan dates are calendar dates, not UTC instants.
- Offline-first: app launches and shows Today without network.
- Privacy: no analytics, no third-party SDKs, no network calls except the configured LLM.
- Safety: not medical advice; injury/illness paths defer to clinicians.
- Performance: Today renders from local cache in <500 ms; HealthKit sync runs in background.

## 7. Success criteria
1. After onboarding she has an active plan and can send the first workout to her watch in under 5 minutes.
2. A run completed on the watch appears in the app and matches its plan day without manual action.
3. A first miss produces a supportive prompt; a second consecutive miss produces a validated coach proposal.
4. With Tailscale off, every screen still works and the coach shows a clear offline state.
5. No adjustment can violate the guardrails regardless of LLM output.

## 8. Open items (non-blocking)
- Trademark check on the name "Next Mile."
- Distribution: TestFlight on the SkinCheck team via an external public link (preferred) or personal membership. TestFlight builds expire after 90 days. Use a neutral bundle ID.
- Food app: none yet; planned as a separate app that writes dietary energy to Health.
