import Foundation

/// Software ingestion bounds, not clinical reference ranges. Hosts may choose
/// different finite positive upper bounds for a validated sensor/measurement path.
public struct PhysiologyReadingLimits: Equatable, Sendable {
    public let maximumHeartRate: Double
    public let maximumHRVSDNN: Double
    public static let standard = Self(maximumHeartRate: 300, maximumHRVSDNN: 1_000)
    public init(maximumHeartRate: Double, maximumHRVSDNN: Double) {
        self.maximumHeartRate = maximumHeartRate
        self.maximumHRVSDNN = maximumHRVSDNN
    }
}

/// A caller-supplied observation. HR is beats/minute; HRV is raw SDNN in milliseconds.
/// Never mix SDNN with RMSSD in a participant's history.
public struct PhysiologyReading: Codable, Equatable, Sendable {
    public let timestamp: Date
    public let heartRate: Double?
    public let hrvSDNN: Double?
    public let isMoving: Bool?
    public let availableAt: Date
    public init(timestamp: Date, heartRate: Double? = nil, hrvSDNN: Double? = nil,
                isMoving: Bool? = nil, availableAt: Date? = nil) {
        self.timestamp = timestamp; self.heartRate = heartRate; self.hrvSDNN = hrvSDNN
        self.isMoving = isMoving; self.availableAt = availableAt ?? timestamp
    }
}

public struct ObservationInterval: Codable, Equatable, Sendable {
    public let start: Date
    public let end: Date
    public init(start: Date, end: Date) { self.start = start; self.end = end }
}

public struct StepInterval: Codable, Equatable, Sendable {
    public let interval: ObservationInterval
    public let count: Double
    public init(start: Date, end: Date, count: Double) {
        interval = .init(start: start, end: end); self.count = count
    }
}

public enum SleepContext: Codable, Equatable, Sendable {
    /// Known asleep intervals, not time in bed. An empty list means known awake.
    case available([ObservationInterval])
    /// Missing permission, failed query, no records or records not delivered yet.
    case unavailable(reason: String)
}

public struct UnavailableSleepInterval: Codable, Equatable, Sendable {
    public let interval: ObservationInterval
    public let reason: String
    public init(start: Date, end: Date, reason: String) {
        interval = .init(start: start, end: end); self.reason = reason
    }
}

public struct DailySleepSummary: Codable, Equatable, Sendable {
    /// Night label in the prior completed calendar day. To attribute an overnight
    /// summary to wake day D, use midnight of D-1 in the engine's local calendar.
    /// The separate `end` is the actual wake/end timestamp on D.
    public let date: Date
    public let end: Date
    public let asleepHours: Double
    public let inBedHours: Double
    public init(date: Date, end: Date, asleepHours: Double, inBedHours: Double) {
        self.date = date; self.end = end; self.asleepHours = asleepHours; self.inBedHours = inBedHours
    }
}

public struct DailySignal: Codable, Equatable, Sendable {
    public let interval: ObservationInterval
    public let availableAt: Date
    public let value: Double
    public init(start: Date, end: Date, availableAt: Date, value: Double) {
        interval = .init(start: start, end: end); self.availableAt = availableAt; self.value = value
    }
}

public struct PhysiologyContext: Codable, Equatable, Sendable {
    /// nil = unavailable query; [] = queried successfully with no events. The
    /// upstream activity policy may still infer stationarity from recent HR.
    public var steps: [StepInterval]?
    public var workouts: [ObservationInterval]?
    public var sleep: SleepContext
    /// Use these when older sleep is known but the current night is still missing.
    public var unavailableSleep: [UnavailableSleepInterval]
    public var sleepSummaries: [DailySleepSummary]
    public var restingHeartRate: [DailySignal]
    public var respiratoryRate: [DailySignal]
    public var events: [PhysiologyContextEvent]
    public var source: String
    public var observedAt: Date?
    public init(steps: [StepInterval]? = nil, workouts: [ObservationInterval]? = nil,
                sleep: SleepContext = .unavailable(reason: "not_provided"),
                unavailableSleep: [UnavailableSleepInterval] = [], sleepSummaries: [DailySleepSummary] = [],
                restingHeartRate: [DailySignal] = [], respiratoryRate: [DailySignal] = [],
                events: [PhysiologyContextEvent] = [], source: String = "caller", observedAt: Date? = nil) {
        self.steps = steps; self.workouts = workouts; self.sleep = sleep
        self.unavailableSleep = unavailableSleep; self.sleepSummaries = sleepSummaries
        self.restingHeartRate = restingHeartRate; self.respiratoryRate = respiratoryRate
        self.events = events; self.source = source; self.observedAt = observedAt
    }
}

public struct PhysiologyContextEvent: Codable, Equatable, Sendable {
    public enum MedicationClass: String, Codable, Sendable { case stimulant, nonStimulant, unsure }
    public enum Duration: String, Codable, Sendable {
        case shortActing, extendedRelease, other
        var hours: Double { switch self { case .shortActing: 4; case .extendedRelease: 10; case .other: 6 } }
    }
    public enum Kind: Codable, Equatable, Sendable {
        case caffeine
        case medication(classification: MedicationClass, duration: Duration)
    }
    public let id: String
    public let timestamp: Date
    public let availableAt: Date
    public let kind: Kind
    public let deletedAt: Date?
    public init(id: String, timestamp: Date, availableAt: Date, kind: Kind, deletedAt: Date? = nil) {
        self.id = id; self.timestamp = timestamp; self.availableAt = availableAt
        self.kind = kind; self.deletedAt = deletedAt
    }
}

/// Published state, not a diagnosis or a measure of how a person feels.
public enum PhysiologyState: String, Codable, Equatable, Sendable {
    case calm = "Green", mild = "Yellow", moderate = "Orange", high = "Red"
    case notAssessed = "Not assessed"
}

public struct PhysiologyAssessment: Codable, Equatable, Sendable {
    public let timestamp: Date
    public let state: PhysiologyState
    /// Legacy physiological snapshot channel. Display `state` (published) in UI.
    public let physiologicalState: PhysiologyState
    public let strain: Double
    public let zHR: Double
    public let zHRV: Double
    public let engineVersion: String
}

public struct PhysiologyDecisionTrace: Codable, Equatable, Sendable {
    public let timestamp: Date
    public let publishedState: PhysiologyState
    public let preliminaryState: PhysiologyState
    public let heartRate: Double
    /// nil means HRV was absent, rather than a fabricated zero-ms observation.
    public let hrvSDNN: Double?
    public let zHR: Double
    public let zHRV: Double
    public let score: Double
    public let segment: String
    public let source: String?
    public let elevatedSleepHR: Bool
    public let hrvIsStale: Bool
    public let strainBefore: Double?
    public let strainAfter: Double?
    public let sleepContext: String?
    public let sleepFallbackReason: String?
    public let medicationAllowance: PhysiologyAllowance?
    /// Versioned production provenance, baseline evidence and medication allowance.
    /// May include sensitive health information: store/share only with user consent.
    public let auditJSON: Data?
}

public struct PhysiologyAllowance: Codable, Equatable, Sendable {
    public let amountBPM: Double
    public let sourceEventID: String?
    public let windowStart: Date?
    public let windowEnd: Date?
}

public struct PhysiologyBaseline: Codable, Equatable, Sendable {
    public let segment: String
    public let heartRateMedian: Double
    /// Scaled MAD after the production floor (6 bpm Night, 3 bpm awake).
    public let heartRateScaledMAD: Double
    public let hrvMedian: Double
    /// Scaled MAD after the production 5 ms floor.
    public let hrvScaledMAD: Double
    public let sampleCount: Int
    public let updatedAt: Date
}

public struct PhysiologyProgress: Codable, Equatable, Sendable {
    public let ticks: Int
    public let completed: Bool
    public let cursor: Date?
    /// Production bounded backlog policy may drop earlier ticks. Raw inputs remain.
    public let droppedBefore: Date?
}

public enum PhysiologyError: Error, Equatable, Sendable {
    case busy
    case invalidReading
    case invalidInterval
    case invalidContext
    case invalidRange
    /// No tick could complete within the catch-up budget. Increase the budget
    /// or schedule a later attempt; do not spin in an immediate retry loop.
    case insufficientBudget
}
