//
//  RiskEngineState.swift
//  AutonomicADHDMonitor
//
//  Persistent state for RiskEngine in SwiftData
//  Stores strain accumulation and related state that must survive app updates
//
//  Created on 2/6/26.
//

import Foundation
import SwiftData

/// Persistent state for RiskEngine
/// Single-record model - always update the same instance, never create multiple
@Model
final class RiskEngineState {
    
    /// Current accumulated strain in minutes
    var lastEvaluatedAt: Date? = nil
    var catchUpCheckpoint: Data? = nil
    var rewindArchive: Data? = nil
    var checkpointEngineVersion: String? = nil
    // Independent of decision engine version; nil is the pre-repair epoch zero.
    var persistenceRepairEpoch:Int? = nil
    var versionRepairStart: Date? = nil
    var versionRepairEnd: Date? = nil
    var versionRepairSource:String? = nil
    var evaluationReconstructionCompletedAt:Date? = nil
    var evaluationReconstructionLiveState:Data? = nil
    var evaluationReconstructionProgress:Data? = nil
    @Relationship(deleteRule:.cascade) var sleepHistoryRepairs:[SleepHistoryRepair]? = nil
    var strainScore: Double

    /// Optional for existing stores; independent from the published High override.
    var strainBandRawValue: String? = nil
    
    /// Timestamp of last strain update (for Δt calculation)
    var lastStrainUpdateTime: Date?
    
    /// Last persisted risk state
    var currentRiskState: String
    
    /// Timestamp when state was last persisted
    var lastStateTimestamp: Date
    
    /// Last HRV timestamp (for staleness tracking)
    var lastHRVTimestamp: Date?
    
    /// Recovery tracking flag
    var didRecoverFromStrainToday: Bool
    
    /// Last recovery reset date (for daily reset)
    var lastRecoveryResetDate: Date?
    
    /// Record creation timestamp
    var createdAt: Date
    
    /// Record last update timestamp
    var updatedAt: Date
    
    init(
        strainScore: Double = 0.0,
        lastStrainUpdateTime: Date? = nil,
        currentRiskState: String = "Green",
        lastStateTimestamp: Date = Date(),
        lastHRVTimestamp: Date? = nil,
        didRecoverFromStrainToday: Bool = false,
        lastRecoveryResetDate: Date? = nil
    ) {
        self.strainScore = strainScore
        self.lastStrainUpdateTime = lastStrainUpdateTime
        self.currentRiskState = currentRiskState
        self.lastStateTimestamp = lastStateTimestamp
        self.lastHRVTimestamp = lastHRVTimestamp
        self.didRecoverFromStrainToday = didRecoverFromStrainToday
        self.lastRecoveryResetDate = lastRecoveryResetDate
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}
