//
//  LaunchScenarios.swift
//  OnPace
//
//  DEBUG-only helpers behind the `-ui-generated-plan`, `-ui-open-workout`, `-ui-sheet`, `-ui-builder-step` launch
//  arguments (screenshots and UI tests). Release builds ignore them.
//

import Foundation
import SwiftData

enum LaunchScenarios {
    @MainActor
    static func apply(_ launch: LaunchOptions, router: AppRouter, container: ModelContainer, dependencies: DependencyContainer) {
        #if DEBUG
        guard launch.scenario != nil else { return }
        let context = container.mainContext
        if launch.healthUndetermined { (dependencies.healthDataSource as? MockHealthDataSource)?.authorizationStatus = .notDetermined }
        if launch.generatedPlan {
            let model = PlanSetupModel(mode: .onboarding, now: dependencies.clock.now, timeZoneIdentifier: PreviewData.timeZoneIdentifier)
            model.selectRace(.halfMarathon)
            model.toggleFocus(.getFaster)
            model.setDays(4)
            model.weeklyMeters = 24_000
            model.regenerate()
            model.commit(into: context)
        }
        if let kind = launch.openWorkout {
            let plans = (try? context.fetch(FetchDescriptor<TrainingPlan>())) ?? []
            let today = CalendarDay(date: dependencies.clock.now, timeZoneIdentifier: PreviewData.timeZoneIdentifier)
            if let plan = plans.current {
                let workout = kind == "quality"
                    ? plan.allWorkouts.first { $0.type.isHardSession && !CalendarDay(date: $0.date, timeZoneIdentifier: plan.timeZoneIdentifier).isBefore(today) }
                    : plan.workout(on: today)
                if let workout { router.push(.workoutDetail(id: workout.id), in: .today) }
            }
        }
        switch launch.sheet {
        case "planBuilder": router.present(.planBuilder)
        default: break
        }
        #endif
    }

    /// Step the builder starts on (DEBUG launch argument), with a half marathon preselected past the goals step.
    @MainActor
    static func configure(_ model: PlanSetupModel) {
        #if DEBUG
        guard let step = LaunchOptions.current.builderStep else { return }
        if step != "goals" { model.selectRace(.halfMarathon); model.setDays(4); model.weeklyMeters = 24_000 }
        if step != "goals" { model.next() }
        if step == "permissions" || step == "preview" { model.next() }
        if step == "preview" && model.step == .permissions { model.next() }
        #endif
    }
}

extension LaunchScenarios {
    /// Builder sheet shows the permissions step only when asked for it at launch (DEBUG), so screenshots can reach it.
    static var builderMode: PlanSetupModel.Mode {
        #if DEBUG
        LaunchOptions.current.builderStep == "permissions" ? .onboarding : .builder
        #else
        .builder
        #endif
    }
}
