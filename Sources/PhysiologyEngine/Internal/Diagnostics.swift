//
//  Diagnostics.swift
//  AutonomicADHDMonitor
//
//  Global diagnostics control for production-safe logging
//  Prevents console flooding while keeping meaningful event logs
//
//  Created on 2/4/2026.
//

import Foundation
import OSLog

/// Global diagnostics control for production-safe logging
nonisolated enum Diagnostics {
    
    /// Master switch for verbose diagnostic logs
    /// Set to false for production to silence repetitive evaluation logs
    private static let setting=LockedDiagnosticSetting()
    static var isVerboseLoggingEnabled:Bool {get {setting.get()} set {setting.set(newValue)}}
    
    // MARK: - Emoji Prefixes for Easy Scanning
    
    static let newSample = "🫀"        // New HR/HRV sample received
    static let stateChange = "🧠"      // Risk state changed
    static let baselineIssue = "📉"    // Baseline missing/error
    static let notification = "🔔"     // Notification triggered
    static let appForeground = "🚀"    // App entered foreground
    static let backgroundWake = "🕰️"   // Background evaluation
    static let bootSequence = "⚡"      // Boot/initialization
    static let engineReady = "✅"       // Engine ready signal
    
    // MARK: - Logger Convenience Methods
    
    /// Log only if verbose logging is enabled
    static func verbose(_ logger: Logger, _ message: String) {
        guard isVerboseLoggingEnabled else { return }
        logger.debug("\(message)")
    }
    
    /// Always log important events (new samples, state changes, etc.)
    static func event(_ logger: Logger, _ message: String) {
        logger.info("\(message)")
    }
    
    /// Log warnings (baseline issues, missing data, etc.)
    static func warning(_ logger: Logger, _ message: String) {
        logger.warning("\(message)")
    }
    
    /// Log errors
    static func error(_ logger: Logger, _ message: String) {
        logger.error("\(message)")
    }
}

nonisolated private final class LockedDiagnosticSetting: @unchecked Sendable {
    private let lock=NSLock();private var value=false
    func get()->Bool {lock.lock();defer{lock.unlock()};return value}
    func set(_ value:Bool) {lock.lock();self.value=value;lock.unlock()}
}
