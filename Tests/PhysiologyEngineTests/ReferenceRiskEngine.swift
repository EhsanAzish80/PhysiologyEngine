// Test-only frozen source oracle; identifiers renamed to coexist. No formulas changed.
@testable import PhysiologyEngine
//
//  ReferenceRiskEngine.swift
//  AutonomicADHDMonitor
//
//  Real-time risk assessment engine combining recent physiology with baseline.
//  Computes deviation (z-scores) and determines risk state.
//
//  ⚠️ CRITICAL DESIGN PRINCIPLE ⚠️
//  TIME PASSING IS NOT PROOF OF RECOVERY. ONLY A NEW HRV SAMPLE IS.
//
//  This engine implements persistent voting with freshness decay:
//  - Voting components persist indefinitely (never reset to zero)
//  - As HRV data ages, voting strength decays gradually
//  - State can WORSEN with stale data (HR trends, time weight)
//  - State CANNOT IMPROVE without fresh HRV (< 20 minutes old)
//  - After 10 minutes of no data, freshness decay is applied
//  - Voting never disappears completely (minimum 15% strength)
//
//  Created on 1/28/26.
//  Updated on 1/29/26: Added freshness decay and persistent voting
//

import Foundation
import SwiftData
import OSLog
import Combine

// MARK: - Forensic Audit Snapshot

/// Captures EXACT decision variables at evaluation time for forensic reconstruction
/// Used by ResearchDataExporter to generate audit-grade CSV logs
nonisolated struct ReferenceRiskDecisionSnapshot {
    var contextAllowance:ContextAllowanceObservation? = nil
    let timestamp: Date
    let engineMode: String              // "A" or "B"
    let hrvIsFresh: Bool
    let hrvAgeMinutes: Double
    let hrCountInWindow: Int
    let hrvCountInWindow: Int
    let sleepPresent: Bool
    
    let loadScoreUsed: Double
    let strainBefore: Double
    let strainAfter: Double
    let deltaMinutes: Double
    let decayApplied: Bool
    
    let zHR_used: Double?
    let zHRV_used: Double?
    let avgHR: Double?
    let avgHRV: Double?
    
    let overrideReason: String          // "none", "extremeZHR", "extremeZHRV", etc.
    let statePreSmoothing: String
    let statePostSmoothing: String
    
    let lastHRTimestamp: Date?
    let lastHRVTimestamp: Date?
    let lastSleepTimestamp: Date?
    
    let activityContext: String
    let activityUnknown: Bool
    let decisionFlags: String           // Pipe-separated flags
    
    let riskScore: Double
    let deviationDuration: Double
    let timeSegment: String
    let hrvDeviation: Double
    let hrDeviation: Double
    let trendFactor: Double
    let timeWeight: Double
}

// MARK: - Monitoring Mode

/// Monitoring mode for freeze frame behavior
/// - active: Live monitoring with fresh HR samples
/// - paused: Monitoring frozen due to stale/missing HR data
nonisolated enum ReferenceMonitoringMode {
    case active
    case paused
}

/// Engine for computing real-time risk state based on formal weighted z-score model
///
/// Uses four independent components with continuous normalization:
/// 1. HRV_deviation (40%): abs(zHRV) / 3.0, clamped to [0.0, 1.0]
/// 2. HR_deviation (20%): abs(zHR) / 3.0, clamped to [0.0, 1.0]
/// 3. Trend_factor (20%): Worsening condition over time (discrete)
/// 4. Time_weight (20%): Sustained deviation duration (discrete)
///
/// RiskScore = 0.4×HRV + 0.2×HR + 0.2×Trend + 0.2×Time
/// All factors vote together; no single factor can trigger state change.
nonisolated class ReferenceRiskEngine: ObservableObject {
    
    // MARK: - Published State
    
    @Published var currentRiskState: RiskState = .green
    @Published var currentContext: RiskContext?
    @Published var currentRiskScore: Double = 0.0
    @Published var hrvDeviation: Double = 0.0
    @Published var hrDeviation: Double = 0.0
    @Published var trendFactor: Double = 0.0
    @Published var timeWeight: Double = 0.0
    
    /// Engine readiness flag - set to true after first complete evaluation
    /// Prevents UI from showing incorrect initial state before data is loaded
    @Published var isReady: Bool = false
    
    // MARK: - Monitoring Mode State (Freeze Frame)
    
    /// Current monitoring mode (active or paused)
    @Published var monitoringMode: ReferenceMonitoringMode = .active
    
    /// Frozen state when monitoring is paused
    private var frozenRiskState: RiskState?
    
    /// Frozen context when monitoring is paused
    private var frozenContext: RiskContext?
    
    /// Timestamp of last live HR signal
    private var lastLiveSignalTimestamp: Date?
    
    /// Timestamp of last active update (for incremental time accumulation)
    private var lastActiveUpdateTimestamp: Date?
    
    /// Accumulated deviation duration (incremental, only increases when active)
    private var accumulatedDeviationDuration: TimeInterval = 0
    
    /// Signal gap window for pause detection (20 minutes)
    private let signalGapWindow: TimeInterval = 20 * 60  // 20 minutes
    
    // MARK: - Properties
    
    var asleepHistory:SleepIntervalHistory? = nil
    private var sleepStrainRelease = ReferenceSleepStrainReleasePolicy()
    private(set) var elevatedSleepHR=false
    private(set) var sleepCapUncappedState:RiskState? = nil
    private func boundSleepEpisode(_ state:RiskState,fresh:Bool,zHRV:Double)->RiskState {
        guard fallbackReason==nil,EngineFeatureFlags.sleepEpisodeCap,asleepHistory?.isInSleepEpisode(at:now()) == true,
              !(fresh && zHRV.isFinite && zHRV < -3),state == .orange || state == .red else{return state}
        elevatedSleepHR=true
        if sleepCapUncappedState != .red {sleepCapUncappedState=state}
        return .yellow
    }
    var sleepUnavailableReason:String? = nil
    var sleepUnavailablePeriods:[SleepUnavailablePeriod]=[]
    private var fallbackDay:Date?
    private var fallbackBaselines:[String:BaselineSegment]=[:]
    private var fallbackReason:String? {
        if let sleepUnavailableReason {return sleepUnavailableReason}
        if asleepHistory==nil {return "sleep_context_not_available"}
        return sleepUnavailablePeriods.first{$0.start<=now() && now()<$0.end}?.reason
    }
    private func assessmentSegment(at date:Date)->String {
        if fallbackReason != nil {return BaselineSegment.TimeSegment.segment(for:date).rawValue}
        return asleepHistory?.baselineSegment(at:date) ?? BaselineSegment.TimeSegment.segment(for:date).rawValue
    }
    /// Same legacy robust method/rest filtering/minima, prior completed days only.
    /// Compute once per calendar day only while fallback is actually required.
    private func prepareLegacyFallback() async {
        guard fallbackReason != nil else{return}
        let calendar=Calendar.current,day=calendar.startOfDay(for:now())
        guard fallbackDay != day else{return};fallbackDay=day;fallbackBaselines=[:]
        let start=calendar.date(byAdding:.day,value:-28,to:day)!
        let rows=readSamples(since:start,requireHR:false).filter{$0.timestamp<day}
        var groups:[String:[PhysiologicalSample]]=[:]
        for row in rows {
            guard await activityProvider(row.timestamp) == .stationary else{continue}
            groups[BaselineSegment.TimeSegment.segment(for:row.timestamp).rawValue,default:[]].append(row)
        }
        for (name,rows) in groups {
            let valid=rows.filter{AssessmentEvidence.isValidReading($0.heartRate) || AssessmentEvidence.isValidReading($0.hrv)}
            let hr=valid.compactMap(\.heartRate).filter{AssessmentEvidence.isValidReading($0)}
            let hrv=valid.compactMap(\.hrv).filter{AssessmentEvidence.isValidReading($0)}
            guard hr.count>=20,hrv.count>=3,Set(valid.map{calendar.startOfDay(for:$0.timestamp)}).count>=3 else{continue}
            let h=SleepAwareBaselinePolicy.robust(hr,floor:3),v=SleepAwareBaselinePolicy.robust(hrv,floor:5)
            let b=BaselineSegment(timeSegment:name,activityState:"Resting",meanHR:h.0,meanHRV:v.0,stdHR:h.1,stdHRV:v.1,sampleCount:hr.count,lastUpdated:day)
            b.calculationVersion="legacy-clock-fallback-v1";fallbackBaselines[name+"_Resting"]=b
        }
        // Valid legacy rows may predate retained training samples. Never relabel
        // a sleep-aware row as legacy, and never use a future baseline refresh.
        for b in historicalInputs?.baselines ?? [] where b.calculationVersion==nil && b.lastUpdated>=start && b.lastUpdated<=now() && b.sampleCount>=20 {
            if fallbackBaselines[b.id]==nil {fallbackBaselines[b.id]=b}
        }
    }
    var contextEvents:[ContextAllowanceEvent]=[]
    private var tickContextAllowance:ContextAllowanceObservation? = nil
    private func loadZHR(_ raw:Double,baseline:BaselineSegment,amount:Double)->Double {
        guard amount>0 else{return raw}
        let delta=SignalStandardization.zScore(value:baseline.meanHR+amount,mean:baseline.meanHR,spread:baseline.stdHR,signal:.heartRate) ?? 0
        return raw-delta
    }
    var activityEvidenceSource="unspecified"
    var contextObservedAt:Date? = nil
    var auditSeedCheckpointID:String? = nil
    var auditSeedCheckpointThrough:Date? = nil
    private var tickDecayApplied=false
    var historicalInputs: HistoricalReadCache? { didSet { rollingWindow.historicalSamples=historicalInputs } }
    var deferModelWrites = false
    var persistEvaluations = true
    var persistSnapshots = true
    var evaluationSourceOverride:String? = nil
    private var evaluationCadenceLoaded=false
    private var lastEvaluationTime:Date?
    private var lastEvaluationPublished:String?
    private var lastEvaluationPreliminary:String?

    func seedEvaluationCadence(through date:Date) throws {
        var request=FetchDescriptor<RiskEngineEvaluation>(predicate:#Predicate{$0.timestampEvaluation <= date},sortBy:[SortDescriptor(\RiskEngineEvaluation.timestampEvaluation,order:.reverse)])
        request.fetchLimit=64
        var row:RiskEngineEvaluation?
        while row == nil {
            let batch=try modelContext.fetch(request)
            row=batch.first{$0.isPublishedEvidence}
            if row != nil || batch.count < 64 {break}
            request.fetchOffset = (request.fetchOffset ?? 0) + 64
        }
        lastEvaluationTime=row?.timestampEvaluation;lastEvaluationPublished=row?.publishedState;lastEvaluationPreliminary=row?.computedState
        evaluationCadenceLoaded=true
    }
    private func evaluationDue(at date:Date,published:String,preliminary:String)->Bool {
        if !evaluationCadenceLoaded {try? seedEvaluationCadence(through:Date(timeIntervalSinceReferenceDate:date.timeIntervalSinceReferenceDate.nextDown))}
        guard lastEvaluationTime == nil || published != lastEvaluationPublished || preliminary != lastEvaluationPreliminary || date.timeIntervalSince(lastEvaluationTime!) >= 300 else {return false}
        lastEvaluationTime=date;lastEvaluationPublished=published;lastEvaluationPreliminary=preliminary
        return true
    }
    var snapshotCadence: TimeInterval = 300
    private var lastSnapshotTime: Date?
    private var lastSnapshotState: RiskState?
    private var lastSnapshotPublishedState: RiskState?
    private var flushingState=false
    func flushPersistentState() {flushingState=true;persistState(currentRiskState);persistStrainScore();flushingState=false}
    var isCatchUpEvaluation = false
    var suppressHistoricalDelivery = false
    var catchUpDriver: (@MainActor @Sendable () async -> Void)?
    var cancelPendingCatchUp: (() -> Void)?
    var hasPendingCatchUp=false
    var catchUpCurrentAssessed=false
    private var engineStateCache: RiskEngineState?
    private func saveIfNeeded() throws { if !deferModelWrites { try modelContext.save() } }
    private let defaults: UserDefaults
    private let activityProvider: (Date) async -> EngineActivity
    private var highPolicy: HighOverridePolicy
    var signals = DaySignalHistory()
    private var activity: EngineActivity = .unknown
    private var highOverride = false
    private let now: () -> Date
    private let modelContext: ModelContext
    private let rollingWindow: RollingWindowManager  // Direct HealthKit data access
    private let logger = Logger(subsystem: "com.neuroease.AutonomicADHDMonitor", category: "ReferenceRiskEngine")
    
    /// Timer for periodic risk assessment
    private var assessmentTimer: Timer?
    
    /// Assessment interval (30 seconds)
    private let assessmentInterval: TimeInterval = 30
    
    // State smoothing
    private var stateHistory: [(state: RiskState, timestamp: Date)] = []
    private var deviationStartTime: Date?
    private var lastPreliminaryState: RiskState?
    private var lastSmoothedState: RiskState?
    
    // HRV staleness tracking (prevents false recovery)
    private var lastHRVTimestamp: Date?
    private let hrvStalenessThreshold: TimeInterval = 20 * 60 // 20 minutes
    
    // Weights for multi-factor voting (dynamic when HRV missing)
    private var w1: Double = 0.4  // HRV deviation
    private var w2: Double = 0.2  // HR deviation
    private var w3: Double = 0.2  // Trend factor
    private var w4: Double = 0.2  // Time weight
    
    // CRITICAL: Persistent voting state
    // Time passing is NOT proof of recovery. Only a new HRV sample is.
    // These values persist until new physiological data arrives.
    private var lastValidHRVDeviation: Double = 0.0
    private var lastValidHRDeviation: Double = 0.0
    private var lastValidTrendFactor: Double = 0.0
    private var lastValidTimeWeight: Double = 0.0
    private var lastValidRiskScore: Double = 0.0
    private var lastComputationTimestamp: Date?
    
    // STRAIN MEMORY MODEL
    // Represents accumulated nervous system load in minutes
    // NOT smoothing or averaging - this is temporal memory of strain
    // Persists across evaluations to prevent instant recovery after breathing sessions
    private var strainBand: StrainBand = .calm
    private var strainScore: Double = 0.0
    private var lastStrainUpdateTime: Date?
    
    // RECOVERY TRACKING
    // Track if system recovered from strain today (for suggestion context)
    private var didRecoverFromStrainToday: Bool = false
    private var lastRecoveryResetDate: Date?
    
    // Watch connectivity callback
    var onStateChanged: ((RiskState, RiskContext) -> Void)?
    
    // Notification evaluation callback (called after processing completes)
    /// CRITICAL: Decoupled from onStateChanged to avoid event-driven issues
    var onProcessingComplete: (() -> Void)?
    
    // FORENSIC AUDIT BUFFER
    // Stores decision snapshots for export by ResearchDataExporter
    // Kept in memory, limited to last 10,000 evaluations (~3-4 days at 30s intervals)
    private var forensicSnapshotBuffer: [ReferenceRiskDecisionSnapshot] = []
    private let maxForensicSnapshots = 10000
    
    /// Public access for ResearchDataExporter
    var forensicSnapshots: [ReferenceRiskDecisionSnapshot] {
        return forensicSnapshotBuffer
    }
    
    // MARK: - Initialization
    
    init(modelContext: ModelContext, now: @escaping () -> Date = Date.init, defaults: UserDefaults = .standard,
         highVariant: HighOverridePolicy.Variant = .activity,
         activityProvider: @escaping (Date) async -> EngineActivity = { _ in .unknown }, deferredWrites: Bool=false, persistEvaluations:Bool=true) {
        self.activityProvider = activityProvider
        self.highPolicy = HighOverridePolicy(variant: highVariant)
        self.defaults = defaults
        self.now = now
        self.modelContext = modelContext
        self.rollingWindow = RollingWindowManager(modelContext: modelContext, now: now)
        
        self.deferModelWrites=deferredWrites
        self.persistEvaluations=persistEvaluations
        // Load persisted state from SwiftData (critical for state continuity)
        loadPersistedState()
        
        // Do NOT load risk state here - prevents Yellow flash
        // State will be loaded in bootstrap() after HealthKit data is ready
        
        // Reset recovery tracking if it's a new day
        resetRecoveryTrackingIfNewDay()
    }
    
    // MARK: - State Persistence (SwiftData)
    
    /// Get or create the single RiskEngineState record
    private func getOrCreateState() -> RiskEngineState {
        if deferModelWrites, let engineStateCache { return engineStateCache }
        let descriptor = FetchDescriptor<RiskEngineState>()
        
        do {
            let states = try modelContext.fetch(descriptor)
            if let existing = states.first {
                engineStateCache=existing
                return existing
            } else {
                let newState = RiskEngineState()
                modelContext.insert(newState)
                try saveIfNeeded()
                if !deferModelWrites { logger.info("🆕 Created RiskEngineState record") }
                engineStateCache=newState
                return newState
            }
        } catch {
            if !deferModelWrites { logger.error("❌ Failed to fetch RiskEngineState: \(error.localizedDescription)") }
            let defaultState = RiskEngineState()
            modelContext.insert(defaultState)
            return defaultState
        }
    }
    
    private func loadPersistedState() {
        let state = getOrCreateState()
        
        // Load strain score
        if state.strainScore > 0 {
            strainScore = StrainRecoveryPolicy.clamp(state.strainScore)
            state.strainScore = strainScore
            if !deferModelWrites { logger.info("📂 Loaded strain: \(String(format: "%.1f", state.strainScore)) min") }
        }
        
        // Persisted separately from the published state: High must not become a strain band.
        let priorBand = state.strainBandRawValue.flatMap(StrainBand.init(rawValue:))
            ?? StrainBandPolicy.initial(strain: strainScore)
        strainBand = StrainBandPolicy.next(strain: strainScore, previous: priorBand)
        state.strainBandRawValue = strainBand.rawValue

        // Load timestamps
        lastStrainUpdateTime = state.lastStrainUpdateTime
        lastHRVTimestamp = state.lastHRVTimestamp
        
        // Load recovery tracking
        didRecoverFromStrainToday = state.didRecoverFromStrainToday
        lastRecoveryResetDate = state.lastRecoveryResetDate
        
        // Load risk state
        if let riskState = RiskState(rawValue: state.currentRiskState) {
            currentRiskState = riskState
            if !deferModelWrites { logger.info("📂 Loaded state: \(state.currentRiskState)") }
        }
    }
    
    private func persistState(_ state: RiskState) {
        if deferModelWrites && !flushingState {return}
        let engineState = getOrCreateState()
        engineState.currentRiskState = state.rawValue
        engineState.lastStateTimestamp = now()
        engineState.updatedAt = now()
        
        do {
            try saveIfNeeded()
            if !deferModelWrites { logger.info("💾 Persisted state: \(state.rawValue)") }
        } catch {
            if !deferModelWrites { logger.error("❌ Failed to persist state: \(error.localizedDescription)") }
        }
    }
    
    private func persistStrainScore() {
        if deferModelWrites && !flushingState {return}
        let state = getOrCreateState()
        state.strainScore = strainScore
        state.strainBandRawValue = strainBand.rawValue
        state.lastStrainUpdateTime = lastStrainUpdateTime
        state.lastHRVTimestamp = lastHRVTimestamp
        state.didRecoverFromStrainToday = didRecoverFromStrainToday
        state.lastRecoveryResetDate = lastRecoveryResetDate
        state.updatedAt = now()
        
        do {
            try saveIfNeeded()
            if !deferModelWrites { logger.info("💾 Persisted strain: \(String(format: "%.1f", self.strainScore)) min") }
        } catch {
            if !deferModelWrites { logger.error("❌ Failed to persist strain: \(error.localizedDescription)") }
        }
    }
    
    /// Get last persisted state for worsening detection
    func getLastPersistedState() -> RiskState? {
        let state = getOrCreateState()
        return RiskState(rawValue: state.currentRiskState)
    }
    
    // MARK: - Public API
    
    /// Bootstrap ReferenceRiskEngine after HealthKit data is ready
    /// This is the ONLY place where first evaluation should happen
    /// Prevents Yellow flash by ensuring fresh data exists before loading persisted state
    func bootstrap() async {
        if !deferModelWrites { logger.info("🚀 ReferenceRiskEngine bootstrap - HealthKit data is ready") }
        
        // State already loaded in init() - do NOT reload here (breaks lastStrainUpdateTime)
        
        // Perform first evaluation with fresh data
        await computeRiskState()
        
        if !deferModelWrites { logger.info("✅ ReferenceRiskEngine bootstrap complete - initial state: \(self.currentRiskState.rawValue)") }
    }
    
    /// Start periodic risk assessment timer only (no initial evaluation)
    /// Initial evaluation happens in bootstrap() after data is ready
    @MainActor func startMonitoring() {
        if !deferModelWrites { logger.info("🎯 Starting risk monitoring timer (every \(Int(self.assessmentInterval))s)") }
        
        // Periodic assessment only - no initial evaluation here
        let callback: @MainActor @Sendable () async -> Void = { [weak self] in
            await self?.computeRiskState()
        }
        assessmentTimer = Timer.scheduledTimer(withTimeInterval:assessmentInterval,repeats:true) { _ in
            Task { @MainActor in await callback() }
        }
    }
    
    /// Stop periodic assessment
    @MainActor func stopMonitoring() {
        if !deferModelWrites { logger.info("⏸️ Stopping risk monitoring") }
        assessmentTimer?.invalidate()
        assessmentTimer = nil
    }
    
    /// Get timestamp of last strain score update
    /// Used by background watchdog to calculate elapsed time between evaluations
    func getLastStrainUpdateTime() -> Date? {
        return lastStrainUpdateTime
    }
    
    /// Backfill forensic logs by processing historical HealthKit data ONLY USED FOR CSV EXPORT
    /// Processes PhysiologicalSample data from the past N days and creates RiskEngineEvaluation logs
    /// - Parameter days: Number of days to backfill (default: 6)
    func backfillForensicLogs(days: Int = 6) async {
        if !deferModelWrites { logger.info("🔄 Starting forensic backfill for past \(days) days...") }
        
        // Fetch historical samples
        let startDate = Calendar.current.date(byAdding: .day, value: -days, to: now())!
        let descriptor = FetchDescriptor<PhysiologicalSample>(
            predicate: #Predicate { $0.timestamp >= startDate },
            sortBy: [SortDescriptor(\.timestamp)]
        )
        
        guard let samples = try? modelContext.fetch(descriptor) else {
            if !deferModelWrites { logger.error("❌ Failed to fetch historical samples") }
            return
        }
        
        if !deferModelWrites { logger.info("📊 Found \(samples.count) historical samples to process") }
        
        // Group samples into 10-minute windows (same as rolling window)
        let windowSize: TimeInterval = 600 // 10 minutes
        var currentWindowStart = startDate
        var processedCount = 0
        
        while currentWindowStart < now() {
            let windowEnd = currentWindowStart.addingTimeInterval(windowSize)
            
            // Get samples in this window
            let windowSamples = samples.filter { sample in
                sample.timestamp >= currentWindowStart && sample.timestamp < windowEnd
            }
            
            // Process window if it has enough data
            if !windowSamples.isEmpty {
                await processHistoricalWindow(samples: windowSamples, windowEnd: windowEnd)
                processedCount += 1
            }
            
            // Move to next window
            currentWindowStart = windowEnd
        }
        
        // Save all logs in one batch at the end
        do {
            try saveIfNeeded()
            if !deferModelWrites { logger.info("✅ Forensic backfill complete: processed \(processedCount) windows from \(samples.count) samples") }
        } catch {
            if !deferModelWrites { logger.error("❌ Failed to save forensic logs: \(error.localizedDescription)") }
        }
    }
    
    /// Process a single historical window and create forensic log
    private func processHistoricalWindow(samples: [PhysiologicalSample], windowEnd: Date) async {
        // Calculate averages from window samples
        let hrvValues = samples.compactMap { $0.hrv }.filter { AssessmentEvidence.isValidReading($0) }
        let hrValues = samples.compactMap { $0.heartRate }.filter { AssessmentEvidence.isValidReading($0) }
        
        guard AssessmentEvidence.isSufficient(heartRateCount: hrValues.count) else { return }
        
        let avgHR = hrValues.reduce(0, +) / Double(hrValues.count)
        let avgHRV = hrvValues.isEmpty ? 0.0 : hrvValues.reduce(0, +) / Double(hrvValues.count)
        let hasHRV = !hrvValues.isEmpty && avgHRV > 0
        
        // Calculate slopes (use last 3 samples if available)
        let recentSamples = Array(samples.suffix(3))
        let hrvSlope = computeHistoricalSlope(samples: recentSamples, valueExtractor: { $0.hrv })
        let hrSlope = computeHistoricalSlope(samples: recentSamples, valueExtractor: { $0.heartRate })
        
        // Determine segment and fetch baseline
        let timeSegment = BaselineSegment.TimeSegment.segment(for: windowEnd).rawValue
        let activityState = BaselineSegment.ActivityState.resting.rawValue
        
        guard let baseline = fetchBaseline(timeSegment: timeSegment, activityState: activityState) else {
            return // Skip if no baseline
        }
        
        // Calculate z-scores
        guard let zHR = SignalStandardization.zScore(value: avgHR, mean: baseline.meanHR,
            spread: baseline.stdHR, signal: .heartRate) else { return }
        let zHRV: Double
        if avgHRV > 0 {
            guard let value = SignalStandardization.zScore(value: avgHRV, mean: baseline.meanHRV,
                spread: baseline.stdHRV, signal: .hrv) else { return }
            zHRV = value
        } else { zHRV = 0 }
        
        // CRITICAL: HRV deviation is ZERO when HRV is not available (not reduced, REMOVED)
        let effectiveHRVDeviation: Double
        if hasHRV {
            effectiveHRVDeviation = computeHRVDeviation(zHRV: zHRV)
        } else {
            effectiveHRVDeviation = 0.0  // Stale HRV is NOT a valid signal
        }
        
        // Adjust weights based on HRV availability
        let w1: Double
        let w2: Double
        let w3: Double
        let w4: Double
        if hasHRV {
            // MODE A: HRV fresh
            w1 = 0.4
            w2 = 0.2
            w3 = 0.2
            w4 = 0.2
        } else {
            // MODE B: HRV stale - redistribute weights
            w1 = 0.0   // HRV completely removed
            w2 = 0.33  // HR (redistributed)
            w3 = 0.33  // Trend (redistributed)
            w4 = 0.34  // Time (redistributed)
        }
        
        // Compute other components
        let hrDev = computeHRDeviation(zHR: zHR, isResting: activityState == "resting")
        let trend = computeTrendFactor(hrvSlope: hrvSlope, hrSlope: hrSlope)
        let timeW = computeTimeWeight(currentDeviation: effectiveHRVDeviation > 0.13 || hrDev > 0.13)
        
        // Calculate risk score (using effectiveHRVDeviation which is 0.0 when stale)
        let riskScore = w1 * effectiveHRVDeviation + w2 * hrDev + w3 * trend + w4 * timeW
        
        // Map to state (no smoothing for historical data - just capture what was computed)
        // For backfill, use traditional score-based mapping (strain not applicable to historical data)
        let computedState = mapRiskScore(score: riskScore, zHRV: zHRV, zHR: zHR, hrvIsFresh: hasHRV)
        
        // For historical data, computed = published (no real-time smoothing)
        // Mark changes as N/A since we're backfilling
        let deviationDuration: TimeInterval = 0
        let hrvIsStale = !hasHRV
        
        // Create forensic log
        let forensicLog = RiskEngineEvaluation(
            timestampEvaluation: windowEnd,
            currentHRV: avgHRV,
            currentHR: avgHR,
            zHRV: zHRV,
            zHR: zHR,
            riskScore: riskScore,
            deviationDuration: deviationDuration,
            timeSegment: timeSegment,
            computedState: computedState.rawValue,
            publishedState: computedState.rawValue,  // Same as computed for historical
            stateChangeAttempted: false,  // N/A for backfill
            stateChangeCommitted: false,  // N/A for backfill
            hrvIsStale: hrvIsStale,
            hrvDeviation: effectiveHRVDeviation,
            hrDeviation: hrDev,
            trendFactor: trend,
            timeWeight: timeW
        )
        
        forensicLog.source="backfill";forensicLog.savedAt=Date();forensicLog.engineVersion=CatchUpEngineVersion.current
        if EngineFeatureFlags.exportProvenance {forensicLog.provenanceStatus="backfill_not_a_published_decision"}
        if persistEvaluations && !isCatchUpEvaluation { modelContext.insert(forensicLog) }
    }
    
    /// Compute slope for historical samples
    private func computeHistoricalSlope(samples: [PhysiologicalSample], valueExtractor: (PhysiologicalSample) -> Double?) -> Double {
        let validPoints: [(x: TimeInterval, y: Double)] = samples.compactMap { sample in
            guard let value = valueExtractor(sample) else { return nil }
            return (sample.timestamp.timeIntervalSince1970, value)
        }
        
        guard validPoints.count >= 2 else { return 0.0 }
        
        let n = Double(validPoints.count)
        let sumX = validPoints.map(\.x).reduce(0, +)
        let sumY = validPoints.map(\.y).reduce(0, +)
        let sumXY = validPoints.map { $0.x * $0.y }.reduce(0, +)
        let sumX2 = validPoints.map { $0.x * $0.x }.reduce(0, +)
        
        let denominator = (n * sumX2 - sumX * sumX)
        guard abs(denominator) > 1e-10 else { return 0.0 }
        
        return (n * sumXY - sumX * sumY) / denominator
    }
    
    /// Compute current risk state using formal weighted z-score model
    /// CRITICAL: Voting persists with freshness decay. Time passing is NOT proof of recovery.
    private var evaluationInProgress=false
    func computeRiskState() async {
        if let catchUpDriver { await catchUpDriver(); return }
        guard !evaluationInProgress else{return}
        evaluationInProgress=true;defer{evaluationInProgress=false}
        elevatedSleepHR=false;sleepCapUncappedState=nil;tickDecayApplied=false;tickContextAllowance=nil
        // FREEZE FRAME: Check and update monitoring mode based on signal freshness
        updateMonitoringMode()
        
        await prepareLegacyFallback()
        var readyBaseline:BaselineSegment?
        if EngineFeatureFlags.perSegmentReadiness {
            let segment=assessmentSegment(at:now())
            guard let value=fetchBaseline(timeSegment:segment,activityState:BaselineSegment.ActivityState.resting.rawValue) else {
                recordUnavailableBaseline();return
            }
            readyBaseline=value
        }
        // Refresh the clock source even when the current window contains HR only.
        lastHRVTimestamp = latestRealHRVTimestamp()

        // Reset recovery tracking if new day
        resetRecoveryTrackingIfNewDay()
        
        // Step 1: Get recent metrics including trends (10-minute window for Mode A)
        let metrics = rollingWindow.computeRecentMetrics()
        
        // Step 2: If no fresh data, try Mode B fallback (30-minute extended window)
        // Mode B uses non-HRV signals: RHR, sleep, walking HR, elevated HR, respiration
        if metrics == nil || !AssessmentEvidence.isSufficient(heartRateCount: metrics?.hrSampleCount ?? 0) {
            if !deferModelWrites { logger.info("⏳ No data in 10-min window, checking extended window for Mode B...") }
            
            if let extendedMetrics = rollingWindow.computeExtendedMetrics() {
                // Found data in extended window - use Mode B calculation
                if !deferModelWrites { logger.info("✅ Extended window has data - using Mode B (non-HRV signals)") }
                await processMetrics(
                    avgHR: extendedMetrics.averageHR,
                    avgHRV: extendedMetrics.averageHRV,
                    hrvSlope: extendedMetrics.hrvSlope,
                    hrSlope: extendedMetrics.hrSlope,
                    isExtendedWindow: true,
                    hrSampleCount: extendedMetrics.hrSampleCount,
                    hrvSampleCount: extendedMetrics.hrvSampleCount,
                    latestHRVTimestamp: extendedMetrics.latestHRVTimestamp,
                    readyBaseline:readyBaseline
                )
                return
            }
            
            // No usable window: no new assessment or snapshot.
            if !deferModelWrites { Diagnostics.verbose(logger, "⏳ No data in 30-min window - holding prior status without assessment") }
            // No evidence: hold the existing status, but do not manufacture an assessment.
            // The ring uses its existing Not assessed coverage rendering.
            
            // If still no context (first launch), create a minimal placeholder
            if currentContext == nil {
                createPlaceholderContext()
            }
            
            // Mark engine as ready even without fresh data (prevents infinite loading)
            if !isReady {
                isReady = true
                if !deferModelWrites { Diagnostics.event(logger, "\(Diagnostics.engineReady) ReferenceRiskEngine ready (no recent data)") }
            }
            return
        }
        
        // Step 3: Process fresh metrics from 10-minute window (Mode A)
        guard let freshMetrics = metrics else {
            // This shouldn't happen since we checked metrics != nil above, but be safe
            if !deferModelWrites { logger.error("❌ Metrics unexpectedly nil after check") }
            return
        }
        
        await processMetrics(
            avgHR: freshMetrics.averageHR,
            avgHRV: freshMetrics.averageHRV,
            hrvSlope: freshMetrics.hrvSlope,
            hrSlope: freshMetrics.hrSlope,
            isExtendedWindow: false,
            hrSampleCount: freshMetrics.hrSampleCount,
            hrvSampleCount: freshMetrics.hrvSampleCount,
            latestHRVTimestamp: freshMetrics.latestHRVTimestamp,
            readyBaseline:readyBaseline
        )
    }
    
    /// Process metrics from either fresh window (Mode A) or extended window (Mode B)
    // Proposed: Use the observation timestamps for freshness, elapsed strain time, and independent confirmations. Pause across gaps and withdraw assessments whose supporting reading disappears.
    private func processMetrics(
        avgHR: Double,
        avgHRV: Double,
        hrvSlope: Double,
        hrSlope: Double,
        isExtendedWindow: Bool,
        hrSampleCount: Int = 0,
        hrvSampleCount: Int = 0,
        latestHRVTimestamp: Date? = nil,
        readyBaseline:BaselineSegment? = nil
    ) async {
        // FREEZE FRAME: If monitoring is paused, do not process metrics
        if monitoringMode == .paused {
            if !deferModelWrites { logger.info("❄️ FREEZE FRAME: Monitoring paused - skipping processMetrics()") }
            return
        }
        
        guard AssessmentEvidence.isSufficient(heartRateCount: hrSampleCount) else {
            isReady = true
            return
        }

        activity = await activityProvider(now())
        let suppressHR = highPolicy.variant == .activity && activity == .moving
        let effectiveHRSlope = suppressHR ? 0 : hrSlope

        // Step 1: Determine current segment
        let timeSegment = assessmentSegment(at:now())
        let activityState = BaselineSegment.ActivityState.resting.rawValue // TODO: Get from motion data
        
        // Step 2: Fetch baseline for this segment
        guard let baseline = readyBaseline ?? fetchBaseline(timeSegment: timeSegment, activityState: activityState) else {
            if !deferModelWrites { Diagnostics.warning(logger, "\(Diagnostics.baselineIssue) No baseline for \(timeSegment)/\(activityState)") }
            
            // Mark engine as ready even without baseline (prevents infinite loading)
            // This can happen during calibration week
            if !isReady {
                isReady = true
                if !deferModelWrites { Diagnostics.event(logger, "\(Diagnostics.engineReady) ReferenceRiskEngine ready (no baseline)") }
            }
            return
        }
        
        // Step 4: Calculate z-scores
        guard let zHR = SignalStandardization.zScore(value: avgHR, mean: baseline.meanHR,
            spread: baseline.stdHR, signal: .heartRate) else { isReady = true; return }
        let zHRV: Double
        if avgHRV > 0 {
            guard let value = SignalStandardization.zScore(value: avgHRV, mean: baseline.meanHRV,
                spread: baseline.stdHRV, signal: .hrv) else { isReady = true; return }
            zHRV = value
        } else { zHRV = 0 }
        
        // Step 5: HRV Fallback Mode - Check freshness AND availability
        // MODE A: HRV fresh (<20 min) → HRV drives score  
        // MODE B: HRV stale (>20 min) or absent → Other signals drive score
        let hasHRV = AssessmentEvidence.isValidReading(avgHRV)
        // Never stamp an old observation with the evaluation time. In an HR-only
        // window retain the last real timestamp for smoothing, but do not enable HRV votes.
        if let latestHRVTimestamp { lastHRVTimestamp = latestHRVTimestamp }
        let hrvIsFresh = hasHRV && HRVEvidenceAge.isFresh(sampleAt: latestHRVTimestamp, evaluatedAt: now())

        if EngineFeatureFlags.contextAllowance {tickContextAllowance=ContextAllowancePolicy.observation(at:now(),events:contextEvents)}
        let loadResult = computePhysiologicalLoadScore(
            avgHR: avgHR,
            avgHRV: avgHRV,
            hrvSlope: hrvSlope,
            hrSlope: effectiveHRSlope,
            zHR: zHR,
            zHRV: zHRV,
            baseline: baseline,
            hrvIsFresh: hrvIsFresh
        )
        
        // Extract components for backward compatibility with UI
        let baseLoadScore = loadResult.loadScore
        let hrvDev = loadResult.hrvDev
        let hrDev = loadResult.hrDev
        
        // CRITICAL: Remove stale HRV from trend and strain history (Mode B memory isolation)
        // When HRV is stale, it must leave NO footprint in:
        // - Trend calculations (slope analysis)
        // - Strain penalties (worsening detection)
        // - Time weight memory (deviation persistence)
        let effectiveHRVSlope: Double
        if hrvIsFresh {
            effectiveHRVSlope = hrvSlope  // Use real HRV trend
        } else {
            effectiveHRVSlope = 0.0  // PURGE stale HRV from trend memory
            if !deferModelWrites { logger.info("🧪 HRV STALE → removed from rolling memory and trend inputs") }
        }

        let sampleCutoff = now()
        let hrDescriptor = FetchDescriptor<PhysiologicalSample>(
            predicate: #Predicate { $0.timestamp <= sampleCutoff && $0.heartRate != nil },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        let latestHR = historicalInputs?.latestHR(at:sampleCutoff) ?? readSamples(since: .distantPast).first(where: {
            AssessmentEvidence.isValidReading($0.heartRate ?? 0)
        })?.timestamp
        let policyZHR=SleepAwareBaselinePolicy.hrMarginEligible(average:avgHR,median:baseline.meanHR) ? zHR:0
        highOverride = highPolicy.evaluate(at: sampleCutoff, latestHR: latestHR,
            zHR: policyZHR, zHRV: zHRV, freshHRV: hrvIsFresh, activity: activity)
        if EngineFeatureFlags.sleepAwareBaseline {
            highOverride=(hrvIsFresh && zHRV.isFinite && zHRV < -3) ||
                (highPolicy.hrHigh && SleepAwareBaselinePolicy.hrEligible(z:zHR,average:avgHR,median:baseline.meanHR))
        }

        if fallbackReason==nil,EngineFeatureFlags.sleepStrainRelease {
            sleepStrainRelease.observe(at: sampleCutoff, sleep: asleepHistory, strain: &strainScore, band: &strainBand)
            if let awakeSince = sleepStrainRelease.awaitingAwakeSince {
                sleepStrainRelease.admitAwakeEvidence(awakeEvidence(since: awakeSince, baseline: baseline, extended: isExtendedWindow))
            }
        }

        // STRAIN MEMORY UPDATE
        // Capture strain BEFORE update for forensic logging
        let strainBeforeUpdate = strainScore
        let strainDeltaMinutes = StrainElapsedTime.minutes(since: lastStrainUpdateTime, at: now())
        
        // Update accumulated nervous system load based on current state
        // effectiveHRVSlope is 0.0 when stale (no historical HRV influence)
        updateStrainScore(
            evidence: loadResult.evidence,
            avgHRV: avgHRV,
            baselineHRV: baseline.meanHRV,
            stdHRV: baseline.stdHRV,
            hrvSlope: effectiveHRVSlope,
            hrSlope: effectiveHRSlope
        )
        
        // Step 7: Apply trend and time factors (existing voting logic)
        // effectiveHRVSlope is 0.0 when stale (no historical HRV influence)
        let trend = computeTrendFactor(hrvSlope: effectiveHRVSlope, hrSlope: effectiveHRSlope)
        let timeW = computeTimeWeight(currentDeviation: baseLoadScore > 0.13)
        
        // Step 8: Combine base load with trend/time factors for final risk score
        // Base load now incorporates multiple signals, not just HRV/HR
        let riskScore = 0.6 * baseLoadScore + 0.2 * trend + 0.2 * timeW
        
        // Step 8: Map score to preliminary state (using strain memory)
        let uncappedPreliminary=mapRiskScore(score:riskScore,zHRV:zHRV,zHR:zHR,hrvIsFresh:hrvIsFresh)
        let preliminaryState=boundWakeRelease(boundSleepEpisode(uncappedPreliminary,fresh:hrvIsFresh,zHRV:zHRV),fresh:hrvIsFresh,zHRV:zHRV)
        
        // Step 9: Apply state smoothing
        let previousPublishedState = currentRiskState
        let smoothed=applyStateSmoothing(newState:preliminaryState)
        let finalState=boundWakeRelease(boundSleepEpisode(smoothed,fresh:hrvIsFresh,zHRV:zHRV),fresh:hrvIsFresh,zHRV:zHRV)

        // Track preliminary vs smoothed state (smoothing must never use persisted state)
        lastPreliminaryState = preliminaryState
        lastSmoothedState = finalState
        
        // Step 10: Calculate deviation duration (use accumulated value)
        let deviationDuration = accumulatedDeviationDuration
        
        // FORENSIC LOGGING: Capture state before/after smoothing
        let stateChangeAttempted = (preliminaryState != previousPublishedState)
        let stateChangeCommitted = (finalState != previousPublishedState)
        let hrvIsStale: Bool
        if let lastHRV = lastHRVTimestamp {
            let timeSinceLastHRV = now().timeIntervalSince(lastHRV)
            hrvIsStale = timeSinceLastHRV > hrvStalenessThreshold
        } else {
            hrvIsStale = true
        }
        
        if persistEvaluations && evaluationDue(at:now(),published:finalState.rawValue,preliminary:preliminaryState.rawValue) {
        let forensicLog = RiskEngineEvaluation(
            timestampEvaluation: now(),
            currentHRV: avgHRV,
            currentHR: avgHR,
            zHRV: zHRV,
            zHR: zHR,
            riskScore: riskScore,
            deviationDuration: deviationDuration,
            timeSegment: timeSegment,
            computedState: preliminaryState.rawValue,
            publishedState: finalState.rawValue,
            stateChangeAttempted: stateChangeAttempted,
            stateChangeCommitted: stateChangeCommitted,
            hrvIsStale: hrvIsStale,
            hrvDeviation: hrvDev,
            hrDeviation: hrDev,
            trendFactor: trend,
            timeWeight: timeW
        )
        if EngineFeatureFlags.sleepEpisodeCap {forensicLog.elevatedSleepHR=elevatedSleepHR;forensicLog.sleepCapUncappedState=sleepCapUncappedState?.rawValue}
        forensicLog.source=evaluationSourceOverride ?? (isCatchUpEvaluation ? "catchUp":"live")
        forensicLog.savedAt=Date();forensicLog.engineVersion=CatchUpEngineVersion.current
        if EngineFeatureFlags.exportProvenance {
            let baselines=fallbackReason != nil ? Array(fallbackBaselines.values):(historicalInputs?.baselines ?? ((try? modelContext.fetch(FetchDescriptor<BaselineSegment>())) ?? []))
            let cutoff=now().addingTimeInterval(isExtendedWindow ? -1800:-600)
            let arrival:Date?
            if let cache=historicalInputs {arrival=cache.latestArrival(since:cutoff,through:now())}
            else {arrival=readSamples(since:cutoff).filter{$0.timestamp<=now() && (AssessmentEvidence.isValidReading($0.heartRate) || AssessmentEvidence.isValidReading($0.hrv))}.compactMap(\.arrivedAt).max()}
            let source=forensicLog.source ?? "unknown"
            let sleepStatus=fallbackReason != nil ? "unavailable/fallback":source=="repaired" ? "repaired":isCatchUpEvaluation ? "available_at_replay":"available_live"
            let audit=EvaluationAudit(selectedBaselineID:baseline.id,baselines:baselines.sorted{$0.id<$1.id}.map{.init($0)},engineMode:isExtendedWindow ? "B":"A",hrCount:hrSampleCount,hrvCount:hrvSampleCount,lastHRAt:latestHR,lastHRVAt:latestHRVTimestamp,inputArrivalAt:arrival,inputArrivalScope:"physiological_window_receipts; other input receipts not inferred",activitySource:activityEvidenceSource,activityState:activity.rawValue,contextObservedAt:contextObservedAt,sleepContext:sleepStatus,strainBefore:strainBeforeUpdate,strainAfter:strainScore,decayApplied:tickDecayApplied,seedCheckpointID:auditSeedCheckpointID,seedCheckpointThrough:auditSeedCheckpointThrough,contextAllowance:tickContextAllowance,sleepFallbackReason:fallbackReason)
            forensicLog.auditData=audit.encode();forensicLog.provenanceStatus=forensicLog.auditData==nil ? "capture_failed":"captured"
        }
        modelContext.insert(forensicLog)
        if !deferModelWrites { do {
            try saveIfNeeded()
            if !deferModelWrites { Diagnostics.verbose(logger, "📊 Forensic log saved") }
        } catch {
            if !deferModelWrites { logger.error("❌ Failed to save forensic log: \(error.localizedDescription)") }
        }
        }
        }
        // Create context
        let context = RiskContext(
            currentHR: avgHR,
            currentHRV: avgHRV,
            baselineHR: baseline.meanHR,
            baselineHRV: baseline.meanHRV,
            stdHR: baseline.stdHR,
            stdHRV: baseline.stdHRV,
            zHR: zHR,
            zHRV: zHRV,
            hrvSlope: hrvSlope,
            hrSlope: effectiveHRSlope,
            hrvDeviation: hrvDev,
            hrDeviation: hrDev,
            trendFactor: trend,
            timeWeight: timeW,
            baseLoadContribution: 0.6 * baseLoadScore,
            trendContribution: 0.2 * trend,
            timeContribution: 0.2 * timeW,
            sleepScore: loadResult.sleepPenalty,
            rhrScore: loadResult.rhrDev,
            walkingHRScore: loadResult.walkingHRDev,
            elevatedHRScore: loadResult.elevatedHRDuration,
            strainScore: strainScore,
            didRecoverFromStrainToday: didRecoverFromStrainToday,
            riskScore: riskScore,
            deviationDuration: deviationDuration,
            timeSegment: timeSegment,
            activityState: activityState,
            timestamp: now()
        )
        
        // Update published state
        currentRiskState = finalState
        currentContext = context
        currentRiskScore = riskScore
        hrvDeviation = hrvDev
        hrDeviation = hrDev
        trendFactor = trend
        timeWeight = timeW
        
        // Persist risk snapshot for historical visualization
        // CRITICAL: Save PHYSIOLOGICAL state (based on strain), not conservative engine state
        // This ensures chart shows true strain history even during stale-data periods
        let physiologicalState = mapRiskScore(score: riskScore, zHRV: zHRV, zHR: zHR, hrvIsFresh: hrvIsFresh)
        
        saveRiskSnapshot(
            timestamp: now(),
            state: physiologicalState,  // Physiological state for chart accuracy
            strainScore: strainScore,
            zHRV: zHRV,
            zHR: zHR
        )
        
        // DIAGNOSTIC: Log what state was saved for chart debugging
        if !deferModelWrites { logger.info("📸 Snapshot saved: \(physiologicalState.rawValue) (phys) vs \(finalState.rawValue) (engine) | strain=\(String(format: "%.1f", self.strainScore))min") }
        
        // CRITICAL: Persist voting state for freshness decay
        // ONLY persist HRV deviation if HRV is fresh (prevent stale HRV from poisoning decay)
        if hrvIsFresh {
            lastValidHRVDeviation = hrvDev
        } else {
            lastValidHRVDeviation = 0.0  // Do NOT persist stale HRV
        }
        lastValidHRDeviation = hrDev
        lastValidTrendFactor = trend
        lastValidTimeWeight = timeW
        lastValidRiskScore = riskScore
        lastComputationTimestamp = now()
        
        // Persist state and notify Watch
        persistState(finalState)
        if !suppressHistoricalDelivery { onStateChanged?(finalState, context) }
        
        // Trigger notification evaluation (data-driven)
        if !suppressHistoricalDelivery { onProcessingComplete?() }
        
        // FORENSIC AUDIT: Capture decision snapshot
        captureForensicSnapshot(
            timestamp: now(),
            engineMode: isExtendedWindow ? "B" : "A",
            hrvIsFresh: hrvIsFresh,
            hrvAgeMinutes: lastHRVTimestamp.map { now().timeIntervalSince($0) / 60.0 } ?? -1,
            hrCountInWindow: hrSampleCount,
            hrvCountInWindow: hrvSampleCount,
            sleepPresent: false, // TODO: wire to sleep data manager
            loadScoreUsed: baseLoadScore,
            strainBefore: strainBeforeUpdate,
            strainAfter: strainScore,
            deltaMinutes: strainDeltaMinutes,
            decayApplied: EngineFeatureFlags.exportProvenance ? tickDecayApplied:false,
            zHR_used: zHR,
            zHRV_used: zHRV,
            avgHR: avgHR,
            avgHRV: avgHRV > 0 ? avgHRV : nil,
            overrideReason: determineOverrideReason(zHRV: zHRV, zHR: zHR, finalState: finalState),
            statePreSmoothing: preliminaryState.rawValue,
            statePostSmoothing: finalState.rawValue,
            lastHRTimestamp: latestHR,
            lastHRVTimestamp: lastHRVTimestamp,
            lastSleepTimestamp: nil,
            decisionFlags: buildDecisionFlags(
                hrvIsFresh: hrvIsFresh,
                isExtendedWindow: isExtendedWindow,
                baseLoadScore: baseLoadScore,
                strainScore: strainScore
            ),
            riskScore: riskScore,
            deviationDuration: deviationDuration,
            timeSegment: timeSegment,
            hrvDeviation: hrvDev,
            hrDeviation: hrDev,
            trendFactor: trend,
            timeWeight: timeW
        )
        
        // Mark engine as ready after first complete evaluation
        // This prevents UI from showing incorrect initial state
        if !isReady {
            isReady = true
            if !deferModelWrites { Diagnostics.event(logger, "\(Diagnostics.engineReady) ReferenceRiskEngine ready - state: \(finalState.rawValue)") }
        }
        
//        // Consolidated risk snapshot log
//        logger.info("""
//        🧠 RISK ENGINE SNAPSHOT
//        🕒 Segment: \(timeSegment)
//        💓 HR: \(String(format: "%.0f", avgHR)) | HRV: \(String(format: "%.0f", avgHRV))
//        📉 zHRV: \(String(format: "%.2f", zHRV)) | zHR: \(String(format: "%.2f", zHR))
//        📊 LoadScore: \(String(format: "%.3f", baseLoadScore))
//        🔥 Strain: \(String(format: "%.0f", self.strainScore)) min
//        🎯 Final State: \(finalState.rawValue)
//        """)
    }
    
    // MARK: - Private Helpers
    
    private func latestRealHRVTimestamp() -> Date? {
        let evaluatedAt = now()
        if historicalInputs != nil {
            return historicalInputs?.latestHRV(at:evaluatedAt)
        }
        var descriptor = FetchDescriptor<PhysiologicalSample>(
            predicate: #Predicate { $0.timestamp <= evaluatedAt && $0.hrv != nil },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        descriptor.fetchLimit = 100
        return (try? modelContext.fetch(descriptor))?
            .first(where: { AssessmentEvidence.isValidReading($0.hrv) })?.timestamp
    }

    /// Fetch baseline segment for current time and activity
    private func fetchBaseline(timeSegment: String, activityState: String) -> BaselineSegment? {
        let segmentID = "\(timeSegment)_\(activityState)"
        if fallbackReason != nil {return fallbackBaselines[segmentID]}
        if let historicalInputs { return historicalInputs.baselines.first { $0.id == segmentID && (!EngineFeatureFlags.sleepAwareBaseline || $0.calculationVersion==EngineFeatureFlags.baselineVersion) } }
        
        let descriptor = FetchDescriptor<BaselineSegment>(
            predicate: #Predicate { segment in
                segment.id == segmentID
            }
        )

        do {
            let result = try modelContext.fetch(descriptor).first

            if let baseline = result {
                if EngineFeatureFlags.sleepAwareBaseline && baseline.calculationVersion != EngineFeatureFlags.baselineVersion {return nil}
                if !deferModelWrites { Diagnostics.verbose(logger, "✅ Baseline found: \(baseline.id)") }
                return baseline
            } else {
                if !deferModelWrites { Diagnostics.warning(logger, "\(Diagnostics.baselineIssue) Baseline missing: \(segmentID)") }
                return nil
            }
        } catch {
            if !deferModelWrites { logger.error("🔥 Baseline fetch error: \(error.localizedDescription)") }
            return nil
        }
    }
    
// MARK: - Component Computations
    
    /// Component 1: HRV Deviation (0.0-1.0)
    /// Weight: 0.4 (40% of vote, or 0.2 if HRV missing)
    /// Continuous formula: abs(zHRV) / 3.0, clamped to [0.0, 1.0]
    private func computeHRVDeviation(zHRV: Double) -> Double {
        guard !zHRV.isNaN && zHRV.isFinite else {
            return 0.0  // No valid HRV data
        }
        let normalized = abs(zHRV) / 3.0
        return min(max(normalized, 0.0), 1.0)  // Clamp to [0.0, 1.0]
    }
    
    /// Component 2: HR Deviation (0.0-1.0)
    /// Weight: 0.2 (20% of vote)
    /// Continuous formula: abs(zHR) / 3.0, clamped to [0.0, 1.0]
    /// Only assessed during resting state
    private func computeHRDeviation(zHR: Double, isResting: Bool) -> Double {
        guard isResting else {
            return 0.0  // Only assess HR during rest
        }
        
        guard !zHR.isNaN && zHR.isFinite else {
            return 0.0  // No valid HR data
        }
        
        let normalized = abs(zHR) / 3.0
        return min(max(normalized, 0.0), 1.0)  // Clamp to [0.0, 1.0]
    }
    
    /// Post-wake authorization reuses existing evidence weights, freshness and sample
    /// count rules, but never lets a pre-wake reading authorize an awake alarm.
    private func awakeEvidence(since wake: Date, baseline: BaselineSegment, extended: Bool) -> ReferenceCurrentLoadEvidence {
        let cutoff = max(wake, now().addingTimeInterval(extended ? -1800 : -600))
        let rows = readSamples(since: cutoff, requireHR: false).filter {
            $0.timestamp >= wake && asleepHistory?.isInSleepEpisode(at: $0.timestamp) != true
        }
        let heart = rows.compactMap(\.heartRate).filter { AssessmentEvidence.isValidReading($0) }
        let variability = rows.filter { AssessmentEvidence.isValidReading($0.hrv) }
        let lastHR = rows.first { AssessmentEvidence.isValidReading($0.heartRate) }?.timestamp
        let lastHRV = variability.first?.timestamp
        let hrFresh = lastHR.map { now().timeIntervalSince($0) <= 600 } ?? false
        let hrMean = heart.isEmpty ? 0 : heart.reduce(0,+) / Double(heart.count)
        let hrvMean = variability.isEmpty ? 0 : variability.compactMap(\.hrv).reduce(0,+) / Double(variability.count)
        let zHR = SignalStandardization.zScore(value: hrMean, mean: baseline.meanHR, spread: baseline.stdHR, signal: .heartRate) ?? 0
        let zHRV = SignalStandardization.zScore(value: hrvMean, mean: baseline.meanHRV, spread: baseline.stdHRV, signal: .hrv) ?? 0
        let hr = activity != .moving && hrFresh && AssessmentEvidence.isSufficient(heartRateCount: heart.count) ? max(0,min(1,zHR/3)) : 0
        return ReferenceCurrentLoadEvidence(hr: hr, elevated: 0, lowHRV: max(0,min(1,-zHRV/3)),
            age: lastHRV.map { now().timeIntervalSince($0) }, resting: nil, walking: 0, sleep: 0)
    }

    private func boundWakeRelease(_ state: RiskState, fresh: Bool, zHRV: Double) -> RiskState {
        guard fallbackReason==nil,EngineFeatureFlags.sleepStrainRelease else { return state }
        return sleepStrainRelease.bound(state, freshLowHRV: fresh && zHRV.isFinite && zHRV < -3)
    }

    /// Component 3: Trend Factor (0.0-1.0)
    /// Weight: 0.2 (20% of vote)
    /// Detects worsening condition (HRV↓ + HR↑)
    private func computeTrendFactor(hrvSlope: Double, hrSlope: Double) -> Double {
        let hrvWorsening = hrvSlope < -0.001  // HRV decreasing
        let hrWorsening = hrSlope > 0.001     // HR increasing
        
        if hrvWorsening && hrWorsening {
            return 1.0  // Both worsening
        } else if hrvWorsening || hrWorsening {
            return 0.5  // One worsening
        } else {
            return 0.0  // Stable
        }
    }
    
    /// Component 4: Time Weight (0.0-1.0)
    /// Weight: 0.2 (20% of vote)
    /// Measures sustained deviation duration
    private func computeTimeWeight(currentDeviation: Bool) -> Double {
        // FREEZE FRAME: Only accumulate time while monitoring is active
        if monitoringMode == .active {
            // Update accumulated duration since last active update
            if let lastActiveUpdate = lastActiveUpdateTimestamp {
                let delta = now().timeIntervalSince(lastActiveUpdate)
                if currentDeviation {
                    // Add time to accumulated duration
                    accumulatedDeviationDuration += delta
                }
            }
            lastActiveUpdateTimestamp = now()
        }
        // If paused, don't update timestamps or accumulation
        
        if currentDeviation {
            // Start tracking if not already
            if deviationStartTime == nil {
                deviationStartTime = now()
                accumulatedDeviationDuration = 0  // Reset when starting new deviation
            }
        } else {
            // Reset if back to normal
            deviationStartTime = nil
            accumulatedDeviationDuration = 0
            return 0.0
        }
        
        // Use accumulated duration instead of computing from start time
        let duration = accumulatedDeviationDuration
        
        if duration < 4 * 60 {  // < 4 minutes
            return 0.0
        } else if duration < 8 * 60 {  // 4-8 minutes
            return 0.5
        } else {  // >= 8 minutes
            return 1.0
        }
    }
    
    /// Compute freshness factor based on time since last HRV
    /// This implements gradual decay of voting strength as data becomes stale.
    /// NEVER returns zero - voting persists but weakens over time.
    ///
    /// - 0-20 minutes: freshness = 1.0 (full strength)
    /// - 20-40 minutes: freshness ≈ 0.6 (moderate decay)
    /// - 40-60 minutes: freshness ≈ 0.3 (strong decay)
    /// - 60+ minutes: freshness ≈ 0.15 (minimal but non-zero)
    private func computeFreshnessFactor() -> Double {
        guard let lastHRV = lastHRVTimestamp else {
            return 0.15  // No HRV ever - minimal influence but non-zero
        }
        
        let minutesSinceHRV = now().timeIntervalSince(lastHRV) / 60.0
        
        if minutesSinceHRV <= 20 {
            return 1.0  // Fresh data - full strength
        } else if minutesSinceHRV <= 40 {
            // Linear decay from 1.0 to 0.6 over 20-40 minutes
            let progress = (minutesSinceHRV - 20) / 20
            return 1.0 - (progress * 0.4)
        } else if minutesSinceHRV <= 60 {
            // Linear decay from 0.6 to 0.3 over 40-60 minutes
            let progress = (minutesSinceHRV - 40) / 20
            return 0.6 - (progress * 0.3)
        } else {
            // Exponential decay after 60 minutes, but floor at 0.15
            let excessMinutes = minutesSinceHRV - 60
            let decayFactor = exp(-excessMinutes / 60.0)  // Decay over ~1 hour
            return max(0.3 * decayFactor, 0.15)  // Never below 0.15
        }
    }
    
    /// Update strain memory based on current nervous system state
    /// Strain accumulates during load and decays slowly during recovery
    /// This creates temporal memory that prevents instant Green state after breathing
    private func updateStrainScore(
        evidence: ReferenceCurrentLoadEvidence,
        avgHRV: Double,
        baselineHRV: Double,
        stdHRV: Double,
        hrvSlope: Double,
        hrSlope: Double
    ) {
        let now = self.now()
        
        // Calculate minutes since last update
        let minutesSinceLastUpdate = StrainElapsedTime.minutes(since: lastStrainUpdateTime, at: now)
        let decayMinutes = StrainRecoveryPolicy.wallMinutes(since: lastStrainUpdateTime, at: now)

        // DIAGNOSTIC LOG: Track timebase for TestFlight debugging
        let lastUpdateStr = lastStrainUpdateTime?.timeIntervalSince1970.description ?? "nil"
        let nowStr = now.timeIntervalSince1970.description
        if !deferModelWrites { logger.info("⏱️ STRAIN TIMEBASE: now=\(nowStr) | last=\(lastUpdateStr) | Δ=\(String(format: "%.2f", minutesSinceLastUpdate))min | current=\(String(format: "%.1f", self.strainScore))min") }
        
        lastStrainUpdateTime = now
        
        let loadThreshold = ReferenceCurrentLoadEvidence.threshold
        let baseLoadScore = evidence.current
        let systemIsUnderLoad = evidence.accumulates

        // Detect breathing session (artificially elevated HRV)
        // Breathing sessions show: HRV suddenly jumps above baseline with little time passing
        let isBreathingSession = detectBreathingSession(avgHRV: avgHRV, baselineHRV: baselineHRV)
        
        if systemIsUnderLoad {
            // Physiological load elevated = nervous system under strain
            // Accumulate strain (works with sleep, RHR, walking HR, elevated HR, HRV, etc.)
            strainScore += minutesSinceLastUpdate * evidence.multiplier
            if !deferModelWrites { logger.debug("⬆️ Strain accumulating: +\(String(format: "%.1f", minutesSinceLastUpdate))min → \(String(format: "%.1f", self.strainScore))min [load=\(String(format: "%.2f", baseLoadScore))]") }
        } else if !isBreathingSession {
            // Load within normal range = genuine recovery
            // Decay strain slowly (10x slower than accumulation)
            let beforeDecay = strainScore
            strainScore = StrainRecoveryPolicy.decay(strain: strainScore, minutes: decayMinutes)
            tickDecayApplied = strainScore < beforeDecay
            let decayAmount = beforeDecay - strainScore
            if !deferModelWrites { logger.debug("⬇️ Strain decaying: -\(String(format: "%.1f", decayAmount))min → \(String(format: "%.1f", self.strainScore))min [load=\(String(format: "%.2f", baseLoadScore))]") }
        } else {
            // Breathing session = manual regulation, NOT real recovery
            // Do NOT reduce strain
            if !deferModelWrites { logger.info("🧘 Breathing session detected - strain preserved at \(String(format: "%.1f", self.strainScore))min") }
        }
        
        if systemIsUnderLoad {
            addTrendStrainPenalty(hrvSlope: hrvSlope, hrSlope: hrSlope)
        }

        // Clamp strain score and advance only the strain-band state.
        // C30H bounds accumulated strain to 150 units.
        strainScore = StrainRecoveryPolicy.clamp(strainScore)
        strainBand = StrainBandPolicy.next(strain: strainScore, previous: strainBand)
        
        // Persist strain score for continuity across app launches
        persistStrainScore()
        
        // DIAGNOSTIC LOG: Final strain score after all updates
        if !deferModelWrites { logger.info("⏱️ STRAIN FINAL: \(String(format: "%.1f", self.strainScore))min [threshold: <20=Green, 20-90=Yellow, >90=Orange]") }
    }
    
    /// Detect if HRV reading comes from breathing session
    /// Breathing sessions show rapid HRV increase without sufficient recovery time
    private func detectBreathingSession(avgHRV: Double, baselineHRV: Double) -> Bool {
        // If HRV jumps significantly above baseline and strain is still high,
        // this is likely artificial regulation (breathing), not natural recovery
        let isAboveBaseline = avgHRV > baselineHRV * 1.1  // 10% above baseline
        let hasHighStrain = strainScore > 30  // Still carrying strain
        
        return isAboveBaseline && hasHighStrain
    }
    
    /// Add trend penalty if HRV/HR showing worsening pattern
    /// Sustained negative trends indicate building strain
    private func addTrendStrainPenalty(hrvSlope: Double, hrSlope: Double) {
        // Only apply if trends are clearly negative for extended period
        let hrvWorsening = hrvSlope < -0.02  // HRV dropping
        let hrWorsening = hrSlope > 0.02     // HR rising
        
        if hrvWorsening || hrWorsening {
            // Check if trend has persisted for > 20 minutes
            let lastTrendPenaltyTime = defaults.object(forKey: "lastTrendPenaltyTime") as? Date
            let now = self.now()
            
            if let lastTime = lastTrendPenaltyTime {
                let minutesSince = now.timeIntervalSince(lastTime) / 60.0
                if minutesSince > 20 {
                    strainScore += 10
                    defaults.set(now, forKey: "lastTrendPenaltyTime")
                    if !deferModelWrites { logger.info("📉 Trend penalty: +10min (sustained worsening)") }
                }
            } else {
                // First detection of negative trend
                defaults.set(now, forKey: "lastTrendPenaltyTime")
            }
        } else {
            // Trends improving or stable - clear penalty timer
            defaults.removeObject(forKey: "lastTrendPenaltyTime")
        }
    }
    
    /// Map strain score to risk state (replacing raw risk score mapping)
    /// Strain score represents accumulated nervous system load in minutes
    /// Entry: Mild >=20, Moderate >=90. Exit: Calm <15, Mild <75.
    /// Red is reserved for fresh low HRV (< -3 SD) or elevated HR (> +3 SD).
    private func mapRiskScore(score: Double, zHRV: Double = 0, zHR: Double = 0, hrvIsFresh: Bool = false) -> RiskState {
        // Check for extreme z-score conditions first (override everything)
        if highOverride {
            if !deferModelWrites { logger.warning("🚨 Extreme z-score detected: zHRV=\(String(format: "%.2f", zHRV)), zHR=\(String(format: "%.2f", zHR))") }
            return .red
        }
        
        return strainBand.riskState
    }

    /// Reset recovery tracking at the start of each day
    private func resetRecoveryTrackingIfNewDay() {
        let calendar = Calendar.current
        let now = self.now()
        
        if let lastReset = lastRecoveryResetDate {
            if !calendar.isDate(now, inSameDayAs: lastReset) {
                // New day - reset recovery flag
                didRecoverFromStrainToday = false
                lastRecoveryResetDate = now
                if !deferModelWrites { logger.info("🌅 New day: reset recovery tracking") }
            }
        } else {
            // First run
            lastRecoveryResetDate = now
        }
    }
    
    // MARK: - Monitoring Mode Management (Freeze Frame)
    
    /// Update monitoring mode based on signal freshness
    /// Pauses monitoring when no fresh HR samples, resumes when fresh data arrives
    private func updateMonitoringMode() {
        // Check if we have fresh HR data (within signal gap window)
        let hasFreshHRData = checkForFreshHRData()
        
        if hasFreshHRData {
            // Fresh data available
            if monitoringMode == .paused {
                // Resume monitoring
                resumeMonitoring()
            } else {
                // Update live signal timestamp (already active)
                lastLiveSignalTimestamp = now()
            }
        } else {
            // No fresh data within signal gap window
            if monitoringMode == .active {
                // Pause monitoring
                pauseMonitoring()
            }
        }
    }
    
    /// Check if fresh HR data exists within signal gap window
    private func checkForFreshHRData() -> Bool {
        let latest=historicalInputs?.latestHR(at:now()) ?? readSamples(since:now().addingTimeInterval(-signalGapWindow)).first?.timestamp
        guard let latest,latest >= now().addingTimeInterval(-signalGapWindow) else {return false}
        lastLiveSignalTimestamp=latest
        return true
    }

    /// Pause monitoring and freeze state/context
    private func pauseMonitoring() {
        if !deferModelWrites { logger.info("❄️ FREEZE FRAME: Pausing monitoring (no fresh HR data for \(Int(self.signalGapWindow / 60)) min)") }
        
        // Freeze current state and context
        frozenRiskState = currentRiskState
        frozenContext = currentContext
        
        // Transition to paused mode
        monitoringMode = .paused
        
        if !deferModelWrites { logger.info("❄️ FREEZE FRAME: State frozen at \(self.currentRiskState.rawValue)") }
    }
    
    /// Resume monitoring and unfreeze state/context
    private func resumeMonitoring() {
        if !deferModelWrites { logger.info("✅ FREEZE FRAME: Resuming monitoring (fresh HR data arrived)") }
        
        // Transition to active mode
        monitoringMode = .active
        
        // Clear frozen values
        frozenRiskState = nil
        frozenContext = nil
        
        // Reset trend continuity to avoid bridging the gap
        // Clear slope memory that assumes temporal continuity
        lastValidTrendFactor = 0.0
        
        // Reset active update timestamp for time accumulation
        lastActiveUpdateTimestamp = now()
        
        if !deferModelWrites { logger.info("✅ FREEZE FRAME: Monitoring resumed, trend memory reset") }
    }
    
    /// Persist risk snapshot for historical visualization
    /// Called every evaluation cycle to build accurate state history
    /// Coverage marker, not a computed assessment: no forensic/evaluation vote,
    /// state callback or nudge. Existing checkpointed snapshot cadence is reused.
    private func recordUnavailableBaseline() {
        let hadContext=currentContext != nil
        currentContext=nil;catchUpCurrentAssessed=false;isReady=true
        guard persistSnapshots else{return}
        let date=now(),latest:Date?
        if let cache=historicalInputs {latest=cache.latestHR(at:date)}
        else {latest=readSamples(since:date.addingTimeInterval(-1200)).first{AssessmentEvidence.isValidReading($0.heartRate)}?.timestamp}
        guard hadContext || lastSnapshotState != nil || latest.map({date.timeIntervalSince($0)>=0 && date.timeIntervalSince($0)<=1200}) == true else{return}
        if let last=lastSnapshotTime,lastSnapshotState==nil,lastSnapshotPublishedState==nil,date.timeIntervalSince(last)<snapshotCadence {return}
        lastSnapshotTime=date;lastSnapshotState=nil;lastSnapshotPublishedState=nil
        modelContext.insert(RiskSnapshot(timestamp:date,riskState:"Not assessed",strainScore:strainScore,zHRV:0,zHR:0,catchUp:isCatchUpEvaluation,engineVersion:CatchUpEngineVersion.current,publishedState:"Not assessed"))
        try? saveIfNeeded()
    }

    private func saveRiskSnapshot(
        timestamp: Date,
        state: RiskState,
        strainScore: Double,
        zHRV: Double,
        zHR: Double
    ) {
        guard persistSnapshots else {return}
        if deferModelWrites, let last=lastSnapshotTime, lastSnapshotState == state, lastSnapshotPublishedState == currentRiskState,
           timestamp.timeIntervalSince(last) < snapshotCadence {return}
        lastSnapshotTime=timestamp;lastSnapshotState=state;lastSnapshotPublishedState=currentRiskState
        let snapshot = RiskSnapshot(
            timestamp: timestamp,
            riskState: state.rawValue,
            strainScore: strainScore,
            zHRV: zHRV,
            zHR: zHR, catchUp: isCatchUpEvaluation, engineVersion: CatchUpEngineVersion.current, publishedState:currentRiskState.rawValue
        )
        
        modelContext.insert(snapshot)
        
        // Save immediately to ensure persistence
        do {
            try saveIfNeeded()
        } catch {
            if !deferModelWrites { logger.error("❌ Failed to save risk snapshot: \(error.localizedDescription)") }
        }
    }
    

    
    /// Apply freshness decay to persistent voting state
    /// Called when no recent data is available (10+ minute gap)
    /// CRITICAL: HRV is NOT decayed - it's either fresh (full value) or stale (zero)
    private func applyFreshnessDecay() {
        // FREEZE FRAME: If monitoring is paused, do not apply decay
        if monitoringMode == .paused {
            if !deferModelWrites { logger.info("❄️ FREEZE FRAME: Monitoring paused - skipping applyFreshnessDecay()") }
            return
        }
        
        let freshnessFactor = computeFreshnessFactor()
        
        // Check HRV staleness - CRITICAL: Do NOT apply freshnessFactor to HRV
        let decayedHRVDev: Double
        let hrvIsCurrentlyFresh: Bool
        if let lastHRV = lastHRVTimestamp {
            let timeSinceLastHRV = now().timeIntervalSince(lastHRV)
            hrvIsCurrentlyFresh = timeSinceLastHRV < hrvStalenessThreshold
            if hrvIsCurrentlyFresh {
                // HRV is fresh - use full value (no decay)
                decayedHRVDev = lastValidHRVDeviation
            } else {
                // HRV is stale - set to ZERO (not decayed, REMOVED)
                decayedHRVDev = 0.0
            }
        } else {
            // No HRV ever recorded
            hrvIsCurrentlyFresh = false
            decayedHRVDev = 0.0
        }
        
        // Apply decay to HR, trend, time (never HRV)
        let decayedHRDev = lastValidHRDeviation * freshnessFactor
        let decayedTrend = lastValidTrendFactor * freshnessFactor
        let decayedTime = lastValidTimeWeight * freshnessFactor
        
        // Apply mode-specific weights based on HRV staleness
        if hrvIsCurrentlyFresh {
            // MODE A: HRV fresh
            w1 = 0.4
            w2 = 0.2
            w3 = 0.2
            w4 = 0.2
        } else {
            // MODE B: HRV stale - redistribute weights
            w1 = 0.0   // HRV completely removed
            w2 = 0.33  // HR (redistributed)
            w3 = 0.33  // Trend (redistributed)
            w4 = 0.34  // Time (redistributed)
        }
        
        // Recompute risk score with decayed values (HRV will be 0 if stale)
        let decayedRiskScore = w1 * decayedHRVDev + w2 * decayedHRDev + w3 * decayedTrend + w4 * decayedTime
        
        // Map to preliminary state (using last known z-scores if available)
        let zHRV = currentContext?.zHRV ?? 0
        let zHR = currentContext?.zHR ?? 0
        let preliminaryState = mapRiskScore(score: decayedRiskScore, zHRV: zHRV, zHR: zHR, hrvIsFresh: hrvIsCurrentlyFresh)
        
        // Apply state smoothing (with HRV staleness check)
        let finalState = applyStateSmoothing(newState: preliminaryState)

        // Track preliminary vs smoothed state (smoothing must never use persisted state)
        lastPreliminaryState = preliminaryState
        lastSmoothedState = finalState
        
        // Update published state
        currentRiskState = finalState
        currentRiskScore = decayedRiskScore
        hrvDeviation = decayedHRVDev
        hrDeviation = decayedHRDev
        trendFactor = decayedTrend
        timeWeight = decayedTime
        
        // Update context with decayed values (preserving last known metrics)
        if let lastContext = currentContext {
            let decayedContext = RiskContext(
                currentHR: lastContext.currentHR,
                currentHRV: lastContext.currentHRV,
                baselineHR: lastContext.baselineHR,
                baselineHRV: lastContext.baselineHRV,
                stdHR: lastContext.stdHR,
                stdHRV: lastContext.stdHRV,
                zHR: lastContext.zHR,
                zHRV: lastContext.zHRV,
                hrvSlope: lastContext.hrvSlope,
                hrSlope: lastContext.hrSlope,
                hrvDeviation: decayedHRVDev,
                hrDeviation: decayedHRDev,
                trendFactor: decayedTrend,
                timeWeight: decayedTime,
                baseLoadContribution: lastContext.baseLoadContribution * freshnessFactor,
                trendContribution: 0.2 * decayedTrend,
                timeContribution: 0.2 * decayedTime,
                sleepScore: lastContext.sleepScore,
                rhrScore: lastContext.rhrScore,
                walkingHRScore: lastContext.walkingHRScore,
                elevatedHRScore: lastContext.elevatedHRScore,
                strainScore: strainScore,
                didRecoverFromStrainToday: didRecoverFromStrainToday,
                riskScore: decayedRiskScore,
                deviationDuration: lastContext.deviationDuration,
                timeSegment: lastContext.timeSegment,
                activityState: lastContext.activityState,
                timestamp: now()
            )
            currentContext = decayedContext
        }
        
        // Persist risk snapshot even during no-data periods
        // CRITICAL: Save PHYSIOLOGICAL state (based on strain), not conservative engine state
        // Engine state is Green (stale data = conservative), but strain may indicate Yellow/Orange
        let physiologicalState = mapRiskScore(score: decayedRiskScore, zHRV: zHRV, zHR: zHR, hrvIsFresh: hrvIsCurrentlyFresh)
        
        saveRiskSnapshot(
            timestamp: now(),
            state: physiologicalState,  // Chart shows physiological reality
            strainScore: strainScore,
            zHRV: zHRV,
            zHR: zHR
        )
        
        if !deferModelWrites { logger.info("📸 Decay snapshot: \(physiologicalState.rawValue) (phys) vs \(finalState.rawValue) (engine) | strain=\(String(format: "%.1f", self.strainScore))min") }
        
        // FORENSIC AUDIT: Capture decay snapshot (use accumulated deviation duration)
        let deviationDuration = accumulatedDeviationDuration
        let timeSegment = assessmentSegment(at:now())
        captureForensicSnapshot(
            timestamp: now(),
            engineMode: "DECAY",
            hrvIsFresh: false,
            hrvAgeMinutes: lastHRVTimestamp.map { now().timeIntervalSince($0) / 60.0 } ?? -1,
            hrCountInWindow: 0,
            hrvCountInWindow: 0,
            sleepPresent: false,
            loadScoreUsed: decayedRiskScore,
            strainBefore: strainScore,
            strainAfter: strainScore,
            deltaMinutes: 0,
            decayApplied: true,
            zHR_used: zHR,
            zHRV_used: zHRV,
            avgHR: nil,
            avgHRV: nil,
            overrideReason: "dataStaleProtection",
            statePreSmoothing: preliminaryState.rawValue,
            statePostSmoothing: finalState.rawValue,
            lastHRTimestamp: nil,
            lastHRVTimestamp: lastHRVTimestamp,
            lastSleepTimestamp: nil,
            decisionFlags: "decayApplied|hrvMissing|dataStale",
            riskScore: decayedRiskScore,
            deviationDuration: deviationDuration,
            timeSegment: timeSegment,
            hrvDeviation: decayedHRVDev,
            hrDeviation: decayedHRDev,
            trendFactor: decayedTrend,
            timeWeight: decayedTime
        )
        
        // Persist state and strain for continuity
        persistState(finalState)  // Engine state remains conservative (Green)
        persistStrainScore()
        
        // Notify Watch if state changed during decay
        if let context = currentContext {
            if !suppressHistoricalDelivery { onStateChanged?(finalState, context) }
        }
        
        // Trigger notification evaluation (data-driven)
        if !suppressHistoricalDelivery { onProcessingComplete?() }
        
        if !deferModelWrites { logger.info("🔄 Freshness decay applied: freshness=\(String(format: "%.2f", freshnessFactor)) | decayedRiskScore=\(String(format: "%.2f", decayedRiskScore)) | state=\(finalState.rawValue)") }
    }
    
    /// Apply state smoothing to prevent noise-based jumps
    /// - Upgrading (worsening): Requires 2 consecutive evaluations (~60 sec)
    /// - Downgrading (improving): Requires 4 consecutive (with fresh HRV) or 6 consecutive (HRV stale)
    /// - HRV staleness: Allow HR-based recovery but require stronger confirmation (6 vs 4)
    private func applyStateSmoothing(newState: RiskState) -> RiskState {
        // Record this state
        stateHistory.append((state: newState, timestamp: now()))
        
        // Keep only last 6 evaluations (need 6 when HRV stale)
        if stateHistory.count > 6 {
            stateHistory.removeFirst(stateHistory.count - 6)
        }

        // Use last smoothed state as reference (never persisted state)
        let referenceState = lastSmoothedState ?? newState
        
        // Need at least 2 evaluations for any change
        guard stateHistory.count >= 2 else {
            return referenceState
        }
        
        let currentSeverity = referenceState.severity
        let newSeverity = newState.severity
        
        // No change needed
        if newSeverity == currentSeverity {
            return newState
        }
        
        // Check HRV staleness: Prevent improvement without fresh HRV
        let hrvIsStale: Bool
        if let lastHRV = lastHRVTimestamp {
            let timeSinceLastHRV = now().timeIntervalSince(lastHRV)
            hrvIsStale = timeSinceLastHRV > hrvStalenessThreshold
            
            if hrvIsStale {
                if !deferModelWrites { logger.info("⚠️ HRV stale (last: \(Int(timeSinceLastHRV / 60)) min ago)") }
            }
        } else {
            hrvIsStale = true // No HRV ever received
            if !deferModelWrites { logger.info("⚠️ No HRV data available") }
        }
        
        // Upgrading (worsening): Need 2 consecutive
        if newSeverity > currentSeverity {
            let last2 = stateHistory.suffix(2)
            let allMatch = last2.allSatisfy { $0.state.severity == newSeverity }
            
            if allMatch {
                if !deferModelWrites { logger.info("⬆️ State upgraded to \(newState.rawValue) (2 consecutive confirmations)") }
                return newState
            } else {
                if !deferModelWrites { Diagnostics.verbose(logger, "⏳ Waiting for upgrade (1/2)") }
                return referenceState
            }
        }
        
        // Downgrading (improving): Need confirmations (stricter if HRV stale)
        if newSeverity < currentSeverity {
            // If HRV is stale, require 6 consecutive confirmations instead of 4
            // This allows HR-based recovery but requires more proof
            let requiredCount = hrvIsStale ? 6 : 4
            
            if hrvIsStale {
                if !deferModelWrites { logger.info("⚠️ HRV stale - requiring \(requiredCount) confirmations for state improvement") }
            }
            
            let lastN = stateHistory.suffix(requiredCount)
            
            if lastN.count == requiredCount {
                let allMatch = lastN.allSatisfy { $0.state.severity == newSeverity }
                
                if allMatch {
                    let hrvStatus = hrvIsStale ? "via HR only" : "+ fresh HRV"
                    if !deferModelWrites { logger.info("⬇️ State downgraded to \(newState.rawValue) (\(requiredCount) consecutive confirmations \(hrvStatus))") }
                    return newState
                } else {
                    let count = lastN.filter { $0.state.severity == newSeverity }.count
                    if !deferModelWrites { logger.debug("⏳ Waiting for downgrade confirmation (\(count)/\(requiredCount))") }
                    return referenceState
                }
            } else {
                if !deferModelWrites { Diagnostics.verbose(logger, "⏳ Collecting confirmations (\(lastN.count)/\(requiredCount))") }
                return referenceState
            }
        }
        
        return referenceState
    }
    
    /// Create a minimal placeholder context when no data is available yet
    /// This ensures UI shows "waiting for data" state instead of infinite loading
    private func createPlaceholderContext() {
        let timeSegment = assessmentSegment(at:now())
        let activityState = BaselineSegment.ActivityState.resting.rawValue
        
        // Fetch baseline if available
        let baseline = fetchBaseline(timeSegment: timeSegment, activityState: activityState)
        
        let placeholderContext = RiskContext(
            currentHR: 0,
            currentHRV: 0,
            baselineHR: baseline?.meanHR ?? 0,
            baselineHRV: baseline?.meanHRV ?? 0,
            stdHR: baseline?.stdHR ?? 1,
            stdHRV: baseline?.stdHRV ?? 1,
            zHR: 0,
            zHRV: 0,
            hrvSlope: 0,
            hrSlope: 0,
            hrvDeviation: 0,
            hrDeviation: 0,
            trendFactor: 0,
            timeWeight: 0,
            baseLoadContribution: 0,
            trendContribution: 0,
            timeContribution: 0,
            sleepScore: 0,
            rhrScore: 0,
            walkingHRScore: 0,
            elevatedHRScore: 0,
            strainScore: 0,
            didRecoverFromStrainToday: false,
            riskScore: 0,
            deviationDuration: 0,
            timeSegment: timeSegment,
            activityState: activityState,
            timestamp: now()
        )
        
        currentContext = placeholderContext
        currentRiskState = .green
        if !deferModelWrites { logger.info("📝 Created placeholder context (no data available yet)") }
    }
    
    // MARK: - Multi-Signal Physiological Load System
    
    /// Compute comprehensive physiological load score from multiple HealthKit signals
    /// This replaces the HRV-centric risk calculation with a multi-signal approach.
    /// Returns a 0.0-1.0 normalized score that feeds into existing smoothing system.
    private func computePhysiologicalLoadScore(
        avgHR: Double,
        avgHRV: Double,
        hrvSlope: Double,
        hrSlope: Double,
        zHR: Double,
        zHRV: Double,
        baseline: BaselineSegment,
        hrvIsFresh: Bool
    ) -> (
        evidence: ReferenceCurrentLoadEvidence,
        loadScore: Double,
        hrvDev: Double,
        hrDev: Double,
        rhrDev: Double,
        walkingHRDev: Double,
        elevatedHRDuration: Double,
        sleepPenalty: Double,
        respirationDev: Double
    ) {
        // Fetch additional HealthKit signals for comprehensive load assessment
        let suppressHR = highPolicy.variant == .activity && activity == .moving
        let daily = signals.at(now())
        let rhrScore = suppressHR ? 0 : daily.resting
        let walkingHRScore = suppressHR ? 0 : walkingHRDeviationScore()
        let elevatedHRScore = suppressHR ? 0 : elevatedHRDurationScore(avgHR: avgHR, baselineHR: baseline.meanHR, baselineScale:baseline.stdHR)
        let sleepScore = sleepPenaltyScore()
        let respirationScore = daily.respiration
        
        // Existing HRV-based scores (now optional contributors)
        let hrvScore = hrvDeviationScore(zHRV: zHRV)
        let hrScore = suppressHR ? 0 : hrDeviationScore(zHR:loadZHR(zHR,baseline:baseline,amount:tickContextAllowance?.amountBPM ?? 0), isResting: true)
        
        let evidence = ReferenceCurrentLoadEvidence(
            hr: hrScore, elevated: elevatedHRScore, lowHRV: hrvScore,
            age: hrvIsFresh ? lastHRVTimestamp.map { now().timeIntervalSince($0) } : nil,
            resting: rhrScore, walking: walkingHRScore, sleep: sleepScore, respiration: respirationScore)
        return (
            evidence,
            evidence.total,
            hrvScore,
            hrScore,
            rhrScore ?? 0,
            walkingHRScore,
            elevatedHRScore,
            sleepScore,
            respirationScore ?? 0
        )
    }
    
    /// Walking Heart Rate average deviation
    /// Higher walking HR relative to personal baseline indicates reduced fitness/increased load
    private func walkingHRDeviationScore() -> Double {
        if let historicalInputs {return historicalInputs.walkingScore(at:now())}
        let startDate = Calendar.current.date(byAdding: .day, value: -7, to: now())!
        let samples=readSamples(since:startDate).filter { $0.isMoving == true }
        guard !samples.isEmpty else { return 0 }

        // Calculate 7-day walking HR baseline
        let walkingHRs = samples.compactMap { $0.heartRate }
        let meanWalkingHR = walkingHRs.reduce(0, +) / Double(walkingHRs.count)
        let stdWalkingHR = sqrt(walkingHRs.map { pow($0 - meanWalkingHR, 2) }.reduce(0, +) / Double(walkingHRs.count))
        
        // Get recent walking HR (last 2 hours)
        let recentCutoff = now().addingTimeInterval(-2 * 60 * 60)
        let recentWalkingSamples = samples.filter { $0.timestamp >= recentCutoff }
        
        guard !recentWalkingSamples.isEmpty else {
            return 0.0
        }
        
        let recentWalkingHR = recentWalkingSamples.compactMap { $0.heartRate }.reduce(0, +) / Double(recentWalkingSamples.count)
        
        // Calculate z-score
        guard let zWalkingHR = SignalStandardization.zScore(value: recentWalkingHR, mean: meanWalkingHR,
            spread: stdWalkingHR, signal: .heartRate) else { return 0 }
        
        // Normalize (elevated walking HR = load)
        let normalizedScore = max(0.0, min(1.0, zWalkingHR / 3.0))
        
        return normalizedScore
    }
    
    /// Elevated HR duration outside workouts
    /// Sustained elevated HR when user should be resting indicates sympathetic overdrive
    private func elevatedHRDurationScore(avgHR: Double, baselineHR: Double, baselineScale:Double) -> Double {
        if let historicalInputs {return historicalInputs.elevatedScore(at:now(),baseline:baselineHR,scale:baselineScale)}
        // Check how long HR has been elevated above baseline + 1 SD
        let recentCutoff = now().addingTimeInterval(-60 * 60)  // Last hour
        let samples=readSamples(since:recentCutoff, reverse:false)

        // Calculate baseline threshold (mean + 1 SD)
        let stdHR = sqrt(samples.compactMap { $0.heartRate }.map { pow($0 - baselineHR, 2) }.reduce(0, +) / Double(max(samples.count, 1)))
        let threshold:Double
        threshold=baselineHR+stdHR
        
        let duration = ElevatedHRDuration.seconds(samples.compactMap { s in s.heartRate.map { (s.timestamp,$0) } },
            threshold:threshold,start:recentCutoff,end:now())
        let normalizedScore = min(1,duration/1800)

        return normalizedScore
    }
    
    /// Sleep quality penalty based on sleep duration and interruptions
    /// Poor sleep increases physiological load the following day
    private func sleepPenaltyScore() -> Double {
        // Fetch last night's sleep from HealthKit
        let calendar = Calendar.current
        let now = self.now()
        let startOfToday = calendar.startOfDay(for: now)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday)!
        
        let sleepRecords=readSleep(since:startOfYesterday,before:startOfToday)
        guard let lastSleep=sleepRecords.first else {
            return 0.0  // No sleep data = no penalty
        }
        
        let totalSleepHours = lastSleep.totalSleepHours  // Already in hours
        
        // Penalty calculation based on sleep duration
        // 7-9 hours = 0.0 penalty
        // < 6 hours = high penalty
        // > 9 hours = moderate penalty (oversleeping)
        let sleepPenalty: Double
        if totalSleepHours >= 7.0 && totalSleepHours <= 9.0 {
            sleepPenalty = 0.0  // Optimal sleep
        } else if totalSleepHours < 7.0 {
            // Linear penalty from 7h (0.0) to 4h (1.0)
            sleepPenalty = max(0.0, min(1.0, (7.0 - totalSleepHours) / 3.0))
        } else {
            // Moderate penalty for oversleeping (> 9h)
            sleepPenalty = min(0.5, (totalSleepHours - 9.0) / 4.0)
        }
        
        return sleepPenalty
    }
    
    /// HRV deviation score (existing logic, now as component)
    /// Lower HRV relative to baseline indicates increased load
    private func hrvDeviationScore(zHRV: Double) -> Double {
        // Negative z-score = lower than baseline = load
        // We invert the sign so positive score = load
        let invertedZ = -zHRV
        
        // Normalize to 0.0-1.0 (clamp at +3 SD)
        let normalizedScore = max(0.0, min(1.0, invertedZ / 3.0))
        
        return normalizedScore
    }
    
    /// HR deviation score (existing logic, now as component)
    /// Elevated HR relative to baseline indicates load
    private func hrDeviationScore(zHR: Double, isResting: Bool) -> Double {
        // Positive z-score = higher than baseline = load
        let normalizedScore = max(0.0, min(1.0, zHR / 3.0))
        
        return normalizedScore
    }
    
    // MARK: - Forensic Audit Helpers
    
    /// Capture forensic snapshot and add to buffer
    private func captureForensicSnapshot(
        timestamp: Date,
        engineMode: String,
        hrvIsFresh: Bool,
        hrvAgeMinutes: Double,
        hrCountInWindow: Int,
        hrvCountInWindow: Int,
        sleepPresent: Bool,
        loadScoreUsed: Double,
        strainBefore: Double,
        strainAfter: Double,
        deltaMinutes: Double,
        decayApplied: Bool,
        zHR_used: Double?,
        zHRV_used: Double?,
        avgHR: Double?,
        avgHRV: Double?,
        overrideReason: String,
        statePreSmoothing: String,
        statePostSmoothing: String,
        lastHRTimestamp: Date?,
        lastHRVTimestamp: Date?,
        lastSleepTimestamp: Date?,
        decisionFlags: String,
        riskScore: Double,
        deviationDuration: Double,
        timeSegment: String,
        hrvDeviation: Double,
        hrDeviation: Double,
        trendFactor: Double,
        timeWeight: Double
    ) {
        let snapshot = ReferenceRiskDecisionSnapshot(
            contextAllowance:tickContextAllowance,
            timestamp: timestamp,
            engineMode: engineMode,
            hrvIsFresh: hrvIsFresh,
            hrvAgeMinutes: hrvAgeMinutes,
            hrCountInWindow: hrCountInWindow,
            hrvCountInWindow: hrvCountInWindow,
            sleepPresent: sleepPresent,
            loadScoreUsed: loadScoreUsed,
            strainBefore: strainBefore,
            strainAfter: strainAfter,
            deltaMinutes: deltaMinutes,
            decayApplied: decayApplied,
            zHR_used: zHR_used,
            zHRV_used: zHRV_used,
            avgHR: avgHR,
            avgHRV: avgHRV,
            overrideReason: overrideReason,
            statePreSmoothing: statePreSmoothing,
            statePostSmoothing: statePostSmoothing,
            lastHRTimestamp: lastHRTimestamp,
            lastHRVTimestamp: lastHRVTimestamp,
            lastSleepTimestamp: lastSleepTimestamp,
            activityContext: activity.rawValue,
            activityUnknown: activity == .unknown,
            decisionFlags: ([decisionFlags] + (activity == .unknown ? ["activityUnknown"] : [])).joined(separator: "|"),
            riskScore: riskScore,
            deviationDuration: deviationDuration,
            timeSegment: timeSegment,
            hrvDeviation: hrvDeviation,
            hrDeviation: hrDeviation,
            trendFactor: trendFactor,
            timeWeight: timeWeight
        )
        
        forensicSnapshotBuffer.append(snapshot)
        
        // Trim buffer if too large
        if forensicSnapshotBuffer.count > maxForensicSnapshots {
            forensicSnapshotBuffer.removeFirst(forensicSnapshotBuffer.count - maxForensicSnapshots)
        }
    }
    
    /// Determine override reason from decision context
    private func determineOverrideReason(zHRV: Double, zHR: Double, finalState: RiskState) -> String {
        if HRVEvidenceAge.isFresh(sampleAt: lastHRVTimestamp, evaluatedAt: now()), zHRV.isFinite, zHRV < -3.0 {
            return "extremeZHRV"
        }
        if highPolicy.hrHigh && (!EngineFeatureFlags.sleepAwareBaseline || highOverride) {
            return "persistentZHR"
        }
        return "none"
    }
    
    /// Build decision flags string
    private func buildDecisionFlags(
        hrvIsFresh: Bool,
        isExtendedWindow: Bool,
        baseLoadScore: Double,
        strainScore: Double
    ) -> String {
        var flags: [String] = []
        
        if hrvIsFresh {
            flags.append("hrvFresh")
        } else {
            flags.append("hrvMissing")
        }
        
        if isExtendedWindow {
            flags.append("extendedWindow")
        }
        
        if baseLoadScore > 0.13 {
            flags.append("strainAccumulating")
        } else {
            flags.append("strainDecaying")
        }
        
        if strainScore < 20 {
            flags.append("greenRange")
        } else if strainScore < 90 {
            flags.append("yellowRange")
        } else {
            flags.append("orangeRange")
        }
        
        return flags.joined(separator: "|")
    }
    private func readSamples(since start: Date, reverse: Bool = true, requireHR: Bool = true) -> [PhysiologicalSample] {
        let end=now()
        let input: [PhysiologicalSample]
        if let historicalInputs { return historicalInputs.samples(since:start,through:end,reverse:reverse,requireHR:requireHR) }
        else {
            let descriptor=FetchDescriptor<PhysiologicalSample>(predicate:#Predicate { $0.timestamp >= start && $0.timestamp <= end })
            input=(try? modelContext.fetch(descriptor)) ?? []
        }
        return input.filter { $0.timestamp >= start && $0.timestamp <= end && (!requireHR || $0.heartRate != nil) }.sorted { reverse ? $0.timestamp > $1.timestamp : $0.timestamp < $1.timestamp }
    }
    private func readSleep(since start: Date, before end: Date) -> [SleepData] {
        if let historicalInputs {return historicalInputs.sleepRecords(since:start,before:end)}
        let input=((try? modelContext.fetch(FetchDescriptor<SleepData>())) ?? [])
        return input.filter { $0.date >= start && $0.date < end }.sorted { $0.date > $1.date }
    }

    struct RuntimeCheckpoint: Codable {
        struct History: Codable { let state: RiskState; let timestamp: Date }
        let snapshotTime: Date?
        let snapshotState: RiskState?
        let snapshotPublishedState: RiskState?
        let currentRiskState: RiskState
        let currentContext: RiskContext?
        let currentRiskScore: Double
        let hrvDeviation: Double
        let hrDeviation: Double
        let trendFactor: Double
        let timeWeight: Double
        let isReady: Bool
        let frozenRiskState: RiskState?
        let frozenContext: RiskContext?
        let lastLiveSignalTimestamp: Date?
        let lastActiveUpdateTimestamp: Date?
        let accumulatedDeviationDuration: TimeInterval
        let highPolicy: HighOverridePolicy
        let activity: EngineActivity
        let highOverride: Bool
        let deviationStartTime: Date?
        let lastPreliminaryState: RiskState?
        let lastSmoothedState: RiskState?
        let lastHRVTimestamp: Date?
        let w1: Double
        let w2: Double
        let w3: Double
        let w4: Double
        let lastValidHRVDeviation: Double
        let lastValidHRDeviation: Double
        let lastValidTrendFactor: Double
        let lastValidTimeWeight: Double
        let lastValidRiskScore: Double
        let lastComputationTimestamp: Date?
        let strainScore: Double
        let lastStrainUpdateTime: Date?
        let didRecoverFromStrainToday: Bool
        let lastRecoveryResetDate: Date?
        let history: [History]
        let active: Bool
        let strainBandValue: String
        let sleepPenaltyDate: Date?
        let trendPenaltyDate: Date?
        var sleepStrainRelease: ReferenceSleepStrainReleasePolicy? = nil
    }
    func runtimeCheckpoint() throws -> Data {
        let value=RuntimeCheckpoint(
            snapshotTime:lastSnapshotTime,snapshotState:lastSnapshotState,snapshotPublishedState:lastSnapshotPublishedState,
            currentRiskState:currentRiskState,
            currentContext:currentContext,
            currentRiskScore:currentRiskScore,
            hrvDeviation:hrvDeviation,
            hrDeviation:hrDeviation,
            trendFactor:trendFactor,
            timeWeight:timeWeight,
            isReady:isReady,
            frozenRiskState:frozenRiskState,
            frozenContext:frozenContext,
            lastLiveSignalTimestamp:lastLiveSignalTimestamp,
            lastActiveUpdateTimestamp:lastActiveUpdateTimestamp,
            accumulatedDeviationDuration:accumulatedDeviationDuration,
            highPolicy:highPolicy,
            activity:activity,
            highOverride:highOverride,
            deviationStartTime:deviationStartTime,
            lastPreliminaryState:lastPreliminaryState,
            lastSmoothedState:lastSmoothedState,
            lastHRVTimestamp:lastHRVTimestamp,
            w1:w1,
            w2:w2,
            w3:w3,
            w4:w4,
            lastValidHRVDeviation:lastValidHRVDeviation,
            lastValidHRDeviation:lastValidHRDeviation,
            lastValidTrendFactor:lastValidTrendFactor,
            lastValidTimeWeight:lastValidTimeWeight,
            lastValidRiskScore:lastValidRiskScore,
            lastComputationTimestamp:lastComputationTimestamp,
            strainScore:strainScore,
            lastStrainUpdateTime:lastStrainUpdateTime,
            didRecoverFromStrainToday:didRecoverFromStrainToday,
            lastRecoveryResetDate:lastRecoveryResetDate,
            history:stateHistory.map { .init(state:$0.state,timestamp:$0.timestamp) },
            active:monitoringMode == .active,strainBandValue:strainBand.rawValue,
            sleepPenaltyDate:defaults.object(forKey:"lastSleepPenaltyDate") as? Date,
            trendPenaltyDate:defaults.object(forKey:"lastTrendPenaltyTime") as? Date,
            sleepStrainRelease: EngineFeatureFlags.sleepStrainRelease ? sleepStrainRelease : nil)
        return try JSONEncoder().encode(value)
    }
    func restoreRuntime(_ data: Data, checkpointThrough:Date? = nil) throws {
        let value=try JSONDecoder().decode(RuntimeCheckpoint.self,from:data)
        if EngineFeatureFlags.exportProvenance {auditSeedCheckpointID=EvaluationAudit.checkpointID(data);auditSeedCheckpointThrough=checkpointThrough}
        lastSnapshotTime=value.snapshotTime;lastSnapshotState=value.snapshotState;lastSnapshotPublishedState=value.snapshotPublishedState
        currentRiskState=value.currentRiskState
        currentContext=value.currentContext
        currentRiskScore=value.currentRiskScore
        hrvDeviation=value.hrvDeviation
        hrDeviation=value.hrDeviation
        trendFactor=value.trendFactor
        timeWeight=value.timeWeight
        isReady=value.isReady
        frozenRiskState=value.frozenRiskState
        frozenContext=value.frozenContext
        lastLiveSignalTimestamp=value.lastLiveSignalTimestamp
        lastActiveUpdateTimestamp=value.lastActiveUpdateTimestamp
        accumulatedDeviationDuration=value.accumulatedDeviationDuration
        highPolicy=value.highPolicy
        activity=value.activity
        highOverride=value.highOverride
        deviationStartTime=value.deviationStartTime
        lastPreliminaryState=value.lastPreliminaryState
        lastSmoothedState=value.lastSmoothedState
        lastHRVTimestamp=value.lastHRVTimestamp
        w1=value.w1
        w2=value.w2
        w3=value.w3
        w4=value.w4
        lastValidHRVDeviation=value.lastValidHRVDeviation
        lastValidHRDeviation=value.lastValidHRDeviation
        lastValidTrendFactor=value.lastValidTrendFactor
        lastValidTimeWeight=value.lastValidTimeWeight
        lastValidRiskScore=value.lastValidRiskScore
        lastComputationTimestamp=value.lastComputationTimestamp
        strainScore=value.strainScore
        lastStrainUpdateTime=value.lastStrainUpdateTime
        didRecoverFromStrainToday=value.didRecoverFromStrainToday
        lastRecoveryResetDate=value.lastRecoveryResetDate
        stateHistory=value.history.map { ($0.state,$0.timestamp) }
        monitoringMode=value.active ? .active : .paused
        strainBand=StrainBand(rawValue:value.strainBandValue) ?? .calm
        sleepStrainRelease=value.sleepStrainRelease ?? ReferenceSleepStrainReleasePolicy()
        if let date=value.sleepPenaltyDate { defaults.set(date,forKey:"lastSleepPenaltyDate") }
        else { defaults.removeObject(forKey:"lastSleepPenaltyDate") }
        if let date=value.trendPenaltyDate { defaults.set(date,forKey:"lastTrendPenaltyTime") }
        else { defaults.removeObject(forKey:"lastTrendPenaltyTime") }
    }
    @MainActor func publishCaughtUpState(_ checkpoint: Data, traces: [ReferenceRiskDecisionSnapshot], currentAssessed: Bool) throws {
        try restoreRuntime(checkpoint)
        catchUpCurrentAssessed=currentAssessed
        forensicSnapshotBuffer.append(contentsOf:traces)
        if forensicSnapshotBuffer.count > maxForensicSnapshots { forensicSnapshotBuffer.removeFirst(forensicSnapshotBuffer.count-maxForensicSnapshots) }
        if currentAssessed, let context=currentContext {
            onStateChanged?(currentRiskState,context)
            onProcessingComplete?()
        }
    }

}

/// B1 attributes only the net strain gained during a known sleep episode to sleep.
/// Retain pre-sleep strain rather than inventing a recovery or forcing Calm.
nonisolated struct ReferenceSleepStrainReleasePolicy: Codable {
    private(set) var episode: SleepIntervalHistory.Interval?
    private(set) var entryStrain: Double?
    private(set) var entryBand: String?
    private(set) var awaitingAwakeSince: Date?

    mutating func observe(at now: Date, sleep: SleepIntervalHistory?, strain: inout Double, band: inout StrainBand) {
        let current = sleep?.episodes.last { $0.start <= now && now < $0.end }
        if let current {
            if episode?.start != current.start {
                entryStrain = strain
                entryBand = band.rawValue
            }
            episode = current // An extended/merged episode keeps its original attribution.
            awaitingAwakeSince = nil
        } else if let ended = episode, now >= ended.end {
            strain = min(strain, entryStrain ?? strain)
            band = StrainBandPolicy.next(strain: strain, previous: entryBand.flatMap(StrainBand.init(rawValue:)) ?? band)
            awaitingAwakeSince = ended.end
            episode = nil
            entryStrain = nil
            entryBand = nil
        }
    }

    mutating func admitAwakeEvidence(_ evidence: ReferenceCurrentLoadEvidence) {
        if evidence.accumulates { awaitingAwakeSince = nil }
    }

    func bound(_ state: RiskState, freshLowHRV: Bool) -> RiskState {
        guard awaitingAwakeSince != nil, !freshLowHRV,
              state == .orange || state == .red else { return state }
        return .yellow
    }
}

/// Inputs are directional scores in 0...1. Missing HRV never reallocates weight.
nonisolated struct ReferenceCurrentLoadEvidence {
    static let threshold = 0.13
    let heart: Double
    let variability: Double
    let day: Double
    var current: Double { heart + variability }
    var total: Double { min(1, day + current) }
    var accumulates: Bool { current > Self.threshold }
    var multiplier: Double { 1 + min(0.20, day) }

    init(hr: Double, elevated: Double, lowHRV: Double, age: TimeInterval?,
         resting: Double?, walking: Double, sleep: Double, respiration: Double? = nil) {
        heart = 0.20 * hr + 0.10 * elevated
        if let age, age.isFinite, age >= 0, age < HRVEvidenceAge.maximumAge {
            variability = 0.40 * (1 - age / HRVEvidenceAge.maximumAge) * lowHRV
        } else {
            variability = 0
        }
        // Keep the previous day budget. Missing optional inputs can never
        // redistribute weight into either current-measurement channel.
        let present = 0.18 + (resting == nil ? 0 : 0.15) + (respiration == nil ? 0 : 0.07)
        let weighted = 0.15 * (resting ?? 0) + 0.10 * walking + 0.08 * sleep + 0.07 * (respiration ?? 0)
        day = weighted * (0.33 / present)
    }
}
