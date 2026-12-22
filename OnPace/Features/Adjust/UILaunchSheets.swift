//
//  UILaunchSheets.swift
//  OnPace
//
//  DEBUG-only: opens a Group B sheet on launch for screenshots and UI checks (`-ui-sheet ...`, sample data).
//

import Foundation
import SwiftData

#if DEBUG
enum UILaunchSheets {
    @MainActor
    static func present(_ name: String, router: AppRouter, container: ModelContainer) {
        let context = container.mainContext
        // The sample plan is a rough 14-week shape whose later weeks are not guardrail-clean. Keep the first five
        // (clean) weeks so proposals can validate in screenshots.
        if let plan = (try? context.fetch(FetchDescriptor<TrainingPlan>()))?.first {
            let doomed = plan.weeks.filter { $0.index > 4 }
            plan.weeks.removeAll { $0.index > 4 }
            doomed.forEach { context.delete($0) }
            try? context.save()
        }
        let workouts = ((try? context.fetch(FetchDescriptor<TrainingPlan>()))?.first?.allWorkouts) ?? []
        switch name {
        case "planAdjust": router.present(.planAdjust)
        case "missedTwice":
            // Make the two latest past runs misses so the second-miss proposal shows.
            let today = PreviewData.today.date
            let past = workouts.filter { $0.date < today }
            for w in past.suffix(2) { w.status = .missed }
            try? context.save()
            if let last = past.last { router.present(.missedRun(workoutID: last.id)) }
        case "missedRun":
            if let w = workouts.last(where: { $0.status == .missed }) { router.present(.missedRun(workoutID: w.id)) }
        case "watchExport", "watchSheet":
            if let w = workouts.first(where: { $0.status == .planned }) { router.present(.watchExport(workoutID: w.id)) }
        default: break
        }
    }
}
#endif
