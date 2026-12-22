//
//  WatchSendModel.swift
//  OnPace
//
//  Send to Watch (SCREENS C1, HEALTHKIT_WORKOUTKIT §7): one small state machine used by Today and Workout Detail.
//  Validate first (hard rule 11), schedule through `WatchExporting`, then show success, or an error with
//  Retry and, when scheduling could not happen, the system preview-sheet fallback (group B's `watchExport` sheet).
//

import Foundation
import Observation

@MainActor @Observable
final class WatchSendModel {
    enum State: Equatable {
        case idle
        case sending
        /// Scheduled. `droppedAlerts` must be shown in the app (targets that did not become watch alerts).
        case sent(workoutName: String, droppedAlerts: [DroppedAlert])
        /// Scheduling failed. `canPreview` = the preview-sheet fallback is allowed (never for an invalid workout).
        case failed(message: String, canPreview: Bool)
    }

    private(set) var state: State = .idle
    private let exporter: any WatchExporting

    init(exporter: any WatchExporting) { self.exporter = exporter }

    var isSending: Bool { state == .sending }

    var isSent: Bool { if case .sent = state { true } else { false } }

    /// Sends one workout. Returns the raw result so the caller can write `watchScheduledAt` on success.
    @discardableResult
    func send(spec: WorkoutSpec?, workoutID: UUID, day: CalendarDay, name: String) async -> WatchExportResult? {
        guard !isSending else { return nil }
        guard let spec else {
            state = .failed(message: Strings.WatchSend.noStructure, canPreview: false)
            return .validationFailed(Strings.WatchSend.noStructure)
        }
        state = .sending
        let result = await exporter.scheduleWorkout(spec, workoutID: workoutID, on: day)
        switch result {
        case .scheduled(_, let dropped):
            state = .sent(workoutName: name, droppedAlerts: dropped)
        case .previewShown:
            state = .sent(workoutName: name, droppedAlerts: [])
        case .notAuthorized:
            state = .failed(message: Strings.WatchSend.notAuthorized, canPreview: result.shouldOfferPreview)
        case .validationFailed:
            state = .failed(message: Strings.WatchSend.invalid, canPreview: false)
        case .failed(let message):
            let unavailable = message == WatchExportResult.unavailableMessage
            state = .failed(message: unavailable ? Strings.WatchSend.unavailable : Strings.Workout.sendToWatchFailure,
                            canPreview: result.shouldOfferPreview)
        }
        return result
    }

    func reset() { state = .idle }
}
