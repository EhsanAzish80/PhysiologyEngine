import Foundation

nonisolated enum EngineActivity: String, Codable { case stationary, moving, unknown }

/// A positive step count or overlapping workout is movement. Empty queries are
/// unknown without HR evidence. Read denial cannot be distinguished from emptiness.
nonisolated struct ActivityEvidence {
    let stepCounts: [Double]?
    let workoutCount: Int?
    var worn: Bool = false
    var state: EngineActivity {
        if (stepCounts ?? []).contains(where: { $0.isFinite && $0 > 0 }) || (workoutCount ?? 0) > 0 { return .moving }
        guard worn else { return .unknown }
        return .stationary
    }
}

/// Evidence timers never bridge an evaluation gap over 60 seconds, nor accrue
/// five minutes from re-evaluating the same old HR sample.
nonisolated struct HighOverridePolicy: Codable {
    enum Variant: String, Codable { case persistence, hysteresis, activity }
    var variant: Variant = .activity
    private(set) var hrHigh = false
    private var enterAt: Date?
    private var exitAt: Date?
    private var lastEvaluation: Date?
    private var lastSample: Date?

    // Explicit for Swift toolchains that do not synthesize this memberwise initializer.
    init(variant: Variant = .activity) { self.variant = variant }

    mutating func evaluate(at now: Date, latestHR: Date?, zHR: Double,
                           zHRV: Double, freshHRV: Bool, activity: EngineActivity) -> Bool {
        let sampleValid = latestHR.map { $0 <= now && now.timeIntervalSince($0) <= 600 } ?? false
        let continuity = lastEvaluation.map { now.timeIntervalSince($0) >= 0 && now.timeIntervalSince($0) <= 60 } ?? true
        let monotonicSample = lastSample.map { prior in latestHR.map { $0 >= prior } ?? false } ?? true
        if !continuity || !sampleValid || !monotonicSample || !zHR.isFinite {
            hrHigh = false; enterAt = nil; exitAt = nil
        }
        lastEvaluation = now; lastSample = latestHR
        let hrAllowed = variant != .activity || activity != .moving
        if !hrAllowed { hrHigh = false; enterAt = nil; exitAt = nil }
        if sampleValid && monotonicSample && zHR.isFinite && hrAllowed {
            if !hrHigh {
                if zHR > 3 {
                    if enterAt == nil { enterAt = now }
                    if let start = enterAt, now.timeIntervalSince(start) >= 300,
                       let latestHR, latestHR.timeIntervalSince(start) >= 300 { hrHigh = true; exitAt = nil }
                } else { enterAt = nil }
            } else if variant == .persistence {
                if zHR <= 3 { hrHigh = false; enterAt = nil }
            } else if zHR < 2.5 {
                if exitAt == nil { exitAt = now }
                if let start = exitAt, now.timeIntervalSince(start) >= 120,
                   let latestHR, latestHR.timeIntervalSince(start) >= 120 {
                    hrHigh = false; enterAt = nil; exitAt = nil
                }
            } else { exitAt = nil }
        }
        return hrHigh || (freshHRV && zHRV.isFinite && zHRV < -3)
    }
}
