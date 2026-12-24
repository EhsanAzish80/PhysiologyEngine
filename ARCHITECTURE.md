# Integration boundaries and decision model

## Ownership

The host owns sensor permissions, queries, notification policy, background scheduling, consent, retention and user presentation. The SDK owns only its dedicated local history, baseline, evaluation and checkpoint schema. It never reads an existing app database, HealthKit store, global Keychain or a server.

`PhysiologySession` serializes ingestion and processing for one participant on the MainActor. `advance` refreshes baseline rows and runs the existing `CatchUpCoordinator`; it does not introduce a competing live timer. For interactive apps use bounded `maxTicks`, `chunkSize` and `budgetSeconds` and resume across slices. Work between yields is synchronous: MainActor isolation is a correctness boundary, not a guarantee of zero UI cost.

Use a separate private directory and session for each participant. Existing NeuroEasee/Tensly stores are **not** migrated by this package. Supply observations through the public DTOs instead. Close all sessions before deleting a participant directory; do not delete a live SwiftData store.

## Data flow

1. The app ingests timestamped HR/SDNN observations. Production merge rules preserve independent signals at a unique timestamp.
2. The app supplies complete known sleep/activity/context history for the retained learning/repair window.
3. Baselines refresh from prior completed days using the preserved 28-day policy, robust medians/scaled MAD and readiness minima.
4. The catch-up coordinator replays 30-second ticks, with one runtime state and chunked checkpoints. Duplicate timestamps are unique model attributes.
5. Published and preliminary states are separate. Assessment snapshots and evaluation traces keep their original timestamps and engine version.
6. Missing or late sleep context uses the existing fallback/provenance and repair mechanisms. A completed chunk remains a committed boundary after interruption.

## Baselines

- Asleep observations feed Night. Awake stationary observations feed Morning/Midday/Evening.
- Awake midnight–06:00 observations are excluded from baseline admission and use Evening at assessment time when sleep context is available.
- Ten minutes either side of asleep interval edges are excluded from admission.
- Awake HRV is pooled across awake segments; Night HRV remains separate.
- HR scale floor: 6 bpm Night, 3 bpm awake. HRV scale floor: 5 ms. These values include scale floors, not just the empirical MAD.
- Readiness is per segment. Unready segments do not borrow a confident Calm assessment.
- Missing sleep context uses legacy clock segments and robust baseline admission, with a fallback reason in provenance. The caller must identify missing-current-night periods when older sleep is known.

## Current evidence and strain

This is a stateful model. HR deviation, elevated-HR duration and fresh low-HRV evidence feed current load; optional day signals contribute separately. Missing optional inputs do not increase current-channel weights. HRV age is based on the observation time, with a 20-minute freshness boundary. Current-evidence threshold is 0.13; historical duration behavior is intentionally preserved rather than replaced by an experimental normalized variant.

Strain accumulation, hysteresis and state smoothing remain unchanged. Elapsed strain updates are bounded across gaps. Sleep-episode logic joins asleep intervals separated by at most 20 minutes, caps HR-driven publication at Mild and preserves the fresh-low-HRV override. On leaving sleep it removes only strain attributed to that episode, rather than declaring an unmeasured recovery.

High HR requires the existing persistence rule, zHR strictly greater than 3 and at least 15 bpm above the segment median. Moving activity suppresses this HR override; unknown activity does not. Fresh extreme low HRV is a separate override. These rules are inherited algorithm behavior, not validated diagnostic thresholds.

An explicitly classified stimulant context event supplies the preserved 6-bpm Mild/Moderate load allowance, full for 75% of its window and linearly tapering afterwards. Overlaps use maximum, not sum. The High rule still uses raw HR. Caffeine has zero engine allowance. Classifications are supplied by the caller, never inferred from names.

## Source and test evidence

The decision engine files are copied without formula changes. Source adaptations remove a SwiftUI colour property and the app-only automatic HealthKit baseline convenience, and add an explicit policy initializer for older Swift toolchains. The explicit baseline refresh body is preserved. A compiler symbol excludes only the upstream app's DEBUG test probe.

`SOURCE-PROVENANCE.md` records hashes. `Tools/verify_source.py` checks those hashes and confirms that the two test-only frozen oracle files differ solely by type-name changes. Synthetic tests compare snapshots, published states, score, strain and z-score bit patterns against that oracle, plus chunk resume, sleep fallback/repair, no-evidence handling and instance isolation.

Some retained source comments predate production 2.0, including descriptions of earlier voting behavior and an old RMSSD comment in the internal sample model. The current implementation and public API's **SDNN** contract are authoritative; this extraction does not reinterpret the signal or claim that historical comments are current specifications.

No cohort downloads, pilot input, pilot-derived reports, app UI/assets, subscription logic or private Git history are included. Extraction tests demonstrate functional equivalence on the included synthetic scenarios, not population-level accuracy or medical certification.
