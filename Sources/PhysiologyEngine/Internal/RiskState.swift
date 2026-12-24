//
//  RiskState.swift
//  AutonomicADHDMonitor
//
//  Risk state classification based on HRV deviation from baseline.
//  Used for internal detection and future notification logic.
//
//  Created on 1/28/26.
//

import Foundation

/// Risk state based on physiological deviation from baseline
///
/// Primarily driven by HRV (inverted - lower HRV = higher risk).
/// HR elevation without movement can increase severity.
nonisolated enum RiskState: String, Codable, CaseIterable {
    case green = "Green"
    case yellow = "Yellow"
    case orange = "Orange"
    case red = "Red"
    
    /// User-facing description
    var displayText: String {
        switch self {
        case .green:
            return "Calm"
        case .yellow:
            return "Mild Load"
        case .orange:
            return "Moderate Load"
        case .red:
            return "Overloaded"
        }
    }
    
    
    /// SF Symbol icon for this state
    var icon: String {
        switch self {
        case .green:
            return "checkmark"
        case .yellow:
            return "exclamationmark"
        case .orange:
            return "exclamationmark.triangle.fill"
        case .red:
            return "exclamationmark.triangle.fill"
        }
    }
    
    
    /// Severity level (0-3)
    var severity: Int {
        switch self {
        case .green: return 0
        case .yellow: return 1
        case .orange: return 2
        case .red: return 3
        }
    }
}

/// Context for risk calculation
nonisolated struct RiskContext: Equatable, Codable {
    // Current values
    let currentHR: Double
    let currentHRV: Double
    
    // Baseline values
    let baselineHR: Double
    let baselineHRV: Double
    let stdHR: Double
    let stdHRV: Double
    
    // Z-scores
    let zHR: Double
    let zHRV: Double
    
    // Trend slopes
    let hrvSlope: Double
    let hrSlope: Double
    
    // Voting components (0.0-1.0)
    let hrvDeviation: Double
    let hrDeviation: Double
    let trendFactor: Double
    let timeWeight: Double
    
    // Weighted contributions to final riskScore (actual vote values used by engine)
    let baseLoadContribution: Double  // 0.6 * baseLoadScore
    let trendContribution: Double     // 0.2 * trendFactor
    let timeContribution: Double      // 0.2 * timeWeight
    
    // Multi-signal physiological load scores (0.0-1.0)
    let sleepScore: Double
    let rhrScore: Double
    let walkingHRScore: Double
    let elevatedHRScore: Double
    
    // Strain memory (minutes of accumulated load)
    let strainScore: Double
    
    // Recovery tracking
    let didRecoverFromStrainToday: Bool
    
    // Final score
    let riskScore: Double
    let deviationDuration: TimeInterval
    
    // Context
    let timeSegment: String
    let activityState: String
    let timestamp: Date
}


/// Immutable, value-only event snapshot supplied to the existing single writer.
/// No stored sample is changed and no medication class is inferred from names.
nonisolated struct ContextAllowanceEvent:Codable,Equatable,Sendable {
    let id:String,kind:String,medicationClass:String
    let timestamp:Date,availableAt:Date
    let windowHours:Double
    var deletedAt:Date? = nil
}
nonisolated struct ContextAllowanceObservation:Codable,Equatable,Sendable {
    struct Event:Codable,Equatable,Sendable {
        let id,kind,medicationClass:String
        let start,end,availableAt:Date
        let allowanceBPM:Double
    }
    let amountBPM:Double
    let sourceEventID:String?
    let windowStart:Date?,windowEnd:Date?
    let events:[Event]
}
nonisolated enum ContextAllowancePolicy {
    static let stimulantBPM=6.0
    static let caffeineBPM=0.0
    static let plateauShare=0.75
    static let caffeineContextHours=1.5
    static func observation(at now:Date,events:[ContextAllowanceEvent])->ContextAllowanceObservation {
        let active=events.sorted{$0.id<$1.id}.compactMap { e -> ContextAllowanceObservation.Event? in
            guard e.timestamp<=now,e.availableAt<=now,e.timestamp<=e.availableAt,
                  e.deletedAt.map({now<$0}) ?? true else{return nil}
            let hours=e.kind=="caffeine" ? caffeineContextHours:e.windowHours
            guard hours.isFinite,hours>0,hours<=12 else{return nil}
            let end=e.timestamp.addingTimeInterval(hours*3600)
            guard now<end else{return nil}
            let fraction=now.timeIntervalSince(e.timestamp)/(hours*3600)
            let taper=fraction<=plateauShare ? 1:max(0,(1-fraction)/(1-plateauShare))
            let amount=e.kind=="medication" && e.medicationClass=="stimulant" ? stimulantBPM*taper:caffeineBPM
            return .init(id:e.id,kind:e.kind,medicationClass:e.medicationClass,start:e.timestamp,end:end,availableAt:e.availableAt,allowanceBPM:amount)
        }
        let winner=active.filter{$0.allowanceBPM>0}.max {a,b in a.allowanceBPM==b.allowanceBPM ? a.id>b.id:a.allowanceBPM<b.allowanceBPM}
        return .init(amountBPM:winner?.allowanceBPM ?? 0,sourceEventID:winner?.id,windowStart:winner?.start,windowEnd:winner?.end,events:active)
    }
}

/// Explicit unavailable intervals, not inferred awake or Calm observations.
nonisolated struct SleepUnavailablePeriod:Codable,Equatable,Sendable {
    let start,end:Date
    let reason:String
}
