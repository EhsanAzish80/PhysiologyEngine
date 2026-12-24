# Test evidence and performance interpretation

## Three different evidence sets

1. **Package tests:** included, synthetic, reproducible from this repository. They verify extraction/integration behavior.
2. **Original engine/app regression matrix:** historical development checks for the production path and app integration, summarized below. Most of its harnesses are not shipped in this SDK.
3. **Public-cohort replay:** recorded historical results with fixed scenarios and denominators, documented [separately](PUBLIC-REPLAY.md). These are not a claim of clinical validation or a new SDK replay run.

Private recordings, traces, graphs and outcomes are not redistributed, even under anonymous participant labels. Original real-device tests are not implied by simulator or library builds.

A separate [control reproduction](CONTROL-REPRODUCTION.md) on 24 December 2026 reused the app's public harness and retained prepared inputs: all 495 production-arm traces /494,398 ticks reproduced v0.1.1 byte-for-byte, with identical scorer summaries. It did not repeat raw-data preparation, historical fix11 arms or causal public-session baseline learning. The residual sleep calibration target still fails.

## Reproduce the package checks

```sh
python3 Tools/verify_source.py
swift test
swift test -c release
swift run -c release PhysiologyExample
```

Use `--scratch-path <external-build-directory>` with SwiftPM when you need explicit build placement. The CI workflow also builds the library for generic iOS, watchOS, tvOS and visionOS without signing. macOS is exercised by tests/example. Passing compilation is not a physical-device result.

At package 0.1.1, **18 tests** pass in Debug and Release. A separate Swift 6 executable resolved the exact GitHub release, created a session, verified no-data remained unassessed, and loaded the bundled privacy manifest. Swift 6.3 CI exposed a missing synthesized initializer that Swift 6.4 generated; an explicit same-default initializer fixed compatibility without changing decisions. The public 0.1.0 tag was preserved; 0.1.1 is the recommended release.

| Included check | Evidence |
|---|---|
| Frozen production oracle | Synthetic sustained rise, stimulant context, absent sleep and gaps; published/legacy states, cadence/counts, score, strain and z-score bit patterns compared. |
| Chunk/restart | Chunked versus single pass, persistent reopen, checkpoint seed precedence and repeated target uniqueness. |
| Isolation and missing input | Participant stores independent; no-evidence never fabricated Calm; missing HRV stays nil. |
| Validation | Atomic invalid batch rejection, independent-signal merge, backwards/non-finite input rejection, public Codable roundtrip. |
| Sleep | Episode/edge/floor boundaries; late sleep repair; unique evidence; fresh-low-HRV override preserved by cap. |
| High | Strict z and absolute raw margin, persistence and moving suppression; unknown-motion behavior explicit. |
| Context | Taper/window/max-overlap; no unsure/non-stimulant/caffeine allowance; raw zHR exposed. |
| Production policy | Old switches cannot disable accepted behavior. |
| Packaging/privacy | Version smoke test, bundled manifest categories/resource, source hashes and dependency boundaries. |

The frozen oracle shares preserved policy helpers with the extracted library; it is not an independent reimplementation or proof over every possible input. Hash provenance and boundary tests complement it. No changes to decision formulas were made to obtain parity.

## Historical regression coverage

The original development matrix included timeline/Day Ring coverage, persistence, retention, catch-up, recorded/synthetic replay, baseline/readiness, sleep availability/repair, context and app/Watch builds. Representative recorded counts were 68 timeline tests (2 optional fixture skips), 13 persistence, 11 retention, 53 engine components (4 optional fixture skips), 26 replay cases, 7 frozen-patch cases, 13 Phase A cases and 7 RMSSD tests, plus six Python groups. Counts varied as new tests were added; do not add overlapping groups together and call them independent trials.

The first production mechanism/fallback invocation recorded **41 tests, 2 historical override skips, 0 failures**. The later integrated Release harness excluded those inappropriate historical flag-mutability tests; its production invocation ran **39 tests with zero failures**, while the separate DEBUG/control mutability test still executed and passed. Historical functional regression groups passed after test-project source-list/path repairs; initial failures were retained. SDK tests do not replace those original app-only groups, and this documentation change did not run them again.

Repair tests covered 0/15/30/60-minute simulated sleep delivery, cancellation/restart, completed-prefix preservation, duplicate-free replacements, failed-save rollback and audit atomicity. Check-ins and their original decision-time evidence stayed untouched by app rewinds and 90-day raw cleanup. Those are app data invariants, not check-in APIs offered by this package.

Fault-injected unavailable-sleep tests covered explicit permission-denied errors, query failures, transient recovery mid-catch-up, missing current-night records with older sleep present, and later delivery/repair. Catch-up completed with clock/legacy fallback and no fabricated Calm. These deterministic boundary tests do not establish actual HealthKit delivery latency.

## Timing: keep failures and acceptance distinct

A 24-hour fixture evaluates **2,880 ticks**, off-main in the original app harness. “Engine active seconds” excludes process launch/fixture preparation; it is not UI frame time, battery cost, or a promise for every phone. The public facade is MainActor-isolated and is not what this historical off-main benchmark timed.

| Stage | Recorded result | Interpretation |
|---|---|---|
| Early B1 | 2.016737 s shared load; 1.920022 s isolated supplemental run | Original failure retained; narrow margin. |
| Initial B2 | 2.044780 s shared load; 2.022552 s isolated | Failed the original strict 2-second gate; stopped promotion. |
| Profile | B1 2.055363 s; B2 2.219060 s under instrumentation | Repeated flag/environment bridging identified; sampling weights overlap, not additive accounting. |
| B2 optimized, pre-registered exactly five | 0.316177500, 0.308553958, 0.295451625, 0.306319042, 0.304709083 s | All five <2 s; no warmup/replacement/sixth run. |
| Initial production promotion, five Release runs | 0.912034000, 0.977448250, 0.797106458, 0.894679583, 0.848628708 s | All five <2 s on that sealed binary/environment. |
| Later integrated Release check | Two of five exceeded 2 s | Separate failed measurement, not erased by earlier passes. |
| Final internal-disk comparison | Reference 0.421596 s; profiled integrated build 0.439546 s | **Maintainer-accepted on A/B evidence, not a gate pass.** I/O/runtime frames dominated; notification/export/template work was not on catch-up. |

The last comparison is one reference result and one profiled result, **not** a completed six-pair statistical study. It must not be repackaged as a measured p50/p90 or a universal speed guarantee. Historical controls used private fixture material; no underlying fixture or profiler output is published here.

Future comparative timing uses fresh stores on the **internal disk**, Spotlight exclusion or a documented quiet check, the same session/input/harness/compiler settings, and a preregistered schedule. The accepted policy compares candidate to reference and fails if candidate >reference ×1.15. Record all attempts and environmental load; never silently replace failures or tune decision parameters for a benchmark.

## What would justify a new algorithm change

Register the hypothesis, parameters, scenarios and acceptance criteria before running. Run public cohorts plus synthetic mechanism, gap, sleep-availability, readiness and persistence checks against unchanged controls. Compare state minutes as well as pass/fail counts, including awake costs and report-only short returns. Preserve raw inputs and rejected outcomes. A residual failed calibration target stays failed unless a prospective requirement change is explicitly documented.
