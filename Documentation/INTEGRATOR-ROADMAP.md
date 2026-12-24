# Integrator review and release gates

## 0.1.2 integrator fixes

Cancellation, reserve-sized budgets, configurable input limits, local-calendar fixtures and the CI time-zone matrix are included. Source header/log metadata is package-neutral; decision formulas and checkpoint identifiers are unchanged. A per-session calendar API is still open: every baseline, window, day factor and repair boundary must use the same calendar, and persistent reopen must reject an incompatible calendar. Temporarily changing the process time zone around an awaited session call is not a safe implementation.

The time-zone defect found in review is reproducible fixture design: absolute UTC fixture hours were being interpreted by a device-local engine. Correcting local fixture anchors tests the existing contract; it does not make a session portable across time zones. Add explicit non-UTC segment/readiness assertions and a consistent calendar API before claiming that feature is supported.

The new input maxima are software ingestion bounds, not physiological eligibility evidence. Hosts can configure them for validated devices. Existing stored outliers still require a future correction/deletion API; changing accepted input validation does not repair old stores automatically.

Local verification: **23 tests pass in both Debug and Release in each of UTC, New York, Chicago, Los Angeles and Istanbul**, including the original frozen-engine parity checks plus cancellation after two saved chunks, partial-chunk rollback, persistent reopen, budget, input-boundary and fixture-zone assertions. DocC conversion with extracted API symbols passes with warnings treated as errors. The five replay-comparator checks, documentation-link checks and all 22 core hashes pass. These runs used local Apple Swift 6.4.4 with the native SwiftPM backend; CI and Apple-platform build results are verified separately from these local runs.

## Performance and data control for 0.2.0

The current MainActor facade refreshes baselines and loads history on every advance before the coordinator budget starts. Activity checks scan arrays repeatedly and ingestion fetches once per reading. The review's comparison count is a workload estimate, not a measured benchmark. The following work needs unchanged-control parity and reproducible synthetic scaling checks:

- Use binary searches/indexed intervals for HR wear windows, steps, workouts and sleep edges, preserving exact inclusive/exclusive boundaries and nil-versus-empty query semantics.
- Bound history by the earliest tick, its lookback and baseline/repair windows rather than an unqualified fixed cutoff. Preserve late-arrival repair, DST/calendar-day boundaries and fallback learning; a 29-day approximation needs those explicit proofs.
- Cache baseline refresh by day, calendar and all relevant input/context revisions, invalidating on late data, sleep availability changes and failed saves. Do not cache merely by cursor date.
- Fetch ingestion conflicts in batches while preserving atomic validation, independent-signal merging, first non-nil conflict semantics and arrival provenance.
- Make preparation cost observable and include it in a host-facing budget contract. Benchmark the whole call as well as evaluation time; avoid universal battery/frame-time claims.
- Add correction, deletion, pruning and reset with explicit checkpoint invalidation/rewind, store isolation and atomic provenance. Test recovery from accidental future advances, including persistent reopen. Never delete a live store directory as a shortcut.
- Expose a committed cursor and typed no-assessment reasons; distinguish materialized baselines from runtime fallback baselines.
- Add field-specific validation errors. Decide public state encoding and the module/type name collision before 1.0 with compatibility/migration tests; do not silently rewrite existing serialized values.

Movement flags are a separate versioned decision-policy issue: `isMoving: true` alone currently does not replace step/workout evidence for resting baseline admission or High suppression. Keep the existing disclosure until that policy is explicitly changed, replayed and assigned a new engine decision version. The current integrator patch does not fix it.

## Maintainability and adoption

Retain the current source-hash and extraction-oracle checks while capturing independently versioned golden fixtures from the verified fixed release. Replace extraction locks only after golden JSON includes state, numeric evidence, cadence, gaps, missing data, sleep/wake repair and persistence cases; a renamed source copy alone is not independent validation. Contributor instructions must explain deliberate engine-version/hash changes rather than encouraging bypass of checks.

Inventory app-only entry points, forensic backfill helpers, delivery wrappers, legacy log namespaces and incorrect RMSSD comments before removal. Verify target reachability and golden parity; comment or logging cleanup is not a reason to bundle algorithm changes.

CONTRIBUTING, SECURITY, a DocC catalog and Swift Package Index documentation configuration are included. The security policy describes the public maintainer/contact-request route without inventing an email or assuming private vulnerability reporting is enabled. Documentation hosting has not been published or verified on the index. An optional HealthKit adapter should be a separate product: the core must remain provider-independent. Adapter tests must preserve source availability, raw SDNN identity, permission/query failures, movement evidence and sleep-summary date rules; missing health data must never become a manufactured observation.

Candidate sleep-calibration experiments remain proposed and unimplemented while integrator correctness and performance work take priority. The original <10% sleep target is still failed at 23.1977%; documentation and release gates must keep that visible.
