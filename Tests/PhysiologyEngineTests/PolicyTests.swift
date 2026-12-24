import XCTest
@testable import PhysiologyEngine

final class PolicyTests: XCTestCase {
    let at = Date(timeIntervalSince1970: 1_735_689_600)
    func testEvidenceAndFreshnessBoundaries() {
        XCTAssertFalse(AssessmentEvidence.isSufficient(heartRateCount: 2))
        XCTAssertTrue(AssessmentEvidence.isSufficient(heartRateCount: 3))
        XCTAssertFalse(AssessmentEvidence.isValidReading(.nan))
        XCTAssertNil(SignalStandardization.zScore(value: 0, mean: 70, spread: 3, signal: .heartRate))
        XCTAssertEqual(SignalStandardization.zScore(value: 73, mean: 70, spread: 0, signal: .heartRate), 1)
        XCTAssertTrue(HRVEvidenceAge.isFresh(sampleAt: at, evaluatedAt: at.addingTimeInterval(1199)))
        XCTAssertFalse(HRVEvidenceAge.isFresh(sampleAt: at, evaluatedAt: at.addingTimeInterval(1200)))
        XCTAssertFalse(HRVEvidenceAge.isFresh(sampleAt: at.addingTimeInterval(1), evaluatedAt: at))
        XCTAssertEqual(StrainElapsedTime.minutes(since: at, at: at.addingTimeInterval(7200)), 1)
    }
    func testSleepEpisodesEdgesAndNightFloor() {
        let sleep = SleepIntervalHistory([
            .init(start: at, end: at.addingTimeInterval(3600)),
            .init(start: at.addingTimeInterval(4800), end: at.addingTimeInterval(7200))])
        XCTAssertEqual(sleep.episodes.count, 1)
        XCTAssertFalse(sleep.isAsleep(at: at.addingTimeInterval(4000)))
        XCTAssertTrue(sleep.isInSleepEpisode(at: at.addingTimeInterval(4000)))
        XCTAssertTrue(sleep.isAdmissionEdge(at: at.addingTimeInterval(600)))
        XCTAssertFalse(sleep.isAdmissionEdge(at: at.addingTimeInterval(601)))
        XCTAssertEqual(NightHRSpreadPolicy.spread(original: 3, groups: []), 6)
        XCTAssertEqual(NightHRSpreadPolicy.spread(original: 9, groups: []), 9)
    }
    func testHighHRUsesStrictZAndAbsoluteMarginAndSuppressesMovement() {
        XCTAssertFalse(SleepAwareBaselinePolicy.hrEligible(z: 3, average: 90, median: 70))
        XCTAssertFalse(SleepAwareBaselinePolicy.hrEligible(z: 4, average: 84.99, median: 70))
        XCTAssertTrue(SleepAwareBaselinePolicy.hrEligible(z: 4, average: 85, median: 70))
        for activity in [EngineActivity.stationary, .moving, .unknown] {
            var policy = HighOverridePolicy(variant: .activity)
            var result = false
            for seconds in stride(from: 0, through: 600, by: 30) {
                let time = at.addingTimeInterval(Double(seconds))
                result = policy.evaluate(at: time, latestHR: time, zHR: 4, zHRV: 0, freshHRV: false, activity: activity)
            }
            // The shipped policy permits unknown activity; only movement blocks HR High.
            XCTAssertEqual(result, activity != .moving)
        }
    }
    func testStimulantAllowanceTapersUsesMaximumAndNeverAppliesToOtherClasses() {
        func event(_ kind: String = "medication", _ classification: String = "stimulant", id: String = "a") -> ContextAllowanceEvent {
            .init(id: id, kind: kind, medicationClass: classification, timestamp: at, availableAt: at, windowHours: 4)
        }
        XCTAssertEqual(ContextAllowancePolicy.observation(at: at, events: [event(), event(id: "b")]).amountBPM, 6)
        XCTAssertEqual(ContextAllowancePolicy.observation(at: at.addingTimeInterval(3.5 * 3600), events: [event()]).amountBPM, 3, accuracy: 1e-12)
        XCTAssertEqual(ContextAllowancePolicy.observation(at: at.addingTimeInterval(4 * 3600), events: [event()]).amountBPM, 0)
        for (kind, classification) in [("medication", "unsure"), ("medication", "nonStimulant"), ("caffeine", "stimulant")] {
            XCTAssertEqual(ContextAllowancePolicy.observation(at: at, events: [event(kind, classification)]).amountBPM, 0)
        }
        XCTAssertEqual(ContextAllowancePolicy.observation(at: at.addingTimeInterval(-1), events: [event()]).amountBPM, 0)
    }
    func testProductionBehaviorCannotBeDisabled() {
        XCTAssertTrue(EngineFeatureFlags.sleepAwareBaseline)
        XCTAssertTrue(EngineFeatureFlags.sleepEpisodeCap)
        XCTAssertTrue(EngineFeatureFlags.sleepStrainRelease)
        XCTAssertTrue(EngineFeatureFlags.sleepContextRepair)
        XCTAssertTrue(EngineFeatureFlags.perSegmentReadiness)
        XCTAssertTrue(EngineFeatureFlags.contextAllowance)
        XCTAssertTrue(EngineFeatureFlags.exportProvenance)
        XCTAssertEqual(PhysiologyEngine.version, CatchUpEngineVersion.current)
    }
}
