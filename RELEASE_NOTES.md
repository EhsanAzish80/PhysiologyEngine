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

The NeuroEasee app repository and engine sources were not modified. No app Git history, assets, private exports or datasets are redistributed. See VALIDATION.md and SOURCE-PROVENANCE.md for exact verification scope and inherited limitations.
