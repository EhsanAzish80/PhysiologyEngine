import Foundation
import SwiftData

/// One participant, one store, one serial evaluator. Create a separate instance
/// and storage URL for every participant. The host owns scheduling and permissions.
@MainActor public final class PhysiologySession {
    public enum Storage: Sendable { case memory; case directory(URL) }
    private let container: ModelContainer
    private let readingLimits: PhysiologyReadingLimits
    private var busy = false
    // Internal scheduling seam for deterministic cancellation/rollback tests.
    // Nil in normal use; called by the coordinator after a tick, before commit.
    var afterCatchUpTick: (() -> Void)?
    static var schema: Schema { Schema([PhysiologicalSample.self, BaselineSegment.self,
        RiskEngineState.self, RiskEngineEvaluation.self, RiskSnapshot.self, SleepData.self, SleepHistoryRepair.self]) }

    /// startingAt controls the first tick of a NEW store only. Existing stores
    /// always resume their committed checkpoint and ignore this seed.
    public init(storage: Storage = .memory, startingAt: Date? = nil,
                readingLimits: PhysiologyReadingLimits = .standard) throws {
        if let startingAt, !startingAt.timeIntervalSince1970.isFinite { throw PhysiologyError.invalidRange }
        guard readingLimits.maximumHeartRate.isFinite, readingLimits.maximumHeartRate > 0,
              readingLimits.maximumHRVSDNN.isFinite, readingLimits.maximumHRVSDNN > 0 else {
            throw PhysiologyError.invalidRange
        }
        self.readingLimits = readingLimits
        let schema = Self.schema
        let configuration: ModelConfiguration
        switch storage {
        case .memory:
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        case .directory(let url):
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            configuration = ModelConfiguration(schema: schema, url: url.appendingPathComponent("PhysiologyEngine.store"), cloudKitDatabase: .none)
        }
        container = try ModelContainer(for: schema, configurations: configuration)
        if let startingAt {
            let context = ModelContext(container)
            if try context.fetchCount(FetchDescriptor<RiskEngineState>()) == 0 {
                let previous = Date(timeIntervalSince1970: floor(startingAt.timeIntervalSince1970 / 30) * 30 - 30)
                let state = RiskEngineState(lastStrainUpdateTime: previous, lastStateTimestamp: previous)
                state.lastEvaluatedAt = previous
                state.checkpointEngineVersion = CatchUpEngineVersion.current
                state.persistenceRepairEpoch = 1
                context.insert(state); try context.save()
            }
        }
    }

    /// Merge observations without replacing another signal at the same timestamp.
    /// Conflicting existing non-nil values are retained, matching production ingestion.
    public func ingest(_ readings: [PhysiologyReading]) throws {
        guard !busy else { throw PhysiologyError.busy }
        guard readings.allSatisfy({ r in
            r.timestamp.timeIntervalSince1970.isFinite && r.availableAt.timeIntervalSince1970.isFinite &&
            r.availableAt >= r.timestamp && (r.heartRate != nil || r.hrvSDNN != nil) &&
            (r.heartRate.map { $0.isFinite && $0 > 0 && $0 <= readingLimits.maximumHeartRate } ?? true) &&
            (r.hrvSDNN.map { $0.isFinite && $0 > 0 && $0 <= readingLimits.maximumHRVSDNN } ?? true)
        }) else { throw PhysiologyError.invalidReading }
        let model = ModelContext(container); model.autosaveEnabled = false
        do {
            for reading in readings.sorted(by: { $0.timestamp < $1.timestamp }) {
                try PhysiologicalSampleIngestion.merge(timestamp: reading.timestamp, heartRate: reading.heartRate,
                    hrv: reading.hrvSDNN, isMoving: reading.isMoving, source: "caller",
                    receivedAt: reading.availableAt, in: model)
            }
            try model.save()
        } catch { model.rollback(); throw error }
    }

    /// Evaluate through the existing 30-second catch-up/checkpoint path. Re-call
    /// until completed when a budget is exhausted. No timers or HealthKit queries.
    /// Supply ALL known context needed for the retained learning/repair window.
    public func advance(to date: Date, context input: PhysiologyContext = .init(),
                        budgetSeconds: Double = 20, maxTicks: Int = 2880, chunkSize: Int = 256) async throws -> PhysiologyProgress {
        guard !busy else { throw PhysiologyError.busy }
        try Task.checkCancellation()
        guard date.timeIntervalSince1970.isFinite, budgetSeconds.isFinite, budgetSeconds > 0.25,
              maxTicks > 0, chunkSize > 0 else { throw PhysiologyError.invalidRange }
        try Self.validate(input, through: date)
        busy = true; defer { busy = false }
        let model = ModelContext(container); model.autosaveEnabled = false
        if let cursor = try model.fetch(FetchDescriptor<RiskEngineState>()).first?.lastEvaluatedAt,
           floor(date.timeIntervalSince1970 / 30) * 30 < cursor.timeIntervalSince1970 {
            throw PhysiologyError.invalidRange
        }
        for value in input.sleepSummaries {
            let at = value.date
            let old = try model.fetch(FetchDescriptor<SleepData>(predicate: #Predicate { $0.date == at })).first
            if let old {
                old.end = value.end; old.totalSleepHours = value.asleepHours; old.inBedHours = value.inBedHours
            } else {
                model.insert(SleepData(date: at, totalSleepHours: value.asleepHours, inBedHours: value.inBedHours, end: value.end))
            }
        }
        try model.save()
        var history = ActivityHistory(steps: input.steps?.map { .init(start: $0.interval.start, end: $0.interval.end, count: $0.count) },
                                      workouts: input.workouts?.map { .init(start: $0.start, end: $0.end) })
        switch input.sleep {
        case .available(let spans): history.asleep = SleepIntervalHistory(spans.map { .init(start: $0.start, end: $0.end) })
        case .unavailable(let reason): history.sleepUnavailableReason = reason
        }
        history.sleepUnavailablePeriods = input.unavailableSleep.map { .init(start: $0.interval.start, end: $0.interval.end, reason: $0.reason) }
        history.evidenceSource = input.source; history.observedAt = input.observedAt
        var query = FetchDescriptor<PhysiologicalSample>(predicate: #Predicate { $0.timestamp <= date })
        query.sortBy = [SortDescriptor(\.timestamp)]
        history.heartReadings = try model.fetch(query).filter { AssessmentEvidence.isValidReading($0.heartRate) }.map(\.timestamp)
        let since = date.addingTimeInterval(-29 * 86400)
        let sleep = history.asleep?.intervals.map { DaySignalHistory.Sample(start: $0.start.timeIntervalSince1970, end: $0.end.timeIntervalSince1970, available: $0.end.timeIntervalSince1970) } ?? []
        func signal(_ v: DailySignal) -> DaySignalHistory.Sample {
            .init(start: v.interval.start.timeIntervalSince1970, end: v.interval.end.timeIntervalSince1970,
                  available: v.availableAt.timeIntervalSince1970, value: v.value)
        }
        history.signals = DaySignalHistory(.init(rest: input.restingHeartRate.map(signal), breathing: input.respiratoryRate.map(signal), sleep: sleep), since: since, through: date)
        // Same daily, completed-day baseline refresh as the app. No seeded minima.
        try BaselineEngine(modelContext: model).refresh(at: date, history: history)
        try Task.checkCancellation()
        let coordinator = CatchUpCoordinator(container: container, activity: { history.state(at: $0) })
        coordinator.afterTick = afterCatchUpTick
        coordinator.asleepHistory = history.asleep
        coordinator.sleepUnavailableReason = history.sleepUnavailableReason
        coordinator.sleepUnavailablePeriods = history.sleepUnavailablePeriods
        coordinator.signals = history.signals
        coordinator.activityEvidenceSource = history.evidenceSource
        coordinator.contextObservedAt = history.observedAt
        coordinator.contextEvents = input.events.map { event in
            let kind: String, classification: String, hours: Double
            switch event.kind {
            case .caffeine: kind = "caffeine"; classification = "unsure"; hours = 1.5
            case .medication(let c, let d): kind = "medication"; classification = c.rawValue; hours = d.hours
            }
            return .init(id: event.id, kind: kind, medicationClass: classification, timestamp: event.timestamp,
                         availableAt: event.availableAt, windowHours: hours, deletedAt: event.deletedAt)
        }
        let result = try await coordinator.resume(at: date, budgetSeconds: budgetSeconds, maxTicks: maxTicks, chunkSize: chunkSize)
        try Task.checkCancellation()
        guard result.completed || result.ticks > 0 else { throw PhysiologyError.insufficientBudget }
        return .init(ticks: result.ticks, completed: result.completed, cursor: result.cursor, droppedBefore: result.droppedBefore)
    }

    /// Historical rows retain their actual assessment time; never restamp stale states.
    public func assessments(from start: Date, through end: Date) throws -> [PhysiologyAssessment] {
        guard !busy else { throw PhysiologyError.busy }
        guard start.timeIntervalSince1970.isFinite, end.timeIntervalSince1970.isFinite, start <= end else { throw PhysiologyError.invalidRange }
        return try ModelContext(container).fetch(FetchDescriptor<RiskSnapshot>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp <= end }, sortBy: [SortDescriptor(\.timestamp)]
        )).map { .init(timestamp: $0.timestamp, state: PhysiologyState(rawValue: $0.publishedState ?? $0.riskState) ?? .notAssessed,
            physiologicalState: PhysiologyState(rawValue: $0.riskState) ?? .notAssessed, strain: $0.strainScore,
            zHR: $0.zHR, zHRV: $0.zHRV, engineVersion: $0.engineVersion ?? PhysiologyEngine.version) }
    }

    public func decisionTraces(from start: Date, through end: Date) throws -> [PhysiologyDecisionTrace] {
        guard !busy else { throw PhysiologyError.busy }
        guard start.timeIntervalSince1970.isFinite, end.timeIntervalSince1970.isFinite, start <= end else { throw PhysiologyError.invalidRange }
        return try ModelContext(container).fetch(FetchDescriptor<RiskEngineEvaluation>(
            predicate: #Predicate { $0.timestampEvaluation >= start && $0.timestampEvaluation <= end },
            sortBy: [SortDescriptor(\.timestampEvaluation)]
        )).map { row in
            let audit = EvaluationAudit.decode(row.auditData)
            let allowance = audit?.contextAllowance.map { PhysiologyAllowance(amountBPM: $0.amountBPM,
                sourceEventID: $0.sourceEventID, windowStart: $0.windowStart, windowEnd: $0.windowEnd) }
            return .init(timestamp: row.timestampEvaluation, publishedState: PhysiologyState(rawValue: row.publishedState) ?? .notAssessed,
                preliminaryState: PhysiologyState(rawValue: row.computedState) ?? .notAssessed,
                heartRate: row.currentHR, hrvSDNN: AssessmentEvidence.isValidReading(row.currentHRV) ? row.currentHRV : nil, zHR: row.zHR, zHRV: row.zHRV,
                score: row.riskScore, segment: row.timeSegment, source: row.source,
                elevatedSleepHR: row.elevatedSleepHR ?? false, hrvIsStale: row.hrvIsStale,
                strainBefore: audit?.strainBefore, strainAfter: audit?.strainAfter,
                sleepContext: audit?.sleepContext, sleepFallbackReason: audit?.sleepFallbackReason,
                medicationAllowance: allowance, auditJSON: row.auditData)
        }
    }

    public func baselines() throws -> [PhysiologyBaseline] {
        guard !busy else { throw PhysiologyError.busy }
        return try ModelContext(container).fetch(FetchDescriptor<BaselineSegment>(sortBy: [SortDescriptor(\.timeSegment)]))
            .map { .init(segment: $0.timeSegment, heartRateMedian: $0.meanHR, heartRateScaledMAD: $0.stdHR,
                         hrvMedian: $0.meanHRV, hrvScaledMAD: $0.stdHRV, sampleCount: $0.sampleCount, updatedAt: $0.lastUpdated) }
    }

    private static func validate(_ value: PhysiologyContext, through end: Date) throws {
        func finite(_ d: Date) -> Bool { d.timeIntervalSince1970.isFinite }
        func interval(_ v: ObservationInterval) -> Bool {
            v.start.timeIntervalSince1970.isFinite && v.end.timeIntervalSince1970.isFinite && v.start < v.end
        }
        let asleep: [ObservationInterval]
        switch value.sleep { case .available(let spans): asleep = spans
        case .unavailable(let reason): guard !reason.isEmpty else { throw PhysiologyError.invalidContext }; asleep = [] }
        guard asleep.allSatisfy({ interval($0) && $0.end <= end }), (value.workouts ?? []).allSatisfy(interval),
              value.unavailableSleep.allSatisfy({ interval($0.interval) && !$0.reason.isEmpty }),
              (value.steps ?? []).allSatisfy({ interval($0.interval) && $0.count.isFinite && $0.count >= 0 }) else { throw PhysiologyError.invalidInterval }
        guard value.sleepSummaries.allSatisfy({ finite($0.date) && finite($0.end) && $0.date <= $0.end && $0.end <= end && $0.asleepHours.isFinite && $0.inBedHours.isFinite && $0.asleepHours >= 0 && $0.inBedHours >= $0.asleepHours }),
              (value.restingHeartRate + value.respiratoryRate).allSatisfy({ interval($0.interval) && $0.value.isFinite && $0.value > 0 && finite($0.availableAt) && $0.availableAt >= $0.interval.end && $0.availableAt <= end }),
              Set(value.events.map(\.id)).count == value.events.count,
              value.events.allSatisfy({ event in
                  !event.id.isEmpty && finite(event.timestamp) && finite(event.availableAt) &&
                  event.timestamp <= event.availableAt && event.availableAt <= end &&
                  (event.deletedAt.map { finite($0) && $0 >= event.availableAt && $0 <= end } ?? true)
              }),
              value.observedAt.map({ finite($0) && $0 <= end }) ?? true else { throw PhysiologyError.invalidContext }
    }
}
