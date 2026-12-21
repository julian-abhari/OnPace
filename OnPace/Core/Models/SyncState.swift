//
//  SyncState.swift
//  OnPace
//
//  SwiftData model for HealthKit sync state.
//

import Foundation
import SwiftData

@Model
final class SyncState {
    @Attribute(.unique) var id: UUID = UUID()  // Singleton, always one record
    var syncAnchorBlobs: [String: Data]  // Type name -> HKQueryAnchor blob
    var lastFullBackfillAt: Date?
    
    init(
        syncAnchorBlobs: [String: Data] = [:],
        lastFullBackfillAt: Date? = nil
    ) {
        self.syncAnchorBlobs = syncAnchorBlobs
        self.lastFullBackfillAt = lastFullBackfillAt
    }
    
    /// Get anchor for a specific health data type.
    func anchor(forType type: String) -> Data? {
        syncAnchorBlobs[type]
    }
    
    /// Set anchor for a specific health data type.
    func setAnchor(_ anchor: Data, forType type: String) {
        syncAnchorBlobs[type] = anchor
    }
}
