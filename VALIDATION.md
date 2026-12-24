# 0.1.0 extraction validation

Recorded 24 December 2026. Engine decision version: `neuroease-2.0-engine-20261223`.

## Local verification

| Check | Result |
|---|---|
| macOS SwiftPM Debug suite | 18 tests passed |
| macOS SwiftPM optimized Release suite | 18 tests passed |
| iOS Debug library build, signing disabled | Passed |
| watchOS Debug library build, signing disabled | Passed |
| tvOS Debug library build, signing disabled | Passed |
| visionOS Debug library build, signing disabled | Passed |
| Source provenance | 22 hashes verified; 19 byte-identical copies, 3 documented non-decision adaptations |
| Frozen-oracle provenance | Risk engine/coordinator match production copies after reversing test-only type renames |
| Privacy manifest | Bundled resource parsed and required-reason categories checked |
| Source/private-data scan | No secrets, datasets, CSVs, stores, pilot exports, images or app assets |
| Original app working tree | Unchanged |

Toolchain: Apple Swift 6.4.4 / Xcode 27.3 on Apple Silicon. Core language mode is Swift 5; the standalone example target uses Swift 6. Platform builds verify compilation, not physical-device behavior on every OS release.

## What the tests establish

- The public facade's snapshots match a frozen production engine/coordinator for synthetic sustained elevation, stimulant context, sleep unavailability and reading gaps. Published/physiological states, timestamps, evaluation counts and score match; strain and z-scores compare by `Double.bitPattern`.
- Chunked and one-pass runs produce identical stored assessments. Repeated targets do not create duplicate timestamps.
- A reopened participant store retains its checkpoint and ignores a new initialization seed. Independent participant stores do not share learned baselines or output.
- Missing evidence never manufactures Calm. Missing HRV is nil in the public trace.
- Late sleep data reuses repair, preserves unique timestamps and replaces fallback provenance appropriately.
- Sleep episode capping suppresses HR-only High while preserving the fresh-low-HRV override.
- Explicit stimulant allowance remains visible in provenance; the raw High-HR path still escalates for a large sustained rise.
- Input validation rejects invalid/non-finite readings, backwards advance and invalid intervals. Merge logic preserves HR/HRV at one timestamp.
- Evidence minima, freshness, raw High eligibility, movement suppression, sleep edges/episodes, Night floor, taper/max-overlap and production-default policies retain their existing boundaries.

## Scope and limits

All inputs here are generated synthetic fixtures. No pilot inputs, pilot-derived outputs or downloaded research datasets are included. These are extraction and integration checks, **not** clinical validation or a rerun of population-level accuracy studies. There is no claim that every possible input has been exhaustively compared.

Known inherited behavior is documented in README and ARCHITECTURE, including unknown-motion handling, SDNN-only calibration, per-segment learning minima, bounded backlog and calendar/time-zone dependence. The library has no sensor queries, UI, purchase logic, notification delivery or network transport. The host owns those responsibilities and its own retention/privacy policies.

## Documentation expansion

The developer/evidence guide and five figures were added after 0.1.1. Graph inputs are only transcribed public-cohort aggregate tables or synthetic policy formulas. Links, figure metadata and publication boundaries are checked by `Tools/check_documentation.py`; source hashes remain unchanged. The historical cohort matrix was not rerun for this documentation update, and its failed night-calibration target and later timing exception remain explicit.
