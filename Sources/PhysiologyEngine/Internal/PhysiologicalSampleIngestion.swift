import Foundation
import SwiftData

/// Shared ingestion operations; never replace the other signal at a unique timestamp.
@MainActor
enum PhysiologicalSampleIngestion {
    static func existing(at timestamp: Date, in context: ModelContext) throws -> PhysiologicalSample? {
        var query = FetchDescriptor<PhysiologicalSample>(predicate: #Predicate { $0.timestamp == timestamp })
        query.fetchLimit = 1
        return try context.fetch(query).first
    }

    @discardableResult
    static func merge(timestamp: Date, heartRate: Double?, hrv: Double?, isMoving: Bool? = nil,
                      isInMonitoringSession: Bool? = false, source: String?, receivedAt:Date=Date(), in context: ModelContext) throws -> PhysiologicalSample {
        if let sample = try existing(at: timestamp, in: context) {
            let changed=(sample.heartRate==nil && heartRate != nil) || (sample.hrv==nil && hrv != nil) || (sample.isMoving==nil && isMoving != nil) || (sample.isInMonitoringSession != true && isInMonitoringSession==true)
            if EngineFeatureFlags.exportProvenance && changed {sample.arrivedAt=max(sample.arrivedAt ?? receivedAt,receivedAt)}
            if sample.heartRate == nil { sample.heartRate = heartRate }
            if sample.hrv == nil { sample.hrv = hrv }
            if sample.isMoving == nil { sample.isMoving = isMoving }
            if isInMonitoringSession == true { sample.isInMonitoringSession = true }
            return sample
        }
        let sample = PhysiologicalSample(timestamp: timestamp, heartRate: heartRate, hrv: hrv,
            isMoving: isMoving, isInMonitoringSession: isInMonitoringSession, source: source)
        if EngineFeatureFlags.exportProvenance {sample.arrivedAt=receivedAt}
        context.insert(sample)
        return sample
    }
}

/// The bookmark callback is unreachable when persistence throws. Injectable for failure tests.
enum IngestionBookmark {
    static func saveThenAdvance(save: () throws -> Void, advance: () -> Void) throws {
        try save()
        advance()
    }
}
