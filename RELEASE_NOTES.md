## 0.1.2

- Throw cancellation at the facade boundary and reject catch-up budgets ≤0.25 seconds. A zero-tick incomplete slice throws `insufficientBudget`, allowing hosts to reschedule instead of spinning.
- Verify cancellation after two committed chunks, rollback of a partial third chunk, durable store reopening and resumption matching an uninterrupted run.
- Add configurable ingestion bounds (default HR ≤300 bpm, SDNN ≤1,000 ms), with atomic batch rejection and no clamping or retroactive store changes.
- Anchor synthetic session fixtures to the process's local midnight and configure CI in UTC, New York, Chicago, Los Angeles and Istanbul.
- Surface the failed sleep calibration target in the root README, explain sleep-summary night labels and fallback-baseline visibility, and remove application-origin branding.
- Include CONTRIBUTING, SECURITY, DocC and Swift Package Index documentation configuration. Local DocC conversion passes; hosted indexing is not verified.

Local verification: 23 tests in Debug and Release pass in all five configured time zones; five comparator checks, documentation checks and 22 core hashes pass. These are local test results; CI verification is separate.

Decision formulas, activity policy and checkpoint identifiers are unchanged. Source header/log metadata is package-neutral. A per-session calendar API is still open; correcting fixtures is not that API. Performance/data-control changes, golden fixture migration, app-leftover cleanup and an optional HealthKit product remain subsequent work; see the [review roadmap](Documentation/INTEGRATOR-ROADMAP.md).

## 0.1.1

Explicit policy initializer for compatibility with earlier Swift toolchains; no decision changes.

# PhysiologyEngine 0.1.0

Initial public MIT-licensed Swift Package by Ehsan Azish.

- Standalone, provider-independent observation/context API.
- Personal HR and raw-SDNN baselines, sleep-aware segmentation, episode capping and existing context allowance.
- Published assessments, legacy physiological snapshot channel, decision traces and typed allowance/fallback provenance.
- Dedicated in-memory or persistent SwiftData stores, chunked catch-up, checkpoint resumption and late-sleep repair.
- No HealthKit queries, UI, billing, notifications, analytics, network calls or third-party package dependencies.
- Bundled Apple privacy manifest, Swift 6 client example and GitHub Actions workflow.
- 18 synthetic tests passed in Debug and Release; iOS, macOS, watchOS, tvOS and visionOS compilation checked.

Requires Swift 6.2+, iOS 18 / macOS 15 / watchOS 11 / tvOS 18 / visionOS 2 or newer. Apple frameworks are required; Linux and Android are not supported. This is a general-wellness algorithm, not a diagnostic or treatment system.

The source app repository and engine sources were not modified. No app Git history, assets, private exports or datasets are redistributed. See VALIDATION.md and SOURCE-PROVENANCE.md for exact verification scope and inherited limitations.
