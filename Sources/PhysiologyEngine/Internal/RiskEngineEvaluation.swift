//
//  RiskEngineEvaluation.swift
//  AutonomicADHDMonitor
//
//  Forensic log entry for every RiskEngine evaluation cycle
//  Captures state before/after smoothing for export analysis
//
//  Created on 2/4/26.
//

import Foundation
import SwiftData
import CryptoKit

/// Forensic log of RiskEngine evaluation cycle
/// 
/// Records what the engine computed vs. what was published to UI
/// Enables post-hoc analysis of state smoothing behavior
@Model
class RiskEngineEvaluation {
    #Index<RiskEngineEvaluation>([\.timestampEvaluation])
    var source:String? = nil
    var savedAt:Date? = nil
    var engineVersion:String? = nil
    var elevatedSleepHR:Bool? = nil
    var sleepCapUncappedState:String? = nil
    var auditData:Data? = nil
    var provenanceStatus:String? = nil

    nonisolated var isPublishedEvidence:Bool {source == "live" || source == "catchUp" || source == "reconstructed" || source == "repaired"}
    nonisolated var isValidationEvidence:Bool {source == "live" || source == "catchUp"}

    
    /// Unique identifier
    var id: UUID
    
    /// Exact timestamp of this evaluation tick
    @Attribute(.unique) var timestampEvaluation: Date
    
    /// Current HRV value used
    var currentHRV: Double
    
    /// Current HR value used
    var currentHR: Double
    
    /// Z-score for HRV
    var zHRV: Double
    
    /// Z-score for HR
    var zHR: Double
    
    /// Final numeric risk score (0.0-1.0)
    var riskScore: Double
    
    /// Deviation duration in seconds
    var deviationDuration: TimeInterval
    
    /// Time segment (Morning/Midday/Evening/Night)
    var timeSegment: String
    
    /// State BEFORE smoothing (what engine computed)
    var computedState: String
    
    /// State AFTER smoothing (what was published to UI)
    var publishedState: String
    
    /// Whether engine attempted to change state (before smoothing)
    var stateChangeAttempted: Bool
    
    /// Whether state actually changed in UI (after smoothing)
    var stateChangeCommitted: Bool
    
    /// Whether HRV was considered stale (blocking recovery)
    var hrvIsStale: Bool
    
    /// HRV deviation component (0.0-1.0)
    var hrvDeviation: Double
    
    /// HR deviation component (0.0-1.0)
    var hrDeviation: Double
    
    /// Trend factor component (0.0-1.0)
    var trendFactor: Double
    
    /// Time weight component (0.0-1.0)
    var timeWeight: Double
    
    init(
        timestampEvaluation: Date,
        currentHRV: Double,
        currentHR: Double,
        zHRV: Double,
        zHR: Double,
        riskScore: Double,
        deviationDuration: TimeInterval,
        timeSegment: String,
        computedState: String,
        publishedState: String,
        stateChangeAttempted: Bool,
        stateChangeCommitted: Bool,
        hrvIsStale: Bool,
        hrvDeviation: Double,
        hrDeviation: Double,
        trendFactor: Double,
        timeWeight: Double
    ) {
        self.id = UUID()
        self.timestampEvaluation = timestampEvaluation
        self.currentHRV = currentHRV
        self.currentHR = currentHR
        self.zHRV = zHRV
        self.zHR = zHR
        self.riskScore = riskScore
        self.deviationDuration = deviationDuration
        self.timeSegment = timeSegment
        self.computedState = computedState
        self.publishedState = publishedState
        self.stateChangeAttempted = stateChangeAttempted
        self.stateChangeCommitted = stateChangeCommitted
        self.hrvIsStale = hrvIsStale
        self.hrvDeviation = hrvDeviation
        self.hrDeviation = hrDeviation
        self.trendFactor = trendFactor
        self.timeWeight = timeWeight
    }
}

/// Atomic, local evidence of the historical presentation replaced by a sleep rewind.
/// Related to the existing state so every container infers this model; no second store.
@Model final class SleepHistoryRepair {
    var id:UUID
    var observedAt:Date
    var start:Date
    var end:Date
    var checkpointAt:Date
    var engineVersion:String
    var originalSnapshots:Data
    var originalEvaluations:Data
    var repairedTicks:Data
    init(observedAt:Date,start:Date,end:Date,checkpointAt:Date,engineVersion:String,originalSnapshots:Data,originalEvaluations:Data,repairedTicks:Data) {
        id=UUID();self.observedAt=observedAt;self.start=start;self.end=end;self.checkpointAt=checkpointAt
        self.engineVersion=engineVersion;self.originalSnapshots=originalSnapshots
        self.originalEvaluations=originalEvaluations;self.repairedTicks=repairedTicks
    }
    struct Point:Codable {
        let time:Date,state:String,strain:Double?,source:String?,engineVersion:String?
        var auditData:Data? = nil
    }
}


/// Decision-time values only. Never read back into the engine's decision state.
nonisolated struct EvaluationAudit:Codable {
    struct Baseline:Codable {
        let id,segment:String
        let version:String?
        let hr,hrSpread,hrv,hrvSpread:Double?
        let updatedAt:Date
        let sampleCount:Int
        init(_ b:BaselineSegment) {
            id=b.id;segment=b.timeSegment;version=b.calculationVersion
            hr=b.meanHR.isFinite ? b.meanHR:nil;hrSpread=b.stdHR.isFinite ? b.stdHR:nil
            hrv=b.meanHRV.isFinite ? b.meanHRV:nil;hrvSpread=b.stdHRV.isFinite ? b.stdHRV:nil
            updatedAt=b.lastUpdated;sampleCount=b.sampleCount
        }
    }
    var version=1
    let selectedBaselineID:String
    let baselines:[Baseline]
    let engineMode:String,hrCount:Int,hrvCount:Int
    let lastHRAt:Date?,lastHRVAt:Date?,inputArrivalAt:Date?
    let inputArrivalScope:String
    let activitySource:String,activityState:String,contextObservedAt:Date?,sleepContext:String
    let strainBefore:Double,strainAfter:Double,decayApplied:Bool
    let seedCheckpointID:String?,seedCheckpointThrough:Date?
    var contextAllowance:ContextAllowanceObservation? = nil
    var sleepFallbackReason:String? = nil
    var checkpointID:String? = nil
    var checkpointThrough:Date? = nil
    var checkpointScope:String="not_in_a_committed_chunk"
    static func decode(_ data:Data?)->Self? {data.flatMap{try? JSONDecoder().decode(Self.self,from:$0)}}
    func encode()->Data? {let e=JSONEncoder();e.outputFormatting=[.sortedKeys];return try? e.encode(self)}
    /// Runtime checkpoints are JSON; key ordering is not semantic identity.
    static func checkpointID(_ data:Data)->String {
        let canonical=(try? JSONSerialization.jsonObject(with:data)).flatMap{try? JSONSerialization.data(withJSONObject:$0,options:[.sortedKeys])} ?? data
        return "sha256-json-v1:"+SHA256.hash(data:canonical).map{String(format:"%02x",$0)}.joined()
    }
}
