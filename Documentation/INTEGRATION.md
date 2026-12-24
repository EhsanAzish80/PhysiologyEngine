# Integrating the package

## Input contract

Use Swift 6.2 or newer and the Apple OS minimums in Package.swift. The core uses Swift 5 language mode; the example is a Swift 6 consumer. SwiftData, Combine and other Apple frameworks mean this is not currently a Linux or Android package.

`PhysiologyReading` accepts heart rate in **bpm** and HRV as **raw SDNN milliseconds**. A missing signal stays nil. Do not send zero, mix RMSSD with SDNN, fill gaps, interpolate missing physiology, or duplicate an old observation with a new timestamp. `availableAt` is when the observation became available, and cannot predate its timestamp. Ingestion merges independent signals at one timestamp and retains conflicting existing non-nil values; it is not an editing API.

Supply asleep intervals, not time in bed. `DailySleepSummary` is separate from interval membership. The SDK has no HealthKit reader; your app must obtain permissions and translate its data source. Supply positive steps and workouts as movement evidence, and preserve query availability: nil means unavailable, an empty array means a successful empty query. The inherited activity classifier can infer stationarity from recent HR; absence of steps alone is not a guarantee of rest.

## One writer, one participant directory

Create one MainActor-isolated `PhysiologySession` per participant. A directory-backed session opens its own `PhysiologyEngine.store` with CloudKit disabled. Do not open that store with a second session. Calls that race an awaited advance throw `.busy`; serialize your scheduling rather than adding a competing foreground evaluator.

`startingAt` initializes the tick cursor only in a new store. It never replaces a restored checkpoint. Use a private, app-owned directory, and handle initialization errors in your UI. The library does not read or migrate another app's database.

```swift
import Foundation
import PhysiologyEngine

@MainActor
func processBatch(directory: URL, readings: [PhysiologyReading],
                  start: Date, target: Date,
                  context: PhysiologyContext) async throws -> [PhysiologyAssessment] {
    let session = try PhysiologySession(storage: .directory(directory), startingAt: start)
    try session.ingest(readings)
    var progress: PhysiologyProgress
    repeat {
        progress = try await session.advance(to: target, context: context,
                                             budgetSeconds: 1, maxTicks: 256,
                                             chunkSize: 64)
        // In a real app, schedule the next slice cooperatively if incomplete.
        // Record progress.droppedBefore; do not portray skipped backlog as assessed.
    } while !progress.completed
    return try session.assessments(from: start, through: target)
}
```

This illustrates the API, not a background scheduler. A MainActor session can still perform synchronous work between yields. Select a budget and chunk size appropriate to your UI, persist success, and resume after cancellation or expiry. No SDK timer, notification or network request is started.

Cancellation throws `CancellationError`; do not retry within a cancelled task. Budgets ≤0.25 seconds are rejected. `.insufficientBudget` means no tick completed within a larger budget: increase it or reschedule rather than looping immediately. Already committed chunks remain resumable. Preparation and history loading happen before the catch-up budget and can still block the MainActor; this patch does not claim to fix that performance problem.

Default ingestion software limits are HR ≤300 bpm and SDNN ≤1,000 ms, with both finite and >0. A host may supply `PhysiologyReadingLimits` for its validated sensor path. These are not clinical ranges, and no values are clamped or removed from existing stores retroactively. Invalid batches are rejected before any write.

## Learning and causal operation

The production learner uses prior completed days, a 28-day window, robust medians/scaled MAD and unchanged evidence minima. A segment requires at least 20 HR readings, 3 qualifying days and 3 HRV observations in its applicable pool. Awake HRV is pooled; Night HRV is separate. One ready segment can be assessed while another remains unavailable. New or HR-only histories can remain Not assessed.

Ingest personal history before expecting a baseline, then advance forward with the context available to the host. Do not preload future observations/context and describe the result as a strictly causal live experiment. The facade refreshes baselines for the supplied target before catch-up; it is not a replacement for a daily, availability-aware research adapter. Historical public replays used their own explicit seeded/rolling protocols.

Supply **all known context needed for the learning and repair window** each time. Context is supplied as a value snapshot, not stored as a public append-only event log. An empty context on a later call does not mean “keep everything supplied previously.” Retain your source history outside the SDK as necessary.

## Sleep availability and repair

`.available([])` means the host knows the interval is awake. `.unavailable(reason:)` means sleep is missing, denied, failed or not delivered. If older sleep is known but the current night is missing, supply the known intervals plus `unavailableSleep` windows. Do not infer that an empty HealthKit read proves permission was granted.

Unavailable periods fall back to clock segments and legacy baselines; insufficient evidence stays Not assessed. When sleep arrives, provide the updated complete context and call the same advance path. Existing rewind/checkpoint logic replaces affected history atomically, without a second evaluator. Repair can change historical published states; preserve original audit evidence when your product needs decision-time validation.

`DailySleepSummary.date` is a **night label**, not the wake timestamp: on evaluation day D, the duration penalty selects summaries dated in the preceding completed calendar day `[start(D-1), start(D))`. To apply an overnight summary on wake day D, use the preceding day's local midnight for `date`, and the actual wake timestamp on D for `end`. Dating the summary on D delays its duration penalty until the next day. This documents the preserved selection rule; it does not re-key existing data. Asleep intervals independently determine baseline segmentation and the episode cap.

`baselines()` lists persisted learned rows only. Under unavailable-sleep fallback the engine can assess using runtime legacy baselines even if that list is empty; inspect decision provenance for the selected baseline. A complete typed readiness reason and pre-advance cursor query remain planned API work.

## Presentation and export

Display `PhysiologyAssessment.state`, the **published** state. `physiologicalState` is a separate legacy snapshot channel. `PhysiologyDecisionTrace.preliminaryState` is before smoothing; it is not interchangeable with the published state either.

Rows are saved on state changes and periodic cadence, not at every 30-second tick. Do not count rows as minutes. A day ring needs an explicit coverage policy, gap boundaries, freshness and Not assessed markers. Never stretch a stale Calm through an unobserved gap. Keep original measurement/assessment times when returning to Home; do not restamp stored data as new.

`decisionTraces` exposes version, provenance, baseline context, sleep fallback and allowance. `auditJSON` contains sensitive health information: omit it from ordinary application logs and share only under your own consent/export policy. The package is a local engine, not an analytics service.

## Host responsibilities

Permissions, consent, notification routing/quiet hours, user-facing explanations, background jobs, retention, encryption/data protection, complete deletion and export policy remain yours. The app's historical 90-day retention and permanent check-in rules are not automatically applied by this SDK. Close sessions before removing a directory. The package currently provides no public per-record pruning API; design and test your retention strategy before shipping long-lived stores.
