import Foundation

nonisolated enum ElevatedHRDuration {
    /// A reading supports the interval to its successor, for at most five
    /// minutes. A final point has no inferred duration without a successor.
    static func seconds(_ points: [(Date,Double)], threshold: Double, start: Date, end: Date) -> Double {
        let values = points.filter { $0.0 <= end && $0.1.isFinite && $0.1 > 0 }.sorted { $0.0 < $1.0 }
        return zip(values,values.dropFirst()).reduce(0) { total,pair in
            guard pair.0.1 > threshold else { return total }
            let until = min(end,pair.1.0,pair.0.0.addingTimeInterval(300))
            return total + max(0,until.timeIntervalSince(max(start,pair.0.0)))
        }
    }
}
