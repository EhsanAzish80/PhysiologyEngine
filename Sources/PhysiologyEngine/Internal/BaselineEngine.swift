//
//  BaselineEngine.swift
//  AutonomicADHDMonitor
//
//  Computes personalized physiological baselines from 28 completed calendar days of data.
//  Groups samples by time-of-day and activity state, calculates statistics.
//
//  Created on 1/28/26.
//

import Foundation
import SwiftData
import OSLog
import Combine

/// Existing mean/std fields retain their schema and now store robust estimates.
@MainActor
final class BaselineEngine: ObservableObject {
    private let modelContext: ModelContext
    private let logger = Logger(subsystem: "com.neuroease.AutonomicADHDMonitor", category: "BaselineEngine")

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    static func modeMismatch(context:ModelContext)->Bool {
        guard let rows=try? context.fetch(FetchDescriptor<BaselineSegment>()) else{return true}
        if EngineFeatureFlags.sleepAwareBaseline {
            if EngineFeatureFlags.perSegmentReadiness {
                return rows.contains{$0.activityState=="Resting" && $0.calculationVersion != EngineFeatureFlags.baselineVersion}
            }
            return rows.filter{$0.activityState=="Resting" && $0.calculationVersion==EngineFeatureFlags.baselineVersion}.count != 4
        }
        return rows.contains{$0.calculationVersion != nil}
    }
    func shouldRecomputeBaselines() -> Bool {
        if Self.modeMismatch(context:modelContext){return true}
        var query = FetchDescriptor<BaselineSegment>(sortBy: [SortDescriptor(\.lastUpdated, order: .reverse)])
        query.fetchLimit = 1
        guard let latest = try? modelContext.fetch(query).first else { return true }
        return latest.lastUpdated < Calendar.current.startOfDay(for: Date())
    }

    // Isolate rollback from unsaved changes elsewhere in the app.
    func refresh(at now: Date, history: ActivityHistory? = nil, beforeSave: () throws -> Void = {}) throws {
        let calendar = Calendar.current
        let end = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -28, to: end) else { return }
        let context = ModelContext(modelContext.container)
        context.autosaveEnabled = false
        let samples = try context.fetch(FetchDescriptor<PhysiologicalSample>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end }))
        let old = try context.fetch(FetchDescriptor<BaselineSegment>())
        var activity = history ?? ActivityHistory(steps:[],workouts:[])
        activity.heartReadings = samples.filter { Self.valid($0.heartRate) }.map(\.timestamp)
        if EngineFeatureFlags.sleepAwareBaseline {
            guard let sleep=activity.asleep else{return}
            let rows=samples.map{sample in SleepAwareBaselinePolicy.Reading(date:sample.timestamp,hr:sample.heartRate,hrv:sample.hrv,stationary:activity.state(at:sample.timestamp) == .stationary)}
            let parameters=SleepAwareBaselinePolicy.build(rows,sleep:sleep,calendar:calendar)
            guard EngineFeatureFlags.perSegmentReadiness || parameters.count==4 else{return}
            if EngineFeatureFlags.perSegmentReadiness {
                let ready=Set(parameters.map(\.segment))
                // Withdraw stale/legacy unready rows atomically; never use them as fallback.
                for row in old where row.activityState=="Resting" && !ready.contains(row.timeSegment) {context.delete(row)}
            }
            for value in parameters {
                let existing=old.first{$0.timeSegment==value.segment && $0.activityState=="Resting"}
                let segment=existing ?? BaselineSegment(timeSegment:value.segment,activityState:"Resting")
                segment.meanHR=value.hr;segment.stdHR=value.hrSpread;segment.meanHRV=value.hrv;segment.stdHRV=value.hrvSpread
                segment.sampleCount=value.hrCount;segment.lastUpdated=now;segment.calculationVersion=EngineFeatureFlags.baselineVersion
                if existing==nil {context.insert(segment)}
            }
            guard context.hasChanges else{return}
            do {try beforeSave();try context.save()}catch{context.rollback();throw error}
            return
        }
        let groups = Dictionary(grouping: samples.filter { activity.state(at:$0.timestamp) == .stationary }) { sample in
            let time = BaselineSegment.TimeSegment.segment(for: sample.timestamp).rawValue
            let activity = BaselineSegment.ActivityState.resting.rawValue
            return SegmentKey(time: time, activity: activity)
        }
        for (key, group) in groups {
            let valid = group.filter { Self.valid($0.heartRate) || Self.valid($0.hrv) }
            let hr = valid.compactMap(\.heartRate).filter { Self.valid($0) }
            let hrv = valid.compactMap(\.hrv).filter { Self.valid($0) }
            guard hr.count >= 20, hrv.count >= 3,
                  Set(valid.map { calendar.startOfDay(for: $0.timestamp) }).count >= 3 else { continue }
            let heart = Self.robust(hr, floor: 3)
            let variability = Self.robust(hrv, floor: 5)
            guard heart.0.isFinite, heart.1.isFinite, variability.0.isFinite, variability.1.isFinite else { continue }
            let previous = old.first { $0.timeSegment == key.time && $0.activityState == key.activity }
            let segment = previous ?? BaselineSegment(timeSegment: key.time, activityState: key.activity)
            segment.calculationVersion=nil
            segment.meanHR = heart.0
            segment.stdHR = heart.1
            segment.meanHRV = variability.0
            segment.stdHRV = variability.1
            segment.sampleCount = hr.count
            segment.lastUpdated = now
            if previous == nil { context.insert(segment) }
        }
        guard context.hasChanges else { return }
        do {
            try beforeSave()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private static func valid(_ value: Double?) -> Bool {
        guard let value else { return false }
        return value.isFinite && value > 0
    }

    private static func robust(_ values: [Double], floor: Double) -> (Double, Double) {
        func median(_ input: [Double]) -> Double {
            let sorted = input.sorted()
            let mid = sorted.count / 2
            return sorted.count.isMultiple(of: 2) ? sorted[mid-1] / 2 + sorted[mid] / 2 : sorted[mid]
        }
        let center = median(values)
        return (center, max(floor, 1.4826 * median(values.map { abs($0 - center) })))
    }

    private struct SegmentKey: Hashable {
        let time: String
        let activity: String
    }
}
