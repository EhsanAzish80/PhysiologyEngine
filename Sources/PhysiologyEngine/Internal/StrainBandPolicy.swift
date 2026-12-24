import Foundation

/// High is deliberately not a band: its independent signal override is unchanged.
nonisolated enum StrainBand: String {
    case calm, mild, moderate
    var riskState: RiskState {
        switch self { case .calm: return .green; case .mild: return .yellow; case .moderate: return .orange }
    }
}

nonisolated enum StrainBandPolicy {
    /// Legacy stores have no exit-band history. Initialize from entry thresholds only.
    static func initial(strain: Double) -> StrainBand {
        if strain >= 90 { return .moderate }
        if strain >= 20 { return .mild }
        return .calm
    }
    static func next(strain: Double, previous: StrainBand) -> StrainBand {
        if strain >= 90 { return .moderate }
        if previous == .moderate && strain >= 75 { return .moderate }
        if previous != .calm && strain >= 15 { return .mild }
        return strain >= 20 ? .mild : .calm
    }
}
