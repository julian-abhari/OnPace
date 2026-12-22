//
//  WatchExportViewModelTests.swift
//  OnPaceTests
//
//  HEALTHKIT_WORKOUTKIT §7: success only when scheduled; unavailable/not authorized are failures that offer the
//  preview; an invalid spec is never previewed or sent (hard rule 11).
//

import XCTest
import SwiftData
@testable import OnPace

@MainActor
final class WatchExportViewModelTests: XCTestCase {
    typealias F = AdjustmentFixtures
    var context: ModelContext!
    var deps: DependencyContainer!
    var watch: MockWatchExporter!
    var layout: F.Layout!

    override func setUp() async throws {
        context = ModelContext(try ModelContainerFactory.makeInMemoryContainer())
        deps = DependencyContainer.mock()
        watch = MockWatchExporter()
        deps.watchExporter = watch
        deps.clock = MockClock(referenceDate: F.today.date)
        layout = F.layout()
        _ = F.materialize(layout, in: context)
    }

    private func vm() -> WatchExportViewModel {
        let vm = WatchExportViewModel(workoutID: layout.id(week: 2, slot: 0), context: context, deps: deps)
        vm.load()
        return vm
    }

    func testSendSchedulesAndRecordsBookkeeping() async throws {
        let screen = vm()
        XCTAssertEqual(screen.state, .ready)
        await screen.send()
        XCTAssertEqual(screen.state, .sent(droppedAlerts: 0))
        XCTAssertEqual(watch.scheduledWorkouts[layout.id(week: 2, slot: 0)]?.day, F.today)
        let w = try XCTUnwrap(try context.fetch(FetchDescriptor<PlannedWorkout>()).first { $0.id == layout.id(week: 2, slot: 0) })
        XCTAssertNotNil(w.watchScheduledAt)
    }

    func testNotAuthorizedOffersPreviewAndIsNotSuccess() async {
        watch.resultOverride = .notAuthorized
        let screen = vm()
        await screen.send()
        XCTAssertEqual(screen.state, .notAuthorized)
        XCTAssertTrue(screen.offersPreview)
        XCTAssertTrue(screen.previewAvailable)
    }

    func testUnavailableIsAFailureNeverSent() async {
        watch.resultOverride = .failed(WatchExportResult.unavailableMessage)
        let screen = vm()
        await screen.send()
        XCTAssertEqual(screen.state, .unavailable)
        XCTAssertTrue(screen.offersPreview)
    }

    func testValidationFailureNeverOffersPreview() async {
        watch.resultOverride = .validationFailed("bad")
        let screen = vm()
        await screen.send()
        XCTAssertEqual(screen.state, .invalid)
        XCTAssertFalse(screen.offersPreview)
    }

    func testMissingSpecIsInvalidAndPreviewRefused() throws {
        let w = try XCTUnwrap(try context.fetch(FetchDescriptor<PlannedWorkout>()).first { $0.id == layout.id(week: 2, slot: 0) })
        w.specJSON = Data()
        let screen = vm()
        XCTAssertEqual(screen.state, .invalid)
        screen.openPreview()
        XCTAssertFalse(screen.showPreview)
    }

    func testUnknownWorkoutIsNotFound() {
        let screen = WatchExportViewModel(workoutID: UUID(), context: context, deps: deps)
        screen.load()
        XCTAssertEqual(screen.state, .notFound)
    }
}
