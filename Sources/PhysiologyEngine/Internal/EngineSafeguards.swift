import Foundation

/// Bounds only the time represented by a strain update; does not reset existing strain.
nonisolated enum StrainElapsedTime {
    static func minutes(since previous: Date?, at now: Date) -> Double {
        guard let previous else { return 0.5 }
        let seconds = now.timeIntervalSince(previous)
        guard seconds.isFinite else { return 0 }
        return min(60, max(0, seconds)) / 60
    }
}

/// Invalid inputs are unavailable evidence, never a fabricated normal measurement.
nonisolated enum SignalStandardization {
    enum Signal { case heartRate, hrv }

    static func zScore(value: Double, mean: Double, spread: Double, signal: Signal) -> Double? {
        guard value.isFinite, mean.isFinite, spread.isFinite, value > 0, mean > 0, spread >= 0 else { return nil }
        let denominator = max(spread, signal == .heartRate ? 3 : 5)
        let result = (value - mean) / denominator
        return result.isFinite ? result : nil
    }
}

nonisolated enum HRVEvidenceAge {
    // Existing NeuroEase threshold; this change corrects the clock source only.
    static let maximumAge: TimeInterval = 20 * 60

    static func isFresh(sampleAt: Date?, evaluatedAt: Date) -> Bool {
        guard let sampleAt else { return false }
        let age = evaluatedAt.timeIntervalSince(sampleAt)
        return age.isFinite && age >= 0 && age < maximumAge
    }
}

nonisolated enum AssessmentEvidence {
    static let minimumHeartRateReadings = 3
    static func isSufficient(heartRateCount: Int) -> Bool { heartRateCount >= minimumHeartRateReadings }
    static func isValidReading(_ value: Double?) -> Bool {
        value.map { $0.isFinite && $0 > 0 } ?? false
    }
}

/// Only the direction associated with increased load may trigger the extreme override.
nonisolated enum ExtremeLoadOverride {
    static func applies(zHR: Double, zHRV: Double, freshHRV: Bool) -> Bool {
        (zHR.isFinite && zHR > 3) || (freshHRV && zHRV.isFinite && zHRV < -3)
    }
}
