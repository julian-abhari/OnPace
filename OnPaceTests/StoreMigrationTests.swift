//
//  StoreMigrationTests.swift
//  OnPaceTests
//
//  CompletedRun gained two attributes with declared defaults (`userUnmatched`, `adjacentPromptDeclined`). SwiftData
//  migrates such additive changes automatically (lightweight). This opens an on-disk store written with the previous
//  shape of the entity and checks the old row survives with both flags false.
//

import XCTest
import SwiftData
@testable import OnPace

/// `CompletedRun` as it was before the two flags (same entity name, same stored properties).
private enum PreviousShape {
    @Model
    final class CompletedRun {
        @Attribute(.unique) var id: UUID
        @Attribute(.unique) var hkWorkoutUUID: UUID
        var startDate: Date
        var endDate: Date
        var durationSeconds: Double
        var distanceMeters: Double
        var avgPaceSecPerKm: Double
        var avgHeartRate: Double?
        var activeEnergyKcal: Double?
        var sourceBundleID: String?
        var isIndoor: Bool
        var matchedPlannedWorkoutID: UUID?
        var effortClass: EffortClass?
        var coachComment: String?

        init(id: UUID, hkWorkoutUUID: UUID, startDate: Date, meters: Double) {
            self.id = id; self.hkWorkoutUUID = hkWorkoutUUID; self.startDate = startDate
            self.endDate = startDate.addingTimeInterval(1_800); self.durationSeconds = 1_800
            self.distanceMeters = meters; self.avgPaceSecPerKm = 360; self.isIndoor = false
        }
    }
}

final class StoreMigrationTests: XCTestCase {
    func testExistingRunsKeepTheirDataAndGetFalseFlags() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("store.sqlite")
        let runID = UUID(), hkID = UUID()

        do {
            let old = try ModelContainer(for: Schema([PreviousShape.CompletedRun.self]),
                                         configurations: [ModelConfiguration(schema: Schema([PreviousShape.CompletedRun.self]), url: url)])
            let context = ModelContext(old)
            context.insert(PreviousShape.CompletedRun(id: runID, hkWorkoutUUID: hkID, startDate: Date(timeIntervalSince1970: 1_700_000_000), meters: 8_000))
            try context.save()
        }

        let schema = Schema([CompletedRun.self])
        let new = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        let rows = try ModelContext(new).fetch(FetchDescriptor<CompletedRun>())
        XCTAssertEqual(rows.count, 1)
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(row.id, runID)
        XCTAssertEqual(row.hkWorkoutUUID, hkID)
        XCTAssertEqual(row.distanceMeters, 8_000)
        XCTAssertFalse(row.userUnmatched)
        XCTAssertFalse(row.adjacentPromptDeclined)
    }
}
