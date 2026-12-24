import XCTest
import SwiftData
@testable import PhysiologyEngine

@MainActor final class SessionTests: XCTestCase {
    // Entirely synthetic fixtures. No participant exports or public cohort data.
    // Fixture hours must use the same local calendar as the frozen engine.
    var midnight: Date { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_736_812_800)) }
    var start: Date { midnight.addingTimeInterval(9 * 3600) }
    var end: Date { start.addingTimeInterval(3600) }
    func fixture(rise: Double = 20, gap: Bool = false) -> [PhysiologyReading] {
        var rows: [PhysiologyReading] = []
        for day in 1...7 {
            for hour in [3, 9, 15, 21] { for i in 0..<24 {
                let at = midnight.addingTimeInterval(Double(-day * 86400 + hour * 3600 + i * 30))
                rows.append(.init(timestamp: at, heartRate: (hour == 3 ? 60 : 70) + Double(i % 3), hrvSDNN: 40 + Double(i % 3), isMoving: false))
            } }
        }
        for i in -20...120 where !gap || i < 30 {
            rows.append(.init(timestamp: start.addingTimeInterval(Double(i) * 30), heartRate: i < 0 ? 71 : 71 + rise, hrvSDNN: 41, isMoving: false))
        }
        return rows
    }
    func context(missing: Bool = false, medication: Bool = false) -> PhysiologyContext {
        var spans: [ObservationInterval] = []
        for day in 0...7 {
            let night = midnight.addingTimeInterval(-Double(day) * 86400)
            spans.append(.init(start: night, end: night.addingTimeInterval(21600)))
        }
        let dose = PhysiologyContextEvent(id: "synthetic-dose", timestamp: start, availableAt: start,
            kind: .medication(classification: .stimulant, duration: .shortActing))
        return .init(steps: [], workouts: [], sleep: missing ? .unavailable(reason: "synthetic_query_error") : .available(spans),
                     events: medication ? [dose] : [], observedAt: end)
    }
    func run(_ session: PhysiologySession, at date: Date, context: PhysiologyContext, maxTicks: Int = 2880) async throws {
        var completed = false
        for _ in 0..<200 {
            let result = try await session.advance(to: date, context: context, budgetSeconds: 120, maxTicks: maxTicks, chunkSize: 17)
            completed = result.completed
            if completed { break }
        }
        XCTAssertTrue(completed)
    }
    func testFacadeMatchesFrozenProductionOracleBitForBit() async throws {
        for (rise, missing, medication, gap) in [(20.0,false,false,false),(5.0,false,true,false),(20.0,true,false,false),(20.0,false,false,true)] {
            let rows = fixture(rise: rise, gap: gap), input = context(missing: missing, medication: medication)
            let session = try PhysiologySession(startingAt: start)
            try session.ingest(rows)
            try await run(session, at: end, context: input)
            let actual = try session.assessments(from: start, through: end)
            let oracle = try ModelContainer(for: PhysiologySession.schema, configurations: ModelConfiguration(schema: PhysiologySession.schema, isStoredInMemoryOnly: true))
            let model = ModelContext(oracle); model.autosaveEnabled = false
            for row in rows {
                try PhysiologicalSampleIngestion.merge(timestamp: row.timestamp, heartRate: row.heartRate, hrv: row.hrvSDNN,
                    isMoving: row.isMoving, source: "caller", receivedAt: row.availableAt, in: model)
            }
            let previous = start.addingTimeInterval(-30)
            let state = RiskEngineState(lastStrainUpdateTime: previous, lastStateTimestamp: previous)
            state.lastEvaluatedAt = previous; state.checkpointEngineVersion = CatchUpEngineVersion.current; state.persistenceRepairEpoch = 1
            model.insert(state); try model.save()
            var history = ActivityHistory(steps: [], workouts: [])
            if case .available(let spans) = input.sleep { history.asleep = SleepIntervalHistory(spans.map { .init(start: $0.start, end: $0.end) }) }
            if case .unavailable(let reason) = input.sleep { history.sleepUnavailableReason = reason }
            history.heartReadings = rows.map(\.timestamp)
            try BaselineEngine(modelContext: model).refresh(at: end, history: history)
            let reference = ReferenceCatchUpCoordinator(container: oracle, activity: { history.state(at: $0) })
            reference.asleepHistory = history.asleep; reference.sleepUnavailableReason = history.sleepUnavailableReason
            if medication { reference.contextEvents = [.init(id: "synthetic-dose", kind: "medication", medicationClass: "stimulant", timestamp: start, availableAt: start, windowHours: 4)] }
            let progress = try await reference.resume(at: end, budgetSeconds: 120, chunkSize: 17)
            XCTAssertTrue(progress.completed)
            let expected = try ModelContext(oracle).fetch(FetchDescriptor<RiskSnapshot>(sortBy: [SortDescriptor(\.timestamp)]))
            XCTAssertFalse(actual.isEmpty)
            XCTAssertEqual(actual.map(\.timestamp), expected.map(\.timestamp))
            XCTAssertEqual(actual.map { $0.state.rawValue }, expected.map { $0.publishedState ?? $0.riskState })
            XCTAssertEqual(actual.map { $0.physiologicalState.rawValue }, expected.map(\.riskState))
            XCTAssertEqual(actual.map { $0.strain.bitPattern }, expected.map { $0.strainScore.bitPattern })
            XCTAssertEqual(actual.map { $0.zHR.bitPattern }, expected.map { $0.zHR.bitPattern })
            XCTAssertEqual(actual.map { $0.zHRV.bitPattern }, expected.map { $0.zHRV.bitPattern })
            let traces = try session.decisionTraces(from: start, through: end)
            let expectedTraces = try ModelContext(oracle).fetch(FetchDescriptor<RiskEngineEvaluation>(sortBy: [SortDescriptor(\.timestampEvaluation)]))
            XCTAssertEqual(traces.count, expectedTraces.count)
            XCTAssertEqual(traces.map { $0.score.bitPattern }, expectedTraces.map { $0.riskScore.bitPattern })
            XCTAssertEqual(traces.map(\.publishedState.rawValue), expectedTraces.map(\.publishedState))
            XCTAssertEqual(traces.map(\.source), expectedTraces.map(\.source))
            XCTAssertTrue(traces.allSatisfy { ["live", "catchUp", "repaired"].contains($0.source ?? "") })
        }
    }
    func testChunkedReplayEqualsSinglePassWithNoDuplicateTimestamps() async throws {
        let whole = try PhysiologySession(startingAt: start), chunked = try PhysiologySession(startingAt: start)
        try whole.ingest(fixture()); try chunked.ingest(fixture())
        try await run(whole, at: end, context: context())
        try await run(chunked, at: end, context: context(), maxTicks: 13)
        let a = try whole.assessments(from: start, through: end), b = try chunked.assessments(from: start, through: end)
        XCTAssertEqual(a, b); XCTAssertEqual(b.count, Set(b.map(\.timestamp)).count)
        let count = b.count
        try await run(chunked, at: end, context: context())
        XCTAssertEqual(try chunked.assessments(from: start, through: end).count, count)
    }
    func testPersistentStoreResumesAndDoesNotReseed() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var first: PhysiologySession? = try .init(storage: .directory(directory), startingAt: start)
        try first!.ingest(fixture()); try await run(first!, at: end, context: context())
        let old = try first!.assessments(from: start, through: end)
        first = nil
        let reopened = try PhysiologySession(storage: .directory(directory), startingAt: end.addingTimeInterval(86400))
        XCTAssertEqual(try reopened.assessments(from: start, through: end), old)
        try await run(reopened, at: end, context: context())
        XCTAssertEqual(try reopened.assessments(from: start, through: end), old)
    }
    func testNoEvidenceNeverCreatesCalmAndStoresAreIsolated() async throws {
        let empty = try PhysiologySession(startingAt: start), learned = try PhysiologySession(startingAt: start)
        try learned.ingest(fixture()); try await run(learned, at: end, context: context())
        try await run(empty, at: end, context: .init())
        XCTAssertTrue(try empty.assessments(from: start, through: end).allSatisfy { $0.state == .notAssessed })
        XCTAssertTrue(try empty.decisionTraces(from: start, through: end).isEmpty)
        XCTAssertTrue(try empty.baselines().isEmpty)
        XCTAssertFalse(try learned.baselines().isEmpty)
    }
    func testValidationIsAtomicAndTimestampMergePreservesBothSignals() async throws {
        let session = try PhysiologySession(startingAt: start)
        XCTAssertThrowsError(try session.ingest([.init(timestamp: start, heartRate: 70), .init(timestamp: end, heartRate: .nan)]))
        XCTAssertThrowsError(try session.ingest([.init(timestamp: start, heartRate: 70, availableAt: start.addingTimeInterval(-1))]))
        try session.ingest([.init(timestamp: start, heartRate: 70), .init(timestamp: start, hrvSDNN: 40)])
        var bad = context(); bad.steps = [.init(start: end, end: start, count: 2)]
        do { _ = try await session.advance(to: end, context: bad); XCTFail("Invalid interval accepted") }
        catch { XCTAssertEqual(error as? PhysiologyError, .invalidInterval) }
        // Ingestion helper is the unchanged production merge implementation.
        let c = try ModelContainer(for: PhysiologySession.schema, configurations: ModelConfiguration(schema: PhysiologySession.schema, isStoredInMemoryOnly: true))
        let m = ModelContext(c)
        try PhysiologicalSampleIngestion.merge(timestamp: start, heartRate: 70, hrv: nil, source: "synthetic", in: m)
        try PhysiologicalSampleIngestion.merge(timestamp: start, heartRate: nil, hrv: 40, source: "synthetic", in: m)
        try m.save()
        let row = try XCTUnwrap(m.fetch(FetchDescriptor<PhysiologicalSample>()).first)
        XCTAssertEqual(row.heartRate, 70); XCTAssertEqual(row.hrv, 40)
        XCTAssertEqual(try m.fetchCount(FetchDescriptor<PhysiologicalSample>()), 1)
    }
    func testPublicValuesRoundTripWithoutManagedObjects() throws {
        let values = fixture()
        XCTAssertEqual(try JSONDecoder().decode([PhysiologyReading].self, from: JSONEncoder().encode(values)), values)
        XCTAssertEqual(try JSONDecoder().decode(PhysiologyContext.self, from: JSONEncoder().encode(context(medication: true))), context(medication: true))
    }

    func testOutOfOrderAdvanceAndNonFiniteQueryAreRejected() async throws {
        let session = try PhysiologySession(startingAt: start)
        do { _ = try await session.advance(to: start.addingTimeInterval(-60)); XCTFail("Backwards advance accepted") }
        catch { XCTAssertEqual(error as? PhysiologyError, .invalidRange) }
        XCTAssertThrowsError(try session.assessments(from: .init(timeIntervalSince1970: -.infinity), through: end))
    }

    func testReservedBudgetsAreRejected() async throws {
        let session = try PhysiologySession(startingAt: start)
        for budget in [0, 0.1, 0.25, -1, .nan, .infinity] {
            do { _ = try await session.advance(to: end, budgetSeconds: budget); XCTFail("Non-progressing budget accepted") }
            catch { XCTAssertEqual(error as? PhysiologyError, .invalidRange) }
        }
    }

    func testCancellationThrowsAndSessionRemainsUsable() async throws {
        let session = try PhysiologySession(startingAt: start)
        try session.ingest(fixture())
        let cancelled = Task { @MainActor in
            try await session.advance(to: end, context: context(), chunkSize: 1)
        }
        cancelled.cancel()
        do { _ = try await cancelled.value; XCTFail("Cancellation returned a retryable progress result") }
        catch { XCTAssertTrue(error is CancellationError) }
        try await run(session, at: end, context: context())
        XCTAssertFalse(try session.assessments(from: start, through: end).isEmpty)
    }

    @MainActor private final class CancellationRun {
        var session: PhysiologySession?
        var task: Task<PhysiologyProgress, Error>?
        var ticks = 0
        init(session: PhysiologySession) { self.session = session }
    }

    func testMidRunCancellationKeepsCommittedChunksAndRollsBackPartialChunk() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let active = CancellationRun(session: try .init(storage: .directory(directory), startingAt: start))
        try active.session!.ingest(fixture())
        active.session!.afterCatchUpTick = {
            active.ticks += 1
            // Two 17-tick chunks have committed. Cancel inside the third.
            if active.ticks == 37 { active.task!.cancel() }
        }
        active.task = Task { @MainActor in
            try await active.session!.advance(to: end, context: context(), budgetSeconds: 120, chunkSize: 17)
        }
        do { _ = try await active.task!.value; XCTFail("Mid-run cancellation returned progress instead of throwing") }
        catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(active.ticks, 37)
        active.session!.afterCatchUpTick = nil
        let committedThrough = start.addingTimeInterval(33 * 30)
        let prefix = try active.session!.assessments(from: start, through: end)
        let tracePrefix = try active.session!.decisionTraces(from: start, through: end)
        XCTAssertFalse(prefix.isEmpty)
        XCTAssertTrue(prefix.allSatisfy { $0.timestamp <= committedThrough })
        XCTAssertTrue(tracePrefix.allSatisfy { $0.timestamp <= committedThrough })
        active.task = nil
        active.session = nil

        // Reopen the actual store. Advancing to the committed cursor must be a
        // zero-tick no-op; this proves durability, not merely in-memory state.
        let reopened = try PhysiologySession(storage: .directory(directory), startingAt: end)
        var atCheckpoint = context(); atCheckpoint.observedAt = committedThrough
        let checkpoint = try await reopened.advance(to: committedThrough, context: atCheckpoint, budgetSeconds: 120)
        XCTAssertTrue(checkpoint.completed)
        XCTAssertEqual(checkpoint.ticks, 0)
        XCTAssertEqual(checkpoint.cursor, committedThrough)
        XCTAssertEqual(try reopened.assessments(from: start, through: end), prefix)
        XCTAssertEqual(try reopened.decisionTraces(from: start, through: end), tracePrefix)
        let resumed = try await reopened.advance(to: end, context: context(), budgetSeconds: 120, chunkSize: 17)
        XCTAssertTrue(resumed.completed)
        XCTAssertEqual(resumed.ticks, 87)
        let actual = try reopened.assessments(from: start, through: end)
        let traces = try reopened.decisionTraces(from: start, through: end)
        XCTAssertEqual(actual.count, Set(actual.map(\.timestamp)).count)
        XCTAssertEqual(traces.count, Set(traces.map(\.timestamp)).count)
        XCTAssertEqual(try reopened.assessments(from: start, through: committedThrough), prefix)

        let uninterrupted = try PhysiologySession(startingAt: start)
        try uninterrupted.ingest(fixture())
        try await run(uninterrupted, at: end, context: context())
        XCTAssertEqual(actual, try uninterrupted.assessments(from: start, through: end))
        let expectedTraces = try uninterrupted.decisionTraces(from: start, through: end)
        XCTAssertEqual(traces.map(\.timestamp), expectedTraces.map(\.timestamp))
        XCTAssertEqual(traces.map(\.publishedState), expectedTraces.map(\.publishedState))
        XCTAssertEqual(traces.map { $0.score.bitPattern }, expectedTraces.map { $0.score.bitPattern })
    }

    func testReadingLimitsRejectOutliersBeforeAnyBatchWrite() async throws {
        let session = try PhysiologySession(startingAt: start)
        for bad in [PhysiologyReading(timestamp: start, heartRate: 5_000),
                    PhysiologyReading(timestamp: start, hrvSDNN: 1_001)] {
            XCTAssertThrowsError(try session.ingest([.init(timestamp: end, heartRate: 70), bad])) {
                XCTAssertEqual($0 as? PhysiologyError, .invalidReading)
            }
        }
        // A rejected batch must not leave the valid first row behind. If it
        // did, the production retain-on-conflict rule would retain 70 here.
        try session.ingest(fixture())
        try await run(session, at: end, context: context())
        let whole = try PhysiologySession(startingAt: start)
        try whole.ingest(fixture()); try await run(whole, at: end, context: context())
        XCTAssertEqual(try session.assessments(from: start, through: end),
                       try whole.assessments(from: start, through: end))
        let custom = try PhysiologySession(readingLimits: .init(maximumHeartRate: 200, maximumHRVSDNN: 500))
        try custom.ingest([.init(timestamp: start, heartRate: 200, hrvSDNN: 500)])
        XCTAssertThrowsError(try custom.ingest([.init(timestamp: end, heartRate: 201)]))
        XCTAssertThrowsError(try PhysiologySession(readingLimits: .init(maximumHeartRate: .nan, maximumHRVSDNN: 500)))
    }

    func testFixtureAndProcessTimeZoneAgree() {
        XCTAssertEqual(Calendar.current.component(.hour, from: midnight), 0)
        XCTAssertEqual(Calendar.current.component(.hour, from: start), 9)
        if let identifier = ProcessInfo.processInfo.environment["TZ"], let zone = TimeZone(identifier: identifier) {
            XCTAssertEqual(Calendar.current.timeZone.secondsFromGMT(for: start), zone.secondsFromGMT(for: start))
        }
    }

    func testMissingHRVRemainsNilInPublicTrace() async throws {
        let session = try PhysiologySession(startingAt: start)
        let rows = fixture().map { row in
            PhysiologyReading(timestamp: row.timestamp, heartRate: row.heartRate,
                hrvSDNN: row.timestamp >= midnight ? nil : row.hrvSDNN, isMoving: row.isMoving)
        }
        try session.ingest(rows)
        try await run(session, at: end, context: context())
        let traces = try session.decisionTraces(from: start, through: end)
        XCTAssertFalse(traces.isEmpty)
        XCTAssertTrue(traces.allSatisfy { $0.hrvSDNN == nil && $0.hrvIsStale })
    }

    func testLateSleepReusesRepairAndPreservesUniqueEvidence() async throws {
        let session = try PhysiologySession(startingAt: start)
        try session.ingest(fixture())
        try await run(session, at: end, context: context(missing: true))
        let before = try session.decisionTraces(from: start, through: end)
        XCTAssertFalse(before.isEmpty)
        XCTAssertTrue(before.allSatisfy { $0.sleepFallbackReason == "synthetic_query_error" })
        try await run(session, at: end, context: context())
        let after = try session.decisionTraces(from: start, through: end)
        XCTAssertTrue(after.contains { $0.source == "repaired" })
        XCTAssertEqual(after.count, Set(after.map(\.timestamp)).count)
        XCTAssertTrue(after.allSatisfy { $0.sleepFallbackReason == nil })
        let snapshots = try session.assessments(from: start, through: end)
        XCTAssertEqual(snapshots.count, Set(snapshots.map(\.timestamp)).count)
    }

    func testFacadeExposesMedicationAllowanceWithoutChangingRawZHR() async throws {
        let session = try PhysiologySession(startingAt: start)
        try session.ingest(fixture(rise: 20))
        try await run(session, at: end, context: context(medication: true))
        let traces = try session.decisionTraces(from: start, through: end)
        XCTAssertFalse(traces.isEmpty)
        XCTAssertTrue(traces.allSatisfy { $0.medicationAllowance?.amountBPM == 6 })
        XCTAssertTrue(traces.allSatisfy { $0.medicationAllowance?.sourceEventID == "synthetic-dose" })
        XCTAssertTrue(traces.contains { $0.zHR > 3 })
        XCTAssertTrue(traces.contains { $0.publishedState == .high })
    }

    func testSleepEpisodeCapPreservesFreshLowHRVOverride() async throws {
        let sleepStart = midnight.addingTimeInterval(2 * 3600)
        let sleepEnd = sleepStart.addingTimeInterval(3600)
        let wake = midnight.addingTimeInterval(7 * 3600)
        for hrv in [41.0, 10.0] {
            let session = try PhysiologySession(startingAt: sleepStart)
            var rows = fixture().filter { $0.timestamp < midnight }
            for tick in -20...120 {
                rows.append(.init(timestamp: sleepStart.addingTimeInterval(Double(tick) * 30), heartRate: 91, hrvSDNN: hrv, isMoving: false))
            }
            try session.ingest(rows)
            var input = context(); input.observedAt = wake
            try await run(session, at: wake, context: input)
            let traces = try session.decisionTraces(from: sleepStart, through: sleepEnd)
            XCTAssertFalse(traces.isEmpty)
            if hrv == 41 {
                XCTAssertTrue(traces.allSatisfy { [.calm, .mild].contains($0.publishedState) })
                XCTAssertTrue(traces.contains { $0.elevatedSleepHR })
            } else { XCTAssertTrue(traces.contains { $0.publishedState == .high }) }
        }
    }
}
