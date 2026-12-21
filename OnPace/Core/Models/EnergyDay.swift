//
//  EnergyDay.swift
//  OnPace
//
//  SwiftData model for daily energy balance from HealthKit.
//

import Foundation
import SwiftData

@Model
final class EnergyDay {
    @Attribute(.unique) var date: Date  // Unique per local day
    var activeKcal: Double
    var basalKcal: Double
    var intakeKcal: Double?  // nil = no data (never 0)
    var intakeEntryCount: Int
    var intakeSourceBundleID: String?
    var proteinG: Double?
    var carbsG: Double?
    var fatG: Double?
    
    init(
        date: Date,
        activeKcal: Double,
        basalKcal: Double,
        intakeKcal: Double? = nil,
        intakeEntryCount: Int = 0,
        intakeSourceBundleID: String? = nil,
        proteinG: Double? = nil,
        carbsG: Double? = nil,
        fatG: Double? = nil
    ) {
        self.date = date
        self.activeKcal = activeKcal
        self.basalKcal = basalKcal
        self.intakeKcal = intakeKcal
        self.intakeEntryCount = intakeEntryCount
        self.intakeSourceBundleID = intakeSourceBundleID
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
    }
}
