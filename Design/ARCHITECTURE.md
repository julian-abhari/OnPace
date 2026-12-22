# Next Mile — Architecture

**Stack:** Swift 5.9+/6, SwiftUI, SwiftData, Observation (`@Observable`), Swift Concurrency, Swift Charts, HealthKit, WorkoutKit, Keychain. iOS 17+. Xcode 16+ (use the version your toolchain supports).
**No backend.** The only network call is to the user's OpenAI-compatible LLM endpoint.

---

## 1. Principles
1. **Deterministic core, probabilistic edge.** Planning, validation, matching, and guardrails are plain Swift and fully unit-tested. The LLM only proposes; validators decide.
2. **Protocols at every boundary** (Health, WorkoutKit, LLM, Clock) so everything is testable without a device or network.
3. **Local-first.** SwiftData is the source of truth; HealthKit is mirrored into it incrementally.
4. **Single user, single device.** No sync layer.
5. **Failures are states, not errors.** Each service exposes explicit states (offline, unauthorized, rejected-by-validator).

## 2. Targets and capabilities
- One iOS app target: `NextMile`. Test targets: `NextMileTests` (unit), `NextMileUITests` (smoke).
- Capabilities: **HealthKit** (and *Background Delivery* if enabled), **Keychain** (default access group).
- Info.plist:
  - `NSHealthShareUsageDescription`: explain reading workouts, energy, weight, heart rate, and intake.
  - `NSHealthUpdateUsageDescription` only if the app ever writes to Health (v1 does not).
  - ATS: prefer HTTPS via `tailscale serve`. If using plain HTTP to a Tailscale IP or short MagicDNS name, add `NSAppTransportSecurity > NSAllowsLocalNetworking = YES`. Fully qualified `*.ts.net` names are not "local" for ATS — use HTTPS there. No `NSAllowsArbitraryLoads`.
- Bundle ID: neutral, e.g. `com.<yourname>.nextmile` (not SkinCheck-branded).

## 3. Module layout (single target, folder-grouped)

```
NextMile/
  App/
    NextMileApp.swift            // @main, ModelContainer, environment wiring
    AppRouter.swift              // tab + sheet routing (Observable)
    DependencyContainer.swift    // services bundle, live vs. mock
  Core/
    Models/                      // SwiftData @Model types (see DATA_MODEL.md)
    Persistence/                 // ModelContainer config, migrations
    Units/                       // Distance, Pace, Weight conversions
    Utilities/                   // Clock protocol, date helpers (calendar-day math)
  Health/
    HealthStore.swift            // protocol HealthDataSource + HKHealthStore impl
    HealthSyncService.swift      // anchored queries -> SwiftData mirror
    RunMatcher.swift             // match HKWorkout -> PlannedWorkout
    EnergyAggregator.swift       // daily burned/intake aggregation
  Watch/
    WorkoutSpec.swift            // Codable domain model for a structured run
    WorkoutKitMapper.swift       // WorkoutSpec -> CustomWorkout/WorkoutPlan
    WatchExportService.swift     // schedule + preview + removal
  Planning/
    PaceZones.swift              // derive zones from reference pace
    FeasibilityChecker.swift     // Riegel projection, goal labeling
    TemplateEngine.swift         // build plans from templates + parameters
    PlanValidator.swift          // guardrails (volume cap, hard-day spacing, ...)
    AdjustmentEngine.swift       // signals -> rule-based proposals
    AdjustmentApplier.swift      // apply validated diffs, create plan version
    MissDetector.swift           // miss + consecutive-miss logic
  Coach/
    LLMClient.swift              // protocol + OpenAICompatibleClient
    LLMConfig.swift              // user-config model (Keychain for key)
    PromptBuilder.swift          // system prompts + context snapshots
    ContextBudgeter.swift        // token estimation + rolling summary
    CoachSchemas.swift           // Codable + JSON Schema for each task
    CoachService.swift           // orchestrates tasks, validation, fallback
    ThinkingStripper.swift
  Features/
    Onboarding/ Today/ Plan/ PlanAdjust/ Coach/ Progress/ Settings/
  DesignSystem/
    Theme.swift, Components/ ...
  Resources/
    Templates/*.json             // optional: template parameters as data
NextMileTests/
```

## 4. Key services and responsibilities

| Service | Responsibility | Depends on |
|---|---|---|
| `HealthDataSource` (protocol) | Auth status, queries for workouts/energy/weight/HR/VO2/intake | HealthKit |
| `HealthSyncService` | Initial backfill + incremental sync, publishes updates | `HealthDataSource`, SwiftData |
| `RunMatcher` | Assign completed runs to planned workouts | SwiftData |
| `MissDetector` | Mark misses, count consecutive misses | Clock, SwiftData |
| `TemplateEngine` | Generate `TrainingPlan` from goals + fitness | `PaceZones`, `PlanValidator` |
| `PlanValidator` | Single authority on what a legal plan/diff is | pure |
| `AdjustmentEngine` | Compute signals; produce rule-based proposals | pure |
| `CoachService` | Call LLM tasks, parse + validate, fall back | `LLMClient`, `PlanValidator` |
| `WatchExportService` | Send workouts to Watch (schedule/preview/remove) | WorkoutKit |

All services are `actor`s or `@MainActor` view-model-facing facades; heavy work (sync, aggregation) is off the main actor.

## 5. Data flow

### 5.1 Completed run
1. Watch workout ends → saved to Health.
2. `HealthSyncService` receives via anchored query (foreground on app open + `HKObserverQuery` when background delivery is enabled) → creates `CompletedRun`.
3. `RunMatcher` assigns it to a `PlannedWorkout` (rules in `HEALTHKIT_WORKOUTKIT.md` §5) → status `completed`.
4. Today/Progress update via SwiftData observation.

### 5.2 Miss and adjustment
1. `MissDetector` runs on app open and after each sync; flags `missed` when a window closes unmatched.
2. First miss → Missed Run sheet. Consecutive miss → `AdjustmentEngine` proposal (rule-based), optionally enriched by `CoachService`.
3. Any proposal → `PlanValidator.validate(diff)`; invalid diffs are dropped.
4. User accepts → `AdjustmentApplier` writes a new plan version; scheduled watch workouts are reconciled.

### 5.3 Coach request
`CoachService.task(...)` → `PromptBuilder` (compact snapshot) → `LLMClient` → `ThinkingStripper` → JSON decode → schema validation → `PlanValidator` (if it changes the plan) → UI. Failures follow `LLM_CONTRACT.md` §8.

### 5.4 Send to Watch
`WorkoutSpec` → `WorkoutKitMapper` → `WatchExportService.schedule` (primary) or `preview` (fallback). Record `scheduledOnWatch` on the planned workout; reconcile after plan changes.

## 6. State management
- SwiftData `@Query` for lists; `@Observable` view models for screen logic.
- App-level: `AppState` (onboarding complete, coach status, health auth status).
- Coach chat messages are persisted but a **session** is created on each app launch; only the current session is sent as history plus a rolling summary.

## 7. Concurrency
- Swift Concurrency throughout; no Combine unless needed.
- `ModelActor` for background SwiftData writes (sync, aggregation).
- Cancellation: all LLM requests cancellable; chat "Stop" cancels the task and keeps the partial text.
- Timeouts: see `LLM_CONTRACT.md`.

## 8. Error and state model
Shared enums:
- `CoachStatus`: `.notConfigured`, `.connected(latencyMs)`, `.offline(reason)`, `.error(message)`
- `HealthAuthState`: `.notDetermined`, `.authorizedOrUnknown`, `.unavailable` (HealthKit cannot reveal read denial; treat empty data as "unknown")
- `WatchExportResult`: `.scheduled`, `.previewShown`, `.notAuthorized`, `.validationFailed`, `.failed(Error)`

## 9. Security and privacy
- API key in Keychain (`kSecAttrAccessibleAfterFirstUnlock`).
- No logging of health data or prompts in release builds; optional debug-only prompt inspector.
- LLM payload contains no name, no raw samples; only aggregates (see `LLM_CONTRACT.md` §4).
- All traffic over Tailscale's encrypted tunnel; prefer HTTPS to the tailnet name.
- Data export is user-initiated, local JSON only: a readable summary (profile, goals, plan, runs), not a full backup.

## 10. Testing strategy
- **Unit (must-have):** `TemplateEngine` (every goal family produces valid plans), `PlanValidator` (property-style: random diffs never pass invalid), `FeasibilityChecker`, `PaceZones`, `MissDetector` (including consecutive logic), `RunMatcher`, `EnergyAggregator`, `ThinkingStripper`, schema decoding of LLM fixtures, `WorkoutKitMapper` (spec → structure assertions).
- **Mock servers:** `MockLLMClient` plus fixtures: valid, invalid JSON, thinking-tagged, truncated, wrong schema.
- **HealthKit:** protocol-based fake with scripted samples. Real behavior requires a physical device; keep a manual QA checklist (see `BUILD_PLAN.md`).
- **WorkoutKit:** simulator cannot sync to a watch. Test on a real iPhone + Apple Watch; keep a device checklist.
- **UI smoke:** onboarding → Today → Send to Watch (mocked) path.

## 11. Build and distribution notes
- Debug builds installed from Xcode to her device require registering her device UDID on the team.
- TestFlight: external testers via public link (first build needs beta review); builds expire after 90 days. Plan a quarterly re-upload or move to a personal developer membership.
- Keep the bundle ID, display name, and App Store Connect record neutral; avoid SkinCheck naming.
