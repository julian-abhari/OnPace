# CLAUDE.md — Next Mile

Project context for Claude Code. Read this first, then the spec files below as needed.

## What this is
**Next Mile** (tagline: *Keep Moving Forward*) is a free, personal iOS running coach for two users: a Runna-style training plan app that reads Apple Health, uses a self-hosted OpenAI-compatible LLM (over Tailscale) as a coach, and sends structured workouts to the Apple Watch via WorkoutKit. iOS 17+, SwiftUI + SwiftData. No backend, no accounts, no third-party SDKs.

## Spec files (source of truth)
| File | Read it when |
|---|---|
| `PRD.md` | scope, features, principles, success criteria |
| `SCREENS.md` | building any UI; copy tone; navigation |
| `ARCHITECTURE.md` | project layout, services, data flow, testing |
| `DATA_MODEL.md` | SwiftData models, `WorkoutSpec`, `PlanOperation` |
| `TRAINING_TEMPLATES.md` | plan generation, pace zones, guardrails, miss rules |
| `LLM_CONTRACT.md` | any coach call, schemas, prompts, fallbacks |
| `HEALTHKIT_WORKOUTKIT.md` | Health sync, run matching, Send to Watch |
| `BUILD_PLAN.md` | order of work, spikes, done criteria |

If code and spec disagree, **stop and ask** rather than silently diverging. If you must change a decision, update the spec file in the same change.

## Hard rules
1. **The LLM proposes; code decides.** Every model output passes schema decoding, then `PlanValidator`. Never apply LLM output to a plan directly. Never show an invalid proposal.
2. **Works without the coach.** Every feature has a rule-based/template fallback. Offline is a normal state.
3. **No silent plan changes.** All adjustments are proposals the user accepts.
4. **Read-only HealthKit.** The app never writes to Health. Treat empty read results as "unknown," never as "denied."
5. **No calorie prescriptions.** Never output calorie targets or tell the user to eat less. Respect the fuel flag and weight-rate caps (`TRAINING_TEMPLATES.md` §8).
6. **No medical advice.** Pain/illness → rest and see a clinician. Keep the disclaimer in About.
7. **Missing intake is `nil`, not 0.** Never plot or compute with absent intake as zero.
8. **Units:** store meters/seconds/kg/kcal; pace as sec/km. Convert only in presentation.
9. **Privacy:** only aggregates go to the LLM; no logging of prompts/health data in release builds; API key lives in Keychain.
10. **Never double workouts to "catch up."** Never miss-shame in copy.
11. **Validate before WorkoutKit.** Call `WorkoutSpec.validate()` before constructing any WorkoutKit object.

## Conventions
- Swift 5.9+/Swift Concurrency, `@Observable`, SwiftData `@Model`, `ModelActor` for background writes. No Combine unless needed.
- Protocols at boundaries: `HealthDataSource`, `LLMClient`, `WatchExporting`, `Clock`. Provide a mock for each.
- Plan dates are calendar days in the plan's time zone — use the `Clock`/calendar helpers, never raw `Date()` math for "today."
- Constants for training/guardrails live in one `TrainingConstants` file; no magic numbers elsewhere.
- Copy: supportive, direct, forward-looking (`SCREENS.md` A.2). Strings in a single place for easy review.
- Accessibility: Dynamic Type, VoiceOver labels, no color-only status.
- Don't add dependencies without asking.

## Commands
```bash
# Build & test (adjust scheme/device names)
xcodebuild -scheme NextMile -destination 'platform=iOS Simulator,name=iPhone 16' test
# Device-only: HealthKit sync and WorkoutKit scheduling must be tested on a real iPhone + Apple Watch.
```

## Testing priorities
1. `PlanValidator`, `TemplateEngine` grid test (zero violations), `FeasibilityChecker`, `PaceZones`.
2. `MissDetector` (consecutive logic, sick/injured exclusions), `RunMatcher` (window to 03:00, extra runs, adjacent-day prompt).
3. Coach pipeline with fixtures (`LLM_CONTRACT.md` §11).
4. `WorkoutKitMapper` structure assertions.
5. Manual device checklist (`HEALTHKIT_WORKOUTKIT.md` §9).

## Known gotchas
- **HealthKit** hides read denial; use "unknown history" flows. Basal energy accrues through the day ("so far").
- **WorkoutKit**: no simulator support; scheduled sync has been flaky in some OS releases → keep the preview-sheet fallback; pace target display must be verified on device; invalid workouts can crash → pre-validate.
- **ATS**: use HTTPS via `tailscale serve` for `*.ts.net`; plain HTTP only to Tailscale IPs/short names with `NSAllowsLocalNetworking`.
- **Reasoning models**: strip `<think>` blocks; thinking tokens count against `max_tokens`; some servers need `extra request body` to disable thinking.
- **TestFlight** builds expire after 90 days. Use a neutral bundle ID (not company-branded).

## Locked product decisions (Dec 20, 2026)
- Name: **Next Mile** · Tagline: **Keep Moving Forward**
- Min iOS 17; running only; no custom watch app.
- Multiple goals (one primary + secondary): race (5K/10K/half/marathon), maintain, faster, farther, lose weight, consistency.
- Onboarding ends with an active plan; rule-based templates (original, research-based — not copied from any app) + LLM tweaks.
- Intake from Health is optional; burned always.
- Plan Adjust sheet reachable from Today, Plan, Body & Calories, and weekly review.
- "Never miss twice": first miss flagged; second consecutive triggers a proposal/step-back.
- Coach: new chat session per app open, rolling summary near the limit, fully configurable endpoint/model.
- Distribution: TestFlight external link on the SkinCheck team (neutral bundle ID) or personal membership; direct Xcode install is the alternative.

## First steps for a new session
1. Read `BUILD_PLAN.md`; confirm which milestone is next.
2. Run the relevant spike(s) if not yet done.
3. Implement against the spec; add tests; run them; note any device checks still needed.
