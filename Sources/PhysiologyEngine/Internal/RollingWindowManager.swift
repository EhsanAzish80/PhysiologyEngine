//
//  RollingWindowManager.swift
//  AutonomicADHDMonitor
//
//  Manages recent physiological data for real-time risk assessment.
//  Fetches samples from last 10 minutes, computes rolling averages.
//
//  Created on 1/28/26.
//

import Foundation
import SwiftData
import OSLog
import Combine

/// Manages rolling window of recent physiological samples
///
/// Fetches PhysiologicalSample from last 10 minutes.
/// Computes average HR and HRV for current risk assessment.
nonisolated class RollingWindowManager: ObservableObject {
    
    // MARK: - Properties
    
    var historicalSamples: HistoricalReadCache?
    private let now: () -> Date
    private let modelContext: ModelContext
    private let logger = Logger(subsystem: "com.neuroease.AutonomicADHDMonitor", category: "RollingWindow")
    
    /// Rolling window duration (10 minutes for fresh data)
    private let windowDuration: TimeInterval = 600 // 10 minutes
    
    /// Extended window for Mode B fallback (30 minutes)
    private let extendedWindowDuration: TimeInterval = 1800 // 30 minutes
    
    // MARK: - Initialization
    
    init(modelContext: ModelContext, now: @escaping () -> Date = Date.init) {
        self.now = now
        self.modelContext = modelContext
    }
    
    // MARK: - Public API
    
    /// Fetch samples from last 10 minutes
    func fetchRecentSamples() -> [PhysiologicalSample] {
        return fetchSamples(windowDuration: windowDuration)
    }
    
    /// Fetch samples from extended window (30 minutes) for Mode B fallback
    func fetchExtendedSamples() -> [PhysiologicalSample] {
        return fetchSamples(windowDuration: extendedWindowDuration)
    }
    
    /// Generic fetch for any window duration
    private func fetchSamples(windowDuration: TimeInterval) -> [PhysiologicalSample] {
        let evaluationTime = now()
        let cutoffTime = evaluationTime.addingTimeInterval(-windowDuration)
        
        if let historicalSamples {
            return historicalSamples.samples(since:cutoffTime,through:evaluationTime,reverse:true,requireHR:false)
        }
        let descriptor = FetchDescriptor<PhysiologicalSample>(
            predicate: #Predicate { sample in
                sample.timestamp >= cutoffTime && sample.timestamp <= evaluationTime
            },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        
        do {
            return try modelContext.fetch(descriptor)
        } catch {
            logger.error("❌ Failed to fetch recent samples: \(error)")
            return []
        }
    }
    
    /// Fetch recent samples and compute averages + trends
    func computeRecentMetrics() -> (averageHR: Double, averageHRV: Double, hrvSlope: Double, hrSlope: Double, hrSampleCount: Int, hrvSampleCount: Int, latestHRVTimestamp: Date?)? {
        if let historicalSamples {return historicalSamples.metrics(at:now(),window:600)}
        return computeMetrics(samples: fetchRecentSamples(), windowMinutes: 10)
    }
    
    /// Compute metrics from extended window for Mode B fallback
    func computeExtendedMetrics() -> (averageHR: Double, averageHRV: Double, hrvSlope: Double, hrSlope: Double, hrSampleCount: Int, hrvSampleCount: Int, latestHRVTimestamp: Date?)? {
        if let historicalSamples {return historicalSamples.metrics(at:now(),window:1800)}
        return computeMetrics(samples: fetchExtendedSamples(), windowMinutes: 30)
    }
    
    /// Generic metric computation for any sample set
    private func computeMetrics(samples: [PhysiologicalSample], windowMinutes: Int) -> (averageHR: Double, averageHRV: Double, hrvSlope: Double, hrSlope: Double, hrSampleCount: Int, hrvSampleCount: Int, latestHRVTimestamp: Date?)? {
        
        guard !samples.isEmpty else {
            // Log why we have no recent samples
            let allSamplesDescriptor = FetchDescriptor<PhysiologicalSample>(
                sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
            )
            if let allSamples = try? modelContext.fetch(allSamplesDescriptor),
               let mostRecent = allSamples.first {
                let age = now().timeIntervalSince(mostRecent.timestamp) / 60.0
                logger.warning("⚠️ No samples in last \(windowMinutes) min. Most recent sample is \(Int(age))min old")
            } else {
                logger.warning("⚠️ No samples in database at all")
            }
            return nil
        }
        
        logger.info("📊 Rolling window: \(samples.count) samples in last \(windowMinutes) min")
        
        // Extract HR values
        let hrValues = samples.compactMap { $0.heartRate }.filter { AssessmentEvidence.isValidReading($0) }
        
        // Extract HRV values (ignore nil)
        let hrvValues = samples.compactMap { $0.hrv }.filter { AssessmentEvidence.isValidReading($0) }
        
        guard !hrValues.isEmpty else {
            //logger.warning("⚠️ No HR data in recent samples")
            return nil
        }
        
        // Allow operation with HR-only data (HRV may be missing)
        if hrvValues.isEmpty {
            logger.info("ℹ️ No HRV data in recent samples, using HR-only")
        }
        
        let avgHR = mean(hrValues)
        let avgHRV = hrvValues.isEmpty ? 0.0 : mean(hrvValues)
        
        // Compute trends (slopes) over time
        let hrvSlope = computeSlope(samples: samples, valueExtractor: { $0.hrv })
        let hrSlope = computeSlope(samples: samples, valueExtractor: { $0.heartRate })
        
        logger.debug("📊 Recent metrics: HR=\(String(format: "%.1f", avgHR)) BPM, HRV=\(String(format: "%.1f", avgHRV)) ms, hrvSlope=\(String(format: "%.3f", hrvSlope)), hrSlope=\(String(format: "%.3f", hrSlope))")
        
        return (avgHR, avgHRV, hrvSlope, hrSlope, hrValues.count, hrvValues.count,
            samples.filter { AssessmentEvidence.isValidReading($0.hrv) }.map(\.timestamp).max())
    }
    
    /// Legacy method for backward compatibility
    func computeRecentAverages() -> (averageHR: Double, averageHRV: Double)? {
        guard let metrics = computeRecentMetrics() else { return nil }
        return (metrics.averageHR, metrics.averageHRV)
    }
    
    // MARK: - Helpers
    
    private func mean(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0.0 }
        return values.reduce(0.0, +) / Double(values.count)
    }
    
    /// Compute linear slope (trend) for a physiological metric over time
    private func computeSlope(samples: [PhysiologicalSample], valueExtractor: (PhysiologicalSample) -> Double?) -> Double {
        // Filter samples with valid values
        let validSamples = samples.compactMap { sample -> (timestamp: Double, value: Double)? in
            guard let value = valueExtractor(sample), AssessmentEvidence.isValidReading(value) else { return nil }
            return (sample.timestamp.timeIntervalSince1970, value)
        }
        
        guard validSamples.count >= 2 else { return 0.0 }
        
        // Simple linear regression: slope = covariance(x,y) / variance(x)
        let n = Double(validSamples.count)
        let meanX = validSamples.reduce(0.0) { $0 + $1.timestamp } / n
        let meanY = validSamples.reduce(0.0) { $0 + $1.value } / n
        
        var covariance = 0.0
        var varianceX = 0.0
        
        for sample in validSamples {
            let dx = sample.timestamp - meanX
            let dy = sample.value - meanY
            covariance += dx * dy
            varianceX += dx * dx
        }
        
        guard varianceX > 0 else { return 0.0 }
        
        return covariance / varianceX
    }
}
