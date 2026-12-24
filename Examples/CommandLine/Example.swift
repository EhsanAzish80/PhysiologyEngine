import Foundation
import PhysiologyEngine

@main struct SyntheticExample {
    @MainActor static func main() async throws {
        let midnight = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_736_812_800))
        let start = midnight.addingTimeInterval(9 * 3600)
        let end = start.addingTimeInterval(30 * 60)
        var readings: [PhysiologyReading] = []
        var asleep: [ObservationInterval] = []
        for day in 0...7 {
            let night = midnight.addingTimeInterval(-Double(day) * 86400)
            asleep.append(.init(start: night, end: night.addingTimeInterval(21600)))
            if day > 0 {
                for hour in [3, 9, 15, 21] {
                    for i in 0..<24 {
                        readings.append(.init(timestamp: night.addingTimeInterval(Double(hour * 3600 + i * 30)),
                            heartRate: Double(hour == 3 ? 60 : 70) + Double(i % 3), hrvSDNN: 40 + Double(i % 3), isMoving: false))
                    }
                }
            }
        }
        for tick in -20...60 {
            readings.append(.init(timestamp: start.addingTimeInterval(Double(tick) * 30),
                heartRate: tick < 0 ? 71 : 91, hrvSDNN: 41, isMoving: false))
        }
        let session = try PhysiologySession(startingAt: start)
        try session.ingest(readings)
        let context = PhysiologyContext(steps: [], workouts: [], sleep: .available(asleep), source: "synthetic-example", observedAt: end)
        var progress: PhysiologyProgress
        var evaluatedTicks = 0
        repeat {
            progress = try await session.advance(to: end, context: context)
            evaluatedTicks += progress.ticks
        } while !progress.completed
        let output = try session.assessments(from: start, through: end)
        let counts = Dictionary(grouping: output, by: { $0.state.rawValue }).mapValues(\.count)
        print("Synthetic data only — no HealthKit, exports or network")
        print("Engine: \(PhysiologyEngine.version)")
        print("Ready baseline segments: \(try session.baselines().map(\.segment).joined(separator: ", "))")
        print("Evaluated 30-second ticks: \(evaluatedTicks)")
        print("Stored assessment snapshot counts, not state-minutes: \(counts)")
        if let last = output.last { print("Last state: \(last.state.rawValue); strain: \(last.strain)") }
    }
}
