//
//  SyncCoordinator.swift
//  OnPace
//
//  The one place that runs Health sync and the Watch reconcile (HEALTHKIT_WORKOUTKIT §3.2, §5.3, §7.1).
//  Triggers: launch, foreground, after Health access is granted, pull-to-refresh, a new plan, and plan edits.
//  Every trigger goes through `run(_:)`, which never overlaps itself: a trigger that arrives mid-run is folded
//  into one more pass after the current one. Services are built from the ACTIVE PLAN's time zone and rebuilt when
//  it changes (ORCHESTRATION decision 5). Views read `revision`/`healthState` so they update afterwards.
//

import Foundation
import Observation
import SwiftData

/// The plan-time-zone dependent Health services.
struct HealthServices {
    let health: any HealthDataSource
    let energy: any EnergyAggregating
    let missDetector: any MissDetecting

    static func live(planTimeZoneIdentifier tz: String, clock: any Clock) -> HealthServices {
        let source = RealHealthDataSource.live(planTimeZoneIdentifier: tz)
        return HealthServices(
            health: source,
            energy: EnergyAggregator(healthDataSource: source, clock: clock, planTimeZoneIdentifier: tz),
            missDetector: MissDetector(clock: clock, planTimeZoneIdentifier: tz))
    }
}

@MainActor @Observable
final class SyncCoordinator {
    enum Trigger: String, Equatable, Sendable {
        case launch, foreground, healthAuthorized, pullToRefresh
        /// A different plan became active: full sync, services rebuilt for its zone.
        case planActivated
        /// The active plan's workouts changed (apply, undo, move, skip): Watch reconcile only.
        case planEdited

        var syncsHealth: Bool { self != .planEdited }
    }

    private(set) var isSyncing = false
    private(set) var lastSyncedAt: Date?
    private(set) var lastSummary: HealthSyncSummary?
    /// Kept here (not read off the data source) so SwiftUI can observe it.
    private(set) var healthState: HealthAuthState
    /// Honest Watch status from the last reconcile; nil when fine or unused.
    private(set) var watchMessage: String?
    /// Incremented after every finished run so views that derive state from the store re-evaluate.
    private(set) var revision = 0

    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private weak var deps: DependencyContainer?
    @ObservationIgnored private let makeServices: (String, any Clock) -> HealthServices
    @ObservationIgnored private var installedTimeZone: String?
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    @ObservationIgnored private var rerunRequested = false
    @ObservationIgnored private var rerunHealth = false

    init(container: ModelContainer, deps: DependencyContainer,
         makeServices: @escaping (String, any Clock) -> HealthServices = { HealthServices.live(planTimeZoneIdentifier: $0, clock: $1) }) {
        self.container = container
        self.deps = deps
        self.makeServices = makeServices
        self.healthState = deps.healthDataSource.authorizationStatus
    }

    /// Runs one pass for `trigger` and returns when it, and any pass folded into it, has finished.
    func run(_ trigger: Trigger) async {
        if let running = inFlight {
            rerunRequested = true
            rerunHealth = rerunHealth || trigger.syncsHealth
            await running.value
            return
        }
        let task = Task { @MainActor [self] in
            var healthWanted = trigger.syncsHealth
            repeat {
                rerunRequested = false
                rerunHealth = false
                await performPass(syncHealth: healthWanted)
                healthWanted = rerunHealth
            } while rerunRequested
            inFlight = nil          // no suspension between the loop check and this line
        }
        inFlight = task
        await task.value
    }

    // MARK: One pass

    private func performPass(syncHealth: Bool) async {
        guard let deps else { return }
        isSyncing = true
        defer { isSyncing = false; revision += 1 }

        let context = container.mainContext
        let plan = (try? context.fetch(FetchDescriptor<TrainingPlan>()))?.current

        // Services follow the active plan's zone.
        if let plan, installedTimeZone != plan.timeZoneIdentifier {
            let services = makeServices(plan.timeZoneIdentifier, deps.clock)
            deps.healthDataSource = services.health
            deps.energyAggregator = services.energy
            deps.missDetector = services.missDetector
            installedTimeZone = plan.timeZoneIdentifier
        }

        await deps.healthDataSource.refreshAuthorizationStatus()
        healthState = deps.healthDataSource.authorizationStatus

        if syncHealth, let plan, healthState == .authorizedOrUnknown {
            let service = HealthSyncService(
                modelContainer: container, health: deps.healthDataSource, energy: deps.energyAggregator,
                clock: deps.clock, missDetector: deps.missDetector, planTimeZoneIdentifier: plan.timeZoneIdentifier)
            lastSummary = await service.sync()
            lastSyncedAt = deps.clock.now
        }

        if let plan {
            let outcome = await WatchScheduleSync(exporter: deps.watchExporter, settings: deps.watchSettingsStore, clock: deps.clock)
                .reconcile(plan: plan, context: context)
            watchMessage = outcome.message
        }
    }
}
