# Next Mile — Data Model

SwiftData (iOS 17). Internal units: **meters, seconds, kilograms, kilocalories**. Pace stored as **seconds per kilometer**. Plan dates are **calendar days** (`Date` normalized to local start-of-day plus a stored `timeZoneIdentifier` on the plan). Convert to miles/lb only in the presentation layer.

Conventions: `UUID` ids; `createdAt`/`updatedAt` on mutable models; enums are `String`-backed and `Codable`; complex nested structures are stored as `Codable` blobs (e.g., `WorkoutSpec`).

---

## 1. Profile and goals

### `UserProfile` (singleton)
| Field | Type | Notes |
|---|---|---|
| id | UUID | |
| displayName | String? | Never sent to LLM |
| units | `UnitSystem` | `.imperial` default |
| heightCm | Double? | optional |
| easyPaceSecPerKm | Double? | baseline; user-editable |
| referenceEffort | `ReferenceEffort?` | recent race/time trial (distance m, time s, date) |
| maxHR / restingHR | Int? | optional overrides |
| weeklyRunDaysAvailable | Int | 2–6 |
| longRunWeekday | Int? | 1=Sun…7=Sat |
| blockedWeekdays | [Int] | unavailable days |
| onboardingCompletedAt | Date? | |
| preferredIntakeSourceBundleID | String? | HKSource choice |

### `Goal`
| Field | Type | Notes |
|---|---|---|
| id | UUID | |
| kind | `GoalKind` | `.race`, `.getFaster`, `.goFarther`, `.maintain`, `.loseWeight`, `.consistency` |
| isPrimary | Bool | exactly one primary active goal |
| status | `GoalStatus` | `.active`, `.achieved`, `.dropped` |
| raceDistanceMeters | Double? | 5000, 10000, 21097.5, 42195 |
| raceDate | Date? | |
| targetTimeSeconds | Double? | race goals |
| targetPaceSecPerKm | Double? | derived/entered |
| startWeightKg / targetWeightKg | Double? | weight goals |
| targetDate | Date? | weight goals |
| maxWeeklyLossPercent | Double | default 0.5, hard cap 1.0 (see `LLM_CONTRACT.md` §7) |
| weeklyRunsTarget | Int? | consistency |
| createdAt | Date | |

Invariant: at most one `isPrimary == true` where `status == .active`; enforced in a `GoalService`.

---

## 2. Plans

### `TrainingPlan`
| Field | Type | Notes |
|---|---|---|
| id | UUID | |
| name | String | "Half Marathon — Mar 15" |
| templateID | String | e.g., `half.4day.returning` |
| origin | `PlanOrigin` | `.template`, `.hybrid` (LLM-tweaked), `.coach` |
| status | `PlanStatus` | `.active`, `.paused`, `.completed`, `.archived` |
| startDate / endDate | Date | |
| primaryGoalID | UUID | |
| version | Int | increments on each applied adjustment |
| timeZoneIdentifier | String | |
| weeks | [PlanWeek] | cascade delete |
| parametersJSON | Data | `PlanParameters` Codable (inputs used to generate) |
| createdAt / updatedAt | Date | |

### `PlanWeek`
| Field | Type | Notes |
|---|---|---|
| index | Int | 0-based |
| startDate | Date | week start (user's first weekday) |
| phase | `Phase` | `.base`, `.build`, `.peak`, `.taper`, `.recovery`, `.race` |
| targetDistanceMeters | Double | sum of planned runs |
| notes | String? | |
| workouts | [PlannedWorkout] | cascade delete |

### `PlannedWorkout`
| Field | Type | Notes |
|---|---|---|
| id | UUID | |
| date | Date | calendar day |
| originalDate | Date | before any move |
| type | `RunType` | `.easy`, `.long`, `.tempo`, `.intervals`, `.hills`, `.recovery`, `.strides`, `.race`, `.rest` |
| title | String | |
| specJSON | Data | `WorkoutSpec` (see below) |
| targetDistanceMeters | Double | |
| targetDurationSeconds | Double? | |
| effortHint | String | RPE/talk-test text |
| rationale | String? | template or coach text |
| status | `WorkoutStatus` | `.planned`, `.completed`, `.missed`, `.skipped`, `.moved`, `.paused` |
| missReason | `MissReason?` | `.busy`, `.tired`, `.sick`, `.injured`, `.other` |
| matchedRunID | UUID? | `CompletedRun.id` |
| watchScheduledAt | Date? | when pushed |
| watchWorkoutID | UUID? | the `WorkoutPlan` id used for scheduling |
| planVersionCreated | Int | |

### `PlanAdjustment`
| Field | Type | Notes |
|---|---|---|
| id | UUID | |
| createdAt | Date | |
| trigger | `AdjustmentTrigger` | `.weeklyReview`, `.manual`, `.missedTwice`, `.weightSignal`, `.paceSignal`, `.bodyShortcut` |
| source | `.rules` / `.coach` | |
| headline / rationale | String | |
| signalsJSON | Data | snapshot of `AdjustmentSignals` |
| operationsJSON | Data | `[PlanOperation]` |
| status | `.proposed`, `.applied`, `.partiallyApplied`, `.declined`, `.invalid` | |
| appliedOperationIndexes | [Int] | |
| resultingPlanVersion | Int? | |

---

## 3. Structured workout (Codable, stored as JSON blobs)

```swift
struct WorkoutSpec: Codable, Equatable {
    var displayName: String
    var activity: Activity = .running          // v1: running only
    var location: Location = .outdoor          // .outdoor / .indoor
    var warmup: StepSpec?
    var blocks: [BlockSpec]                    // interval blocks
    var cooldown: StepSpec?
}

struct BlockSpec: Codable, Equatable {
    var iterations: Int                        // >= 1
    var steps: [IntervalStepSpec]
}

struct IntervalStepSpec: Codable, Equatable {
    var purpose: Purpose                       // .work / .recovery
    var step: StepSpec
}

struct StepSpec: Codable, Equatable {
    var name: String?                          // custom step name
    var goal: GoalSpec                         // .open / .time(seconds) / .distance(meters)
    var target: TargetSpec?                    // nil = by feel
}

enum TargetSpec: Codable, Equatable {
    case paceRange(fastSecPerKm: Double, slowSecPerKm: Double)  // mapped to speed range
    case heartRateZone(Int)                                      // 1...5
    case heartRateRange(minBPM: Int, maxBPM: Int)
    case rpe(Int, String)                                        // in-app guidance only
}
```
Simple continuous runs: `warmup=nil`, one block with one work step, `iterations=1`, goal = distance or time, target nil (easy runs default to **no alert**).

---

## 4. Health mirror

### `CompletedRun`
| Field | Type | Notes |
|---|---|---|
| id | UUID | |
| hkWorkoutUUID | UUID | unique |
| startDate / endDate | Date | |
| durationSeconds | Double | moving duration |
| distanceMeters | Double | |
| avgPaceSecPerKm | Double | derived |
| avgHeartRate | Double? | |
| activeEnergyKcal | Double? | |
| sourceBundleID | String? | |
| isIndoor | Bool | |
| matchedPlannedWorkoutID | UUID? | |
| effortClass | `EffortClass?` | `.easy`, `.steady`, `.tempo`, `.hard`, derived for trend math |
| coachComment | String? | cached |

### `BodyMassSample`
`id`, `date`, `kg`, `sourceBundleID`, `hkUUID` (unique).

### `EnergyDay`
| Field | Type | Notes |
|---|---|---|
| date | Date | unique per local day |
| activeKcal | Double | |
| basalKcal | Double | |
| intakeKcal | Double? | nil = no data (never 0) |
| intakeEntryCount | Int | for "logged" heuristics |
| intakeSourceBundleID | String? | |
| proteinG / carbsG / fatG | Double? | optional |

### `SyncState`
Stores `HKQueryAnchor` blobs per type, `lastFullBackfillAt`.

---

## 5. Analysis and coach

### `WeeklyReview`
`id`, `weekStart`, `statsJSON` (`WeeklyStats`), `summary`, `takeaways` ([String]), `source` (`.rules`/`.coach`), `createdAt`, `adjustmentID?`.

### `CoachThread` / `CoachMessage`
- `CoachThread`: `id`, `sessionStartedAt`, `rollingSummary` (String?), `approxTokenCount`, `isActive`.
- `CoachMessage`: `id`, `threadID`, `role` (`.user`, `.assistant`, `.system`), `text`, `createdAt`, `structuredPayloadJSON` (generated workout etc.), `status` (`.streaming`, `.complete`, `.failed`, `.stopped`).

### `CoachConnection` (UserDefaults + Keychain, not SwiftData)
`baseURL`, `modelName`, `contextWindowTokens` (default 131072), `maxOutputTokens` (default 4096), `temperature`, `useJSONSchemaMode`, `stripThinking`, `stream`, `extraBodyJSON` (String?), `apiKey` (Keychain).

### `MissEvent`
`id`, `plannedWorkoutID`, `detectedAt`, `reason`, `resolution` (`.moved`, `.letGo`, `.paused`, `.markedDone`), `consecutiveCount` at detection time.

---

## 6. Derived structures (not persisted)

```swift
struct AdjustmentSignals: Codable {
    var weight: WeightSignal?          // currentKg, avg7dKg, goalKg, trajectoryKgToday, weeklyRateKg, status
    var pace: PaceSignal?              // equivalentEffortPaceTrend, goalPace, deltaPercent, status
    var adherence: AdherenceSignal     // last 4 weeks planned vs completed, consecutiveMisses
    var energy: EnergySignal?          // avgBurned7d, avgIntake7d?, loggedDays7d, deficitEstimate?
    var load: LoadSignal               // last 3 weeks volume, current vs prior, hard sessions count
    var phase: Phase
    var weeksToRace: Int?
}

enum PlanOperation: Codable {
    case addRun(date: Date, type: RunType, distanceMeters: Double, spec: WorkoutSpec?)
    case removeRun(workoutID: UUID)
    case moveRun(workoutID: UUID, to: Date)
    case changeType(workoutID: UUID, to: RunType, newDistanceMeters: Double?)
    case scaleDistance(workoutID: UUID, factor: Double)
    case insertStepBackWeek(afterWeekIndex: Int, volumeFactor: Double)
    case pausePlan(from: Date, until: Date?)
}
```
Every `PlanOperation` list passes through `PlanValidator` before display or application.

---

## 7. Relationships and deletion
- `TrainingPlan → PlanWeek → PlannedWorkout`: cascade delete.
- `PlannedWorkout.matchedRunID` and `CompletedRun.matchedPlannedWorkoutID`: loose references (no cascade); `RunMatcher` repairs.
- Deleting a plan removes its scheduled watch workouts via `WatchExportService.removeAll(for:)`.
- "Delete local data" wipes every SwiftData model (including `SyncState` anchors), the scheduled Watch workouts, the app's UserDefaults, the coach connection and Keychain key, undo logs and any exported file, and resets the in-memory coach; Health data is untouched.

## 8. Migrations
- Version 1 schema = this document. Use `VersionedSchema` from day one so changes migrate cleanly.
- Blob structures (`WorkoutSpec`, `PlanOperation`, `AdjustmentSignals`) carry a `schemaVersion: Int` field.

## 9. Indexes and uniqueness
- Unique: `CompletedRun.hkWorkoutUUID`, `BodyMassSample.hkUUID`, `EnergyDay.date`.
- Frequent queries: `PlannedWorkout` by date range and plan; `CompletedRun` by `startDate`; `EnergyDay` by date range.
