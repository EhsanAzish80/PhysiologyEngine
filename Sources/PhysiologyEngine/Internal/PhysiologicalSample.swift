//
//  PhysiologicalSample.swift
//  PhysiologyEngine
//
//  Created by Ehsan Azish on 1/26/2026.
//  GitHub: github.com/ehsanazish80
//  Website: 3nsofts.com
//
//  SwiftData model for physiological samples from Apple Watch
//

import Foundation
import SwiftData

/// SwiftData model representing a single physiological sample point
/// Stores heart rate, HRV, motion state, monitoring session flag, and timestamp
/// Configured for future CloudKit synchronization
@Model
final class PhysiologicalSample {
    /// Unique identifier for the sample
    var id: UUID
    
    /// When the sample was recorded
    @Attribute(.unique) var timestamp: Date
    
    /// Heart rate in beats per minute (BPM)
    var heartRate: Double?
    
    /// Heart rate variability - raw SDNN value in milliseconds
    var hrv: Double?
    
    /// Whether the user was moving when sample was taken
    var isMoving: Bool?
    
    /// Whether sample was collected during active monitoring session
    /// true = during HKWorkoutSession (reliable real-time quality)
    /// false = from background fetch/observers (baseline quality)
    var isInMonitoringSession: Bool?
    
    /// Optional source identifier (e.g., "AppleWatch")
    var source: String?
    /// Actual receipt of the latest accepted fact; legacy/replay unknown stays nil.
    var arrivedAt:Date? = nil
    
    /// Initialize a new physiological sample
    /// - Parameters:
    ///   - timestamp: When the sample was recorded
    ///   - heartRate: Heart rate in BPM
    ///   - hrv: raw HRV SDNN value in ms
    ///   - isMoving: Motion state at time of sample
    ///   - isInMonitoringSession: Whether from active monitoring session
    ///   - source: Optional source identifier
    init(
        timestamp: Date,
        heartRate: Double?,
        hrv: Double?,
        isMoving: Bool? = nil,
        isInMonitoringSession: Bool? = false,
        source: String? = "AppleWatch"
    ) {
        self.id = UUID()
        self.timestamp = timestamp
        self.heartRate = heartRate
        self.hrv = hrv
        self.isMoving = isMoving
        self.isInMonitoringSession = isInMonitoringSession
        self.source = source
    }
}

// MARK: - Query Helpers
extension PhysiologicalSample {
    /// Descriptor for fetching samples sorted by timestamp descending
    static var recentSamplesDescriptor: FetchDescriptor<PhysiologicalSample> {
        var descriptor = FetchDescriptor<PhysiologicalSample>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 20
        return descriptor
    }
    
    /// Descriptor for fetching samples within a date range
    static func samplesInRange(_ start: Date, _ end: Date) -> FetchDescriptor<PhysiologicalSample> {
        let predicate = #Predicate<PhysiologicalSample> { sample in
            sample.timestamp >= start && sample.timestamp <= end
        }
        return FetchDescriptor<PhysiologicalSample>(
            predicate: predicate,
            sortBy: [SortDescriptor(\.timestamp, order: .forward)]
        )
    }
}
