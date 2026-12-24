//
//  SleepData.swift
//  AutonomicADHDMonitor
//
//  SwiftData model for persisted sleep data to avoid redundant HealthKit fetches.
//  Stores last night's sleep once per day.
//
//  Created on 1/31/26.
//

import Foundation
import SwiftData

/// Persisted sleep data - one record per night
@Model
class SleepData {
    /// Last observed asleep interval end for this retained night; not consumed by the engine.
    var end:Date? = nil
    var date: Date  // Start date of sleep period
    var totalSleepHours: Double
    var inBedHours: Double
    var deepSleepHours: Double?
    var remSleepHours: Double?
    var coreSleepHours: Double?
    var awakeHours: Double?
    var createdAt: Date  // When this record was saved
    
    init(
        date: Date,
        totalSleepHours: Double,
        inBedHours: Double,
        deepSleepHours: Double? = nil,
        remSleepHours: Double? = nil,
        coreSleepHours: Double? = nil,
        awakeHours: Double? = nil,
        end:Date? = nil
    ) {
        self.end=end
        self.date = date
        self.totalSleepHours = totalSleepHours
        self.inBedHours = inBedHours
        self.deepSleepHours = deepSleepHours
        self.remSleepHours = remSleepHours
        self.coreSleepHours = coreSleepHours
        self.awakeHours = awakeHours
        self.createdAt = Date()
    }
}

/// Pure metadata resolver. Callers pass asleep stages only, never awake/in-bed.
nonisolated enum SleepEndEvidence {
    struct Interval {let start:Date;let end:Date}
    static func end(nightStart:Date,intervals:[Interval],calendar:Calendar = .current)->Date? {
        guard let limit=calendar.date(byAdding:.hour,value:16,to:nightStart) else{return nil}
        return intervals.filter{$0.start < limit && $0.end > nightStart && $0.end > $0.start}
            .map{min($0.end,limit)}.max()
    }
}
