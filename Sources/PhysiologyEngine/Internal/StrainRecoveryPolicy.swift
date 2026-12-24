import Foundation

/// C30H changes memory decay, never the amount of observed accumulation time.
nonisolated enum StrainRecoveryPolicy {
    static let ceiling = 150.0
    static let halfLifeMinutes = 30.0
    static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(ceiling, max(0, value))
    }
    static func wallMinutes(since previous: Date?, at now: Date) -> Double {
        guard let previous else { return 0.5 }
        let minutes = now.timeIntervalSince(previous) / 60
        return minutes.isFinite ? max(0, minutes) : 0
    }
    static func decay(strain: Double, minutes: Double) -> Double {
        strain * pow(0.5, max(0, minutes) / halfLifeMinutes)
    }
}
