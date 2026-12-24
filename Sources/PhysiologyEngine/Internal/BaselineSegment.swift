//
//  BaselineSegment.swift
//  AutonomicADHDMonitor
//
//  Stores computed physiological baselines for a specific time-of-day and activity segment.
//  Used for personalized baseline modeling (Milestone 2).
//
//  Created on 1/28/26.
//

import Foundation
import SwiftData

/// Represents a computed baseline for a specific time-of-day and activity segment
///
/// Baselines are computed from the previous 28 complete days of PhysiologicalSample data.
/// New estimates store the median and scaled MAD in the original fields.
@Model
final class BaselineSegment {
    /// Time segment: "Morning", "Midday", "Evening", "Night"
    var calculationVersion:String? = nil
    var timeSegment: String
    
    /// Activity state: "Resting", "Active"
    var activityState: String
    
    /// Heart rate center (BPM)
    var meanHR: Double
    
    /// HRV center (milliseconds)
    var meanHRV: Double
    
    /// Spread of heart rate
    var stdHR: Double
    
    /// Spread of HRV
    var stdHRV: Double
    
    /// Number of samples used to compute this baseline
    var sampleCount: Int
    
    /// When this baseline was last updated
    var lastUpdated: Date
    
    /// Unique identifier for this segment
    @Attribute(.unique) var id: String
    
    init(
        timeSegment: String,
        activityState: String,
        meanHR: Double = 0.0,
        meanHRV: Double = 0.0,
        stdHR: Double = 0.0,
        stdHRV: Double = 0.0,
        sampleCount: Int = 0,
        lastUpdated: Date = Date()
    ) {
        self.timeSegment = timeSegment
        self.activityState = activityState
        self.meanHR = meanHR
        self.meanHRV = meanHRV
        self.stdHR = stdHR
        self.stdHRV = stdHRV
        self.sampleCount = sampleCount
        self.lastUpdated = lastUpdated
        self.id = "\(timeSegment)_\(activityState)"
    }
}

// MARK: - Time Segment Helpers

extension BaselineSegment {
    /// Time-of-day segments
    enum TimeSegment: String, CaseIterable {
        case morning = "Morning"    // 06:00–12:00
        case midday = "Midday"      // 12:01–18:00
        case evening = "Evening"    // 18:01–24:00
        case night = "Night"        // 00:01–06:00
        
        /// Get time segment for a given date
        static func segment(for date: Date) -> TimeSegment {
            let calendar = Calendar.current
            let hour = calendar.component(.hour, from: date)
            
            switch hour {
            case 6..<12:
                return .morning
            case 12..<18:
                return .midday
            case 18..<24:
                return .evening
            default: // 0..<6
                return .night
            }
        }
    }
    
    /// Activity state segments
    enum ActivityState: String, CaseIterable {
        case resting = "Resting"    // isMoving == false or nil
        case active = "Active"      // isMoving == true
        
        /// Get activity state from sample
        static func state(isMoving: Bool?) -> ActivityState {
            return (isMoving == true) ? .active : .resting
        }
    }
}
