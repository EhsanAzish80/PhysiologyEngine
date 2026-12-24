//
//  RiskSnapshot.swift
//  AutonomicADHDMonitor
//
//  Lightweight historical record of computed risk state at a specific moment.
//  Persisted every evaluation cycle to enable accurate chart visualization.
//
//  Created on 2/4/26.
//

import Foundation
import SwiftData

/// Historical snapshot of computed risk state
/// Stored every evaluation cycle (~30s) to enable accurate retrospective visualization
@Model
final class RiskSnapshot {
    #Index<RiskSnapshot>([\.timestamp])
    var catchUp: Bool? = nil
    var engineVersion: String? = nil
    var publishedState:String? = nil
    @Attribute(.unique) var timestamp: Date
    var riskState: String  // RiskState.rawValue
    var strainScore: Double
    var zHRV: Double
    var zHR: Double
    
    init(
        timestamp: Date,
        riskState: String,
        strainScore: Double,
        zHRV: Double,
        zHR: Double,
        catchUp: Bool? = nil, engineVersion: String? = nil, publishedState:String? = nil
    ) {
        self.catchUp=catchUp; self.engineVersion=engineVersion;self.publishedState=publishedState
        self.timestamp = timestamp
        self.riskState = riskState
        self.strainScore = strainScore
        self.zHRV = zHRV
        self.zHR = zHR
    }
}
