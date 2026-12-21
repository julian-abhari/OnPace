//
//  BodyMassSample.swift
//  OnPace
//
//  SwiftData model for body weight samples from HealthKit.
//

import Foundation
import SwiftData

@Model
final class BodyMassSample {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var hkUUID: UUID
    var date: Date
    var kg: Double
    var sourceBundleID: String?
    
    init(
        id: UUID = UUID(),
        hkUUID: UUID,
        date: Date,
        kg: Double,
        sourceBundleID: String? = nil
    ) {
        self.id = id
        self.hkUUID = hkUUID
        self.date = date
        self.kg = kg
        self.sourceBundleID = sourceBundleID
    }
}
