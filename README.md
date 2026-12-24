# PhysiologyEngine

[![Swift version compatibility](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FEhsanAzish80%2FPhysiologyEngine%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/EhsanAzish80/PhysiologyEngine)
[![Platform compatibility](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FEhsanAzish80%2FPhysiologyEngine%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/EhsanAzish80/PhysiologyEngine)

**Apple platforms only.** SPI also tests Linux, Wasm and Android; build failures on those unsupported platforms are expected.

[Swift Package Index](https://swiftpackageindex.com/EhsanAzish80/PhysiologyEngine) · [SPI build results](https://swiftpackageindex.com/EhsanAzish80/PhysiologyEngine/builds) · [API documentation](https://swiftpackageindex.com/EhsanAzish80/PhysiologyEngine/v0.1.2/documentation/physiologyengine) · [Integration guide](Documentation/INTEGRATION.md)

A standalone Swift Package for assessing sustained changes in heart-rate and HRV readings relative to a person's own baseline, with a provider-independent public API.

**MIT licensed. No third-party package dependencies, HealthKit queries, UI, billing, network calls, analytics, notifications or automatic timers.** Your app supplies the observations and schedules work. SwiftData stores each participant's history and checkpoint locally.

This is a general-wellness algorithm, not a diagnostic or treatment system. The output describes changes in physiological evidence, not a person's emotions or a clinical stress measurement. Accuracy for a particular population, device or use case is not guaranteed. Assess suitability before deployment.

**Known calibration failure:** rolling public BIDSleep replay publishes Mild or higher during **23.2% of asleep ticks**, above the original **<10%** target. Night floor 6 is only a partial improvement. See the [reproduced control](Documentation/CONTROL-REPRODUCTION.md) and [sleep investigation](Documentation/SLEEP-INVESTIGATION.md); no candidate fix has been promoted.

## Showcase

### From synthetic readings to explainable history

The included [runnable example](Examples/CommandLine/Example.swift) generates fictitious history, learns baselines, then processes a sustained HR rise. Your app supplies the observations and context; the package owns the stateful evaluation and checkpointing.

```mermaid
flowchart LR
    A["Synthetic history<br/>HR + raw SDNN"] --> B["Learn personal<br/>segment baselines"]
    B --> C["Process synthetic HR rise<br/>30-second catch-up ticks"]
    C --> D["Published assessments<br/>with original timestamps"]
    C --> E["Decision traces<br/>baseline, evidence, context"]
    C --> F["Durable checkpoint<br/>cancel and resume"]
```

**Synthetic workflow illustration, not a measured participant timeline.** Run `swift run PhysiologyExample` to inspect actual example output. Stored snapshot counts are not state-minutes. See the [integration guide](Documentation/INTEGRATION.md) for input availability, sleep and coverage rules.

### Public replay: improvement with an unresolved target

![Historical public BIDSleep rolling comparison of asleep Mild-or-higher share; selected Night floor 6 remains above the 10 percent target](Documentation/figures/night-candidates.svg)

**Historical public aggregate, not private app data.** The selected Night floor 6 reduced rolling asleep ≥Mild from **32.1981% to 23.1977%** across 206 scored nights from 47 BIDSleep subjects. The original **<10% target remains failed**. Other plotted variants were not selected or were rejected; none is a runtime option. The v0.1.1 production-arm reproduction retained the 23.1977% result. See [denominators and results](Documentation/PUBLIC-REPLAY.md), [figure provenance](Documentation/FIGURES.md), [dataset attribution](Documentation/SOURCES.md) and the [residual investigation](Documentation/SLEEP-INVESTIGATION.md).

### Engineering evidence

| Check | Recorded evidence | What it establishes |
|---|---|---|
| Fixed production control | **495/495 trace files byte-identical; 494,398 ticks** | v0.1.1 core parity with the retained prepared public-input replay; not a new raw-data preparation or clinical validation. |
| Package regressions | **23 tests in Debug and Release across five time zones** | Synthetic extraction, boundaries, persistence, missing evidence and integrator regression coverage. |
| Mid-run cancellation | Cancel at tick 37 after two 17-tick chunks save; reopen at the 34-tick cursor and resume | Partial-chunk rollback and durable resumption matching uninterrupted execution. |
| Release CI | Five time-zone test jobs and four unsigned Apple-platform builds passed | Tested build/runtime configurations; not physical-device qualification. |

Read the [control reproduction report](Documentation/CONTROL-REPRODUCTION.md), [release notes](RELEASE_NOTES.md) and [v0.1.2 CI results](https://github.com/EhsanAzish80/PhysiologyEngine/actions/runs/51558595807). Source comments/log metadata changed in 0.1.2; decision formulas and checkpoint identifiers did not. Broader clinical/device validation, performance work and data-control APIs remain open in the [roadmap](Documentation/INTEGRATOR-ROADMAP.md).

## Requirements

- Swift 6.2 or newer; Apple platforms only.
- iOS 18+, macOS 15+, watchOS 11+, tvOS 18+, visionOS 2+.
- SwiftData, Foundation, Combine, OSLog and CryptoKit are Apple system dependencies.
- Linux and Android are **not** supported by this release.

The model's raw HRV input is **SDNN in milliseconds**. Do not substitute RMSSD or mix HRV metrics; RMSSD mode is not part of this release. Missing HRV must remain nil, never synthesized.

## Install

In Xcode, add `https://github.com/EhsanAzish80/PhysiologyEngine` as a package dependency and select the `PhysiologyEngine` library.

Or in `Package.swift`:

```swift
.package(url: "https://github.com/EhsanAzish80/PhysiologyEngine.git",
         .upToNextMinor(from: "0.1.2"))
```

## Use

```swift
import Foundation
import PhysiologyEngine

@MainActor
func process(readings: [PhysiologyReading],
             context: PhysiologyContext,
             firstTick: Date,
             now: Date,
             participantDirectory: URL) async throws -> [PhysiologyAssessment] {
    let session = try PhysiologySession(
        storage: .directory(participantDirectory),
        startingAt: firstTick
    )
    try session.ingest(readings)
    var progress: PhysiologyProgress
    repeat {
        progress = try await session.advance(to: now, context: context)
        // Between incomplete calls the host may yield/schedule another slice.
    } while !progress.completed
    return try session.assessments(from: firstTick, through: now)
}
```

For an observation:

```swift
let reading = PhysiologyReading(
    timestamp: measuredAt,
    heartRate: 72,       // bpm, optional
    hrvSDNN: nil,        // ms, optional; never manufacture an HRV reading
    isMoving: false,     // unknown is nil
    availableAt: receivedAt
)
```

Ingestion rejects non-finite/non-positive values and, by default, HR >300 bpm or SDNN >1,000 ms. These are configurable **software ingestion bounds**, not clinical reference ranges or sensor-quality validation. Set `readingLimits:` on the session to match a validated measurement path. A rejected batch writes nothing; readings are never silently clamped. Limits apply to new ingestion, not retroactive cleanup of an existing store. Non-nil mistakes already stored cannot yet be corrected through this API.

Provide real movement evidence. `steps: nil` / `workouts: nil` means the query is unavailable; an empty array means a successful query with no events. The preserved production activity policy infers stationarity when there is recent HR and no positive steps/workout evidence, even if those queries are unavailable. The High-HR override also permits unknown activity; it suppresses explicitly moving activity. Do not treat missing motion data as proof of rest. A reading's `isMoving` flag alone does not replace the step/workout history used by this policy. These are inherited limitations, not new SDK guarantees.

```swift
let context = PhysiologyContext(
    steps: knownSteps,
    workouts: knownWorkouts,
    sleep: .available(knownAsleepIntervals),
    unavailableSleep: missingSleepPeriods,
    sleepSummaries: knownNightSummaries,
    source: "my-sensor-adapter",
    observedAt: receivedAt
)
```

Sleep intervals mean **asleep**, not in-bed. Do not infer an asleep interval from a clock range. Use `.unavailable(reason:)` for denied access, query failure, absent records or sleep not yet delivered. When older sleep is available but the current night is missing, supply `unavailableSleep` for the affected period. An available empty asleep list explicitly means known awake; it is not a missing-data fallback.

Pass all known history needed for learning and repair, not just the newest step or sleep interval. Inputs are not fetched or inferred by the SDK. Daily resting-HR and respiratory observations are optional. `DailySleepSummary` supplies the separate overnight-duration input; asleep intervals supply baseline segmentation and the episode cap. Neither replaces the other.

### Learning and states

Baseline learning uses the engine's existing prior-completed-day window, stationarity filtering and minimum evidence. A segment normally needs at least 20 HR observations across 3 days and 3 HRV observations in its relevant HRV pool. Awake HRV is pooled; Night HRV is separate. New/HR-only histories may remain Not assessed. The SDK does not silently seed population baselines or loosen readiness.

`PhysiologyAssessment` exposes timestamp, published `state`, the separate legacy `physiologicalState` channel, strain, zHR/zHRV and engine version. **Display the published `state`**, not the legacy channel. Values are `.calm`, `.mild`, `.moderate`, `.high` or `.notAssessed`. These are stored snapshots at the existing change/periodic cadence, not one output per 30-second tick. Counting snapshot rows is not a calculation of state-minutes. No evidence is never a fabricated Calm reading. During a gap, the last historical assessment retains its old timestamp; the host must show freshness and coverage honestly and must not extend a state indefinitely through missing readings.

`baselines()` returns segment medians, robust spreads and counts. `decisionTraces(from:through:)` returns published and preliminary states, the existing evaluation cadence, state/score evidence and versioned `auditJSON`, including sleep fallback and medication allowance provenance. Absent HRV stays nil in the public trace. Traces are **not** a row for every tick: the production cadence records changes and periodic evidence. They may contain sensitive health information.

### Persistence, threading and repair

- Keep **one session per participant/store** and one writer for that store. Never open the same store with two sessions concurrently. Calls are MainActor-isolated; reentrant work while evaluation awaits throws `.busy` rather than racing.
- `.memory` is useful for tests or short-lived processing. `.directory(URL)` creates `PhysiologyEngine.store`; the caller chooses a private location and its protection/backup policy. The library does not erase stores or prune raw history automatically. Your application must implement consent, retention and deletion appropriate to its use.
- `startingAt` seeds only a fresh store; existing checkpoints always win. Omitting it uses the production catch-up default (bounded preceding-day window).
- Advance chronologically. A target earlier than the committed cursor is rejected; late-context repair is requested by supplying updated history at the current/newer target, not by manually winding the public clock backwards.
- Catch-up evaluates at 30-second ticks and commits chunks. Cancellation and budget expiry resume from a completed chunk. `PhysiologyProgress.droppedBefore` exposes the production bounded-backlog policy; a completed result does not mean arbitrary historical backlog was evaluated. Inspect this value.
- `advance` throws `CancellationError` on task cancellation. Catch-up budgets must be finite and **>0.25 seconds**; smaller budgets cannot leave the coordinator's save reserve. If a valid budget completes no tick, `.insufficientBudget` stops immediate retry loops: increase the budget or reschedule. Committed chunks survive cancellation. The budget currently covers catch-up, **not** baseline preparation, history fetches or ingestion; it is not a bound on MainActor occupancy.
- Late sleep context and changed historical samples reuse the existing rewind/repair rules. Engine-version changes reuse the existing 24-hour repair path. This is not a second live-evaluation job.
- Baselines refresh at the supplied wake date using prior completed days, matching the app's orchestration. This is not an arbitrary strictly-causal research replay: for such research, advance chronologically and deliver only the observations/context available at that time. Do not pre-load future information or compare different time-zone calendars as if identical.
- Calendar segmentation follows the device's current calendar/time zone. This release does not override the process time zone or provide per-session time zones.
- Ingestion validates a batch before writing, merges independent signals at one timestamp, and retains existing non-nil values on conflict. It does not support correcting a non-nil HR value through ingest; do not use it as a general observation-editing API.
- The core uses Apple's OSLog. It has no remote telemetry. Review local logging/export behavior for your host's privacy requirements.

### Privacy manifest

The package bundles `PrivacyInfo.xcprivacy`: no tracking or SDK collection, `C56D.1` for caller-requested local preferences used during engine processing, and `35F9.1` for elapsed-work/budget timing. It does not send preferences, health readings or raw boot-clock values off-device. The host remains responsible for its own app disclosures, permissions, exports and other SDKs. See [Apple's required-reason API guidance](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api).

### Medication context

`PhysiologyContextEvent` supports explicit medication class and duration, or caffeine. Only explicitly classified stimulants receive the existing temporary 6-bpm load-channel allowance, with the existing taper/max-overlap behavior. Caffeine gets zero allowance. The raw High-HR override is unchanged. No medication names, dosages or clinical effects are inferred. These are algorithm parameters, not medication guidance.

## Run the synthetic example

```sh
swift run PhysiologyExample
```

The example generates its own fictitious history, learns real baselines, advances the engine and prints synthetic results. It does not read HealthKit or local health exports.

## Test

```sh
swift test
swift test -c release
```

If building on an external scratch volume, pass `--scratch-path /your/scratch/path`. No downloaded datasets are required. Tests compare the facade with test-only frozen production sources using synthetic inputs, including bit patterns for strain and z-scores, checkpoint resumption, no-evidence behavior and participant isolation. This verifies extraction correctness; it is not clinical validation.

Package version: `0.1.2`. Decision behavior is unchanged from 0.1.1. See [source provenance](SOURCE-PROVENANCE.md) for source hashes and non-decision adaptations. Frozen test-oracle identifiers are renamed solely to coexist with the core.

The package defines the `CATCHUP_BENCH` compilation symbol only to exclude an app-specific DEBUG probe callback. That symbol does not alter decision formulas, thresholds or persistence behavior in these sources.

The legacy core compiles in Swift 5 language mode with a Swift 6.2+ toolchain; the public example compiles in Swift 6 mode to check client interoperability.

## License

[MIT](LICENSE), copyright Ehsan Azish. Commercial and closed-source use is permitted subject to the MIT notice requirements. No Apple frameworks, datasets, participant exports, app assets or third-party licensed recordings are redistributed.

See [CONTRIBUTING](CONTRIBUTING.md) for development checks and [SECURITY](SECURITY.md) for reporting concerns. The package includes a DocC catalog and Swift Package Index documentation configuration. [Hosted API documentation for v0.1.2](https://swiftpackageindex.com/EhsanAzish80/PhysiologyEngine/v0.1.2/documentation/physiologyengine) is available on Swift Package Index; the [repository integration guide](Documentation/INTEGRATION.md) covers end-to-end usage.

## Detailed documentation and engineering evidence

Read the [developer and evidence guide](Documentation/README.md) for integration, decision rules, the December engineering decision history, public-cohort replay tables and graphs, rejected experiments, test coverage and unresolved limits. Public replay results are historical reports, not a new package cohort run; private participant data and derived graphs are excluded.
