# Next Mile — Screen-by-Screen Spec

**Tagline:** Keep Moving Forward
**Navigation:** Tab bar with five tabs — **Today · Plan · Coach · Progress · Settings**. Onboarding and sheets sit above.

Conventions: units shown per user setting (miles default); stored in meters/seconds/kg. Every list screen has empty, loading, and error states. Every coach-dependent element has an **offline** state (see §A.3).

---

## A. Global patterns

### A.1 Visual language
- Calm, confident, forward-moving. Generous whitespace, large numerals for key metrics, SF Symbols, system fonts (SF Pro, rounded for numerals).
- One accent color: a rich, bright leaf green (light `#177A32`, dark `#62E27C`), with an earthy plant-based palette for phases (moss, deep teal, plum, raspberry, honey). Native SwiftUI look otherwise. Status never conveyed by color alone (icon + label).
- Full dark mode and Dynamic Type support.

### A.2 Tone of copy
Supportive, direct, forward-looking. Never guilt, never "you failed."
- Missed run: "No problem — that happens. Want to move it or let it go?"
- Second miss: "Two in a row is a signal, not a failure. Let's make the next one easier to win."
- Offline coach: "Coach is offline. Your plan and workouts still work."

### A.3 Coach status chip
Small chip on Today, Plan, Coach: **Connected** (green check) / **Offline** (gray, tap → help: "Open Tailscale and try again") / **Not set up** (tap → Coach Connection).

### A.4 Common components
Workout card, metric tile, phase pill (Base/Build/Peak/Taper/Recovery), run-type icon, diff row (before → after), proposal card, empty-state illustration.

---

## B. Onboarding (modal flow, 5 steps, progress bar)

### B1. Welcome
Logo, "Next Mile — Keep Moving Forward," one-line value prop, **Get started**.

### B2. Goals (select one or many)
- Section **Race**: 5K, 10K, Half marathon, Marathon (single-select within the section: this becomes the primary goal's race). Date picker (required for races), optional target time or pace field. Live feasibility chip appears after step B3 when data exists.
- Section **Focus**: Maintain, Get faster, Go farther, Lose weight, Build consistency (multi-select).
- Rule: if a race is chosen it is primary; otherwise the first focus goal selected is primary (user can reorder via "Make primary").
- If **Lose weight**: inline fields for target weight and target date (current weight prefilled from Health after permission).

### B3. Fitness and schedule
- "Your recent running": prefilled from Health history if permission granted; otherwise ask — recent run distance and time, runs per week, or "I'm new/returning."
- Typical easy pace (prefilled; editable). Optional recent race or time trial.
- Days per week available (2–5, the v1 cap so G5 keeps 2 rest days; Settings uses the same range; default from recent history), preferred long-run day, days that are unavailable, plan start date.
- Defaults for the owners' profile: "Returning runner," 3 days/week building to 4.

### B4. Permissions
- **Health** (read): workouts, energy, weight, heart rate, VO2 max, dietary energy. Plain-language explanation per type; "dietary energy is optional."
- **Workouts on Apple Watch** (WorkoutScheduler authorization).
- **Coach connection** — skippable: base URL, key, model, **Test connection**. Skipping is clearly fine.
- Denied/skipped states are non-blocking.

### B5. Plan preview → Start
- Header: plan name, weeks, phases, primary and secondary goals.
- Week-by-week overview (volume bar per week, phase colors); tap a week to see its days; she can nudge run days.
- Coach note (if connected): 2–3 sentences of personalization. If offline: plan labeled "Built from template."
- Feasibility result when a goal pace was set, with a suggested adjusted target if ambitious/unlikely.
- **Start plan** → activate plan → land on Today with workout ready.

---

## C. Today (tab 1)

**Purpose:** what to do now, and start it.

Layout (top to bottom):
1. Header: date, greeting, coach status chip.
2. **Today's workout card** — run-type icon, title ("Easy Run 5 mi"), duration/distance, target effort, 1-line why. Buttons: **Send to Watch** (primary), **Details**, **More** (swap / move / skip).
3. If rest day: "Rest day — recovery is training." with tomorrow preview.
4. If workout completed today: card flips to **Completed** with plan-vs-actual stats and a coach comment.
5. **Coach note** (1–2 lines, from Today recommendation). Offline → hidden or shows the template "why."
6. **Suggestion banner** (conditional): "Coach has a suggestion for your plan" → opens Plan Adjust sheet. Shown after weekly review, second miss, or weight/pace signals.
7. **Missed-run banner** (conditional): "Tuesday's run didn't happen" → opens Missed Run sheet.
8. **This week** strip: seven day dots (planned/done/missed/rest) and weekly distance ring.
9. **Fuel snapshot** (optional): burned today; intake if available.

States: loading skeleton; Health not authorized (inline prompt); no active plan (CTA to create); coach offline.

### C1. Send to Watch confirmation
After tapping: spinner → toast "Ready on your Apple Watch. Open Workout and tap [workout name]." If scheduling fails or is unreliable, auto-offer the **preview sheet** fallback ("Add to Watch"). See `HEALTHKIT_WORKOUTKIT.md`.

---

## D. Workout Detail (push from Today/Plan)

- Header: title, date, run-type, phase.
- **Structure**: ordered steps (warmup, work/recovery blocks with repeat counts, cooldown). Each step shows goal (time/distance/open) and target (pace range, HR zone, or "by feel/RPE").
- **Why this workout** (rationale, from template or coach).
- Targets summary: total distance/time, expected effort.
- Actions: **Send to Watch**, **Edit** (adjust distance, swap type — validated), **Swap** (coach suggests alternatives), **Move**, **Skip**.
- Completed variant: plan vs. actual, link to Run Detail.

---

## E. Plan (tab 2)

### E1. Plan overview
- Segmented control: **Week | Full plan**.
- **Week view**: seven day cards with run-type icon, distance, status. Tap → Workout Detail. Drag to move a run within the week (validated).
- **Full plan view**: scrolling calendar by week with phase headers, volume bars, long-run highlights, race date marker.
- Toolbar: **Adjust with coach** (opens E3), **Plan details**, **Create new plan**.
- Header summary: goal(s), weeks remaining, adherence %.

### E2. Plan Builder (sheet, also used by onboarding B2–B5 content)
Same inputs as onboarding; "Generate plan" shows preview; **Replace current plan** vs. **Add as new** warning. Switching plans archives the old one.

### E3. Plan Adjust sheet (core screen)
**Entry points:** Plan toolbar, Today banner, Body & Calories shortcut, weekly review, missed-twice prompt.

Sections:
1. **Signals** (read-only chips): weight trend vs. goal pace ("On track / Ahead / Behind"), pace trend vs. goal, adherence this month, burned vs. intake (when available), recent load.
2. **Reason picker** (optional): "Feeling tired," "Too hard," "Too easy," "Missed runs," "Schedule changed," "Weight goal," "Just check in."
3. **Proposal** (after tapping *Ask coach*; also pre-populated for automatic triggers): headline, plain-language rationale, and a **diff list** — each row shows day, before → after (e.g., "Thu Intervals 4 mi → Easy 3 mi"). Validator badges: "Within safe limits."
4. Actions: **Apply changes**, **Apply some** (toggle rows), **Decline**, **Ask again** (regenerate).
- Offline: **Rule-based suggestion** mode — deterministic proposals (e.g., step-back week) with the same diff UI and a note that coach commentary is unavailable.
- Rejected-by-validator proposals are never shown; user sees a generic "No safe change found" with options.

### E4. Missed Run sheet
Triggered from the Today banner or a notification (v1.1).
- Title: "Missed [run name]?"
- Options: **Move it** (to next available day, validated), **Let it go**, **I did it** (manual match to a Health workout), plus a reason row (Busy, Tired, Sick, Injured, Other).
- Sick/Injured → "Pause plan" flow with a gentle message; pain → "See a clinician" copy.
- Second consecutive miss → sheet shows the **coach proposal** directly (E3 content, inline).

---

## F. Coach (tab 3)

### F1. Chat
- New session each app open; header shows token meter (subtle) and **New chat**.
- **Quick-action chips** above composer: *Analyze my week*, *Workout for today*, *Make it easier*, *Make it harder*, *Explain today's run*, *Build me a plan*.
- Messages stream in (SSE). Coach message actions: **Copy**; for workout outputs: **Use this workout** → Generated Workout Preview.
- Composer: text field, send, stop.
- Offline state: banner with help; the composer is disabled; chips that have a rule-based fallback remain.

### F2. Generated Workout Preview
Structured workout (same layout as Workout Detail's structure section), a one-line rationale, validator badge. Actions: **Send to Watch**, **Save to plan** (replaces or adds to a day, validated), **Regenerate**, **Discard**.

### F3. Weekly Review (card/page, also surfaced on Progress)
Generated Sunday evening (or on demand): week stats, 2–3 takeaways, "next week at a glance," and a **Review plan changes** button if proposals exist.

---

## G. Progress (tab 4)

Segmented control: **Training | Body**.

### G1. Training
- Weekly volume bar chart (last 12 weeks, plan overlay).
- **Pace trend** line (equivalent efforts only) with goal pace line.
- Adherence ring (completed vs. planned) and streak of weeks completed.
- Long-run progression.
- Latest weekly review card.
- Recent runs list → Run Detail.

### G2. Body & Calories (Body segment)
- **Weight**: 7-day average line vs. goal trajectory line; current vs. goal weight; delta text.
- **Burned vs. intake**: daily bars (active + resting; intake overlay when available). Days without intake data are shown hollow/"no data," never zero.
- **Goal progress**: percent to target weight; projected date at current trend.
- **Recommendation card** (coach or rule-based): conservative guidance (e.g., "Keep easy volume steady this week") with button **Adjust plan with coach** → E3 (shortcut).
- Under-fueling flag state: "You may be under-fueling. Let's protect your training" with fuel-first guidance.
- Intake source picker if multiple sources exist.

### G3. Run Detail
Summary (distance, time, pace, avg HR, active kcal), plan-vs-actual card, splits summary (if available), **coach comment** (cached; generated on demand), manual **Match to plan day** control.

---

## H. Settings (tab 5)

- **Profile & goals**: edit goals, weight goal, easy pace, schedule, units (mi/km, lb/kg; applies as soon as it is picked, everything else on Save). Editing the weight target runs the same G7 checks as onboarding (rate to the target date, target BMI); a pace of 0.5–1.0%/week is accepted only if it was already confirmed in the plan builder.
- **Coach connection** (H1).
- **Health & Watch**: permission statuses, preferred intake source, "Re-check permissions" help, toggle **Keep the next 7 days on my Watch** (default off), toggle **Easy-day pace guard** (default off; adds an HR-zone or pace alert to easy runs), **Reset Watch workouts** (removes all scheduled workouts and re-sends).
- **Plan**: archived plans, reset plan.
- **Data**: export, delete local data. Export is a **readable JSON summary** (profile, goals, plan with weeks and workouts, runs), not a full backup: it omits body weight and energy history, coach chats, weekly reviews, adjustments and sync state, there is no import, and the API key is never included. Delete removes everything the app keeps (database, scheduled Watch workouts, preferences, coach connection and key, undo logs, any exported file); if the Watch cannot be cleared the user is told to remove the workouts in the Watch app.
- **About**: version, tagline, disclaimer ("Next Mile is not medical advice").

### H1. Coach Connection
Fields: Base URL (e.g., `https://<host>.<tailnet>.ts.net/v1` or `http://100.x.y.z:PORT/v1`), API key (optional, Keychain), Model name (with **Fetch models** from `GET /models`), Context size (default 131072), toggles: **JSON-schema mode**, **Strip thinking tags**, **Stream responses**; **Extra request body (JSON)**; Temperature. Buttons: **Test connection** (shows latency, model found, schema-mode check), **Reset to defaults**. Help panel: "Make sure Tailscale is connected on this phone."

---

## I. Sheets and system surfaces

| Surface | Trigger | Content |
|---|---|---|
| Watch export sheet | Send to Watch fallback | WorkoutKit preview UI |
| Permission explainer | Denied/not determined | Why we need it + Settings link |
| Confirm destructive | Delete data / replace plan | Plain confirm |
| Toasts | Sent to watch, saved, applied | 2-second, non-blocking |

---

## J. Navigation map

```
Onboarding → Today
Tabs:
 Today ── Workout Detail ── Send to Watch
       ├─ Missed Run sheet ── Plan Adjust sheet
       └─ Plan Adjust sheet
 Plan  ── Workout Detail
       ├─ Plan Adjust sheet
       └─ Plan Builder
 Coach ── Generated Workout Preview ── Send to Watch / Save to plan
       └─ Weekly Review
 Progress ── Run Detail
          ├─ Body & Calories ── Plan Adjust sheet (shortcut)
          └─ Weekly Review
 Settings ── Coach Connection / Health & Watch / Profile & goals
```

---

## K. Key wireframes (text)

### Today
```
┌───────────────────────────────┐
│ Sun, Dec 21        ● Connected│
│ Good morning                  │
│ ┌───────────────────────────┐ │
│ │ 🏃 Easy Run               │ │
│ │ 5.0 mi · ~52 min          │ │
│ │ Effort: conversational    │ │
│ │ Why: build base this week │ │
│ │ [ Send to Watch ] Details │ │
│ └───────────────────────────┘ │
│ Coach: Keep it easy today.    │
│ ┌ Coach has a suggestion  › ┐ │
│ M T W T F S S   ◔ 12/18 mi    │
└───────────────────────────────┘
```

### Plan Adjust sheet
```
┌───────────────────────────────┐
│ Adjust plan             Close │
│ Weight: on track · Pace: +2%  │
│ Adherence 86% · Intake: avail │
│ Reason: [Tired ▾]             │
│ Coach suggests: ease Thursday │
│ ┌ Thu  Intervals 4mi → Easy 3 ┐│
│ ┌ Sun  Long 9mi → Long 8mi   ┐ │
│ ✓ Within safe limits          │
│ [ Apply ]  Apply some  Decline│
└───────────────────────────────┘
```
