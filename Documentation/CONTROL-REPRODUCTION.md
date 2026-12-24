# Reproducing the fixed production control

The [control runner](../Tools/reproduce_public_control.py) reuses the app's existing public-data replay test, activity adapter and scorer. It does not implement a second decision algorithm, accept candidates or modify package sources. Large inputs, reference traces, generated research projects, caches and results stay outside this repository on mounted external scratch storage.

## Scope and prerequisites

The reference is the exact **v0.1.1** commit `a7a67175bfc71a1050c23cd24e01b544e605261e`. The runner extracts its Swift sources directly from Git into a separate Release-mode SwiftPM test target. The engine identifier remains `neuroease-2.0-engine-20261223`. `CATCHUP_BENCH` excludes the app-only DEBUG probe as in the released package.

Two retained inputs are required: the app source snapshot containing the original public harness, and the original production Release public replay archive with `mmash` and `bidsleep` subdirectories. These are not bundled with the package. The runner pins the original harness/helper/scorer hashes and checks the archive's linked core source hashes against release provenance. The archive links 21 core files; `BaselineEngine` is absent because these research scenarios seed baseline rows. Removing three unused app-only models from the generated harness schema is the only replay-test adaptation. Tick iteration, measurement data, baseline seeding, activity policy and output fields are unchanged.

This checks **seeded core replay parity**, not public `PhysiologySession` ingestion/orchestration or causal baseline-learning parity. Own-day and population baselines remain explicit research assumptions. BIDSleep stays HR-only: its historical reference HRV scalars are not HRV observations. The package's existing synthetic tests separately cover session extraction and persistence behavior.

The runner consumes existing prepared public inputs; it does **not** redownload datasets or rerun raw-to-prepared adapters. Original preparation provenance, exclusions and dataset terms still matter. It validates 18 MMASH subjects, four exclusions, 47 BIDSleep subjects, 47 learning-only nights, and scenario counts. Exact input/reference file hashes are sealed before execution. A future raw-data reproduction must reuse and verify the original adapters/manifests separately; it cannot claim that step happened here.

Only the public archive's prepared-input, trace, source-manifest and eligibility files are read. Private-export folders, private recordings and private-derived results are outside this workflow. No participant-level artifacts belong in Git, including public-cohort trace files. See [sources and dataset attribution](SOURCES.md).

## Run

Check LaCie is mounted and writable and choose a fresh per-task output directory. From this repository, with Python 3.9+ and Swift 6.2+ on a supported Mac:

```sh
python3 Tools/reproduce_public_control.py \
  --app-source <retained-app-source> \
  --control-root <production-public-replay-archive> \
  --output <fresh-directory-under-external-codex-scratch>
```

The output must be a new directory under the configured LaCie scratch root. Build, package and module caches have explicit external paths. The runner selects SwiftPM's native build backend explicitly to avoid the local Swift Build service stall observed during setup; this backend is deprecated in the current local toolchain and a future removal requires a separately verified runner update. SwiftPM's nested manifest sandbox is disabled for the generated local research package; this does not change the engine or its decisions. The caller's filesystem permissions still apply. A failed attempt keeps its logs and manifest; use a new output directory for a corrected retry.

`registration.json` seals sources, runner, original input/reference hashes, generated harness/package hashes, build command and environment identity before replay. `registration.sha256` identifies that registration. `manifest.json` records final PASS/FAIL and any error; a crash can leave INCOMPLETE. `runner.py` preserves the runner used. The generated replay inputs, per-tick results and logs remain in the scratch task for review.

The expected production arm is **495 runs / 494,398 ticks**: MMASH own-day 18 and population 18; BIDSleep population 253 and rolling 206. The historical 990-run total also included fix11 control arms, which this narrow check does not rerun. The archive's `v2` folder identifies the production input arm; the build is Release with no DEBUG feature selection.

Every output must match the reference's complete decoded fields and exact decimal numerical values, without a tolerance or provenance exception. The runner checks the expected half-open 30-second tick grid independently and counts byte-identical trace files separately. JSON key ordering or equivalent numeric formatting may differ without a numerical difference; byte identity remains a distinct result. Missing ticks, duplicate ticks, missing fields or numerical changes fail. The original scorer runs only after parity passes and evaluates only the newly replayed production arm. Eligibility-free exercise windows remain unavailable rather than automatic passes.

Run the runner's synthetic failure checks without datasets:

```sh
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s Tools -p test_reproduce_public_control.py
python3 Tools/verify_source.py
python3 Tools/check_documentation.py
```

Reproducing the control does not pass the unresolved rolling sleep <10% calibration gate, validate real-dose benefit, or authorize a candidate. Candidate work remains subject to the [prospective plan](PROSPECTIVE-VALIDATION.md).

## Recorded reproduction: 24 December 2026

**PASS: 495/495 complete trace files byte-identical, 494,398 ticks.** Exact decoded-field/numerical parity also passes, and all four complete scorer summary rows exactly match the archived production summary rows. This is a new replay of the extracted v0.1.1 sources on the retained prepared public inputs, not a new raw-data preparation or a repeat of the fix11 arms.

| Production scenario | Runs | Ticks | Asleep ≥Mild |
|---|---:|---:|---:|
| BIDSleep rolling | 206 | 173,981 | 23.1977% |
| BIDSleep population | 253 | 216,229 | 54.9715% |
| MMASH own-day | 18 | 52,094 | 8.4204% |
| MMASH population | 18 | 52,094 | 23.1194% |

All four rows retain zero sleep-severity failures, asleep High ticks, eligible exercise failures, gap violations and person-stability failures under the original scorer definitions. No-exposure exercise windows remain unavailable. Report-only ≤5-minute return counts remain 1/3/1/2 in table order. The rolling <10% calibration target remains **FAIL**, with no revised threshold or candidate tested.

The successful attempt used Apple Swift 6.4.4 (`swiftlang-6.4.4.3.6`), macOS 27.3 build 26C62, arm64, Release optimization and the native SwiftPM backend. Registration SHA-256: `5ea1e2dadb696f3b3a524e4f8b14355a8b21c7a252cdbe8e51b567ee54ad705a`. Post-run checks verified that the sealed registration, runner, extracted sources, generated replay test and generated package remained unchanged. Inputs, reference hashes, full traces, manifests and logs remain in external scratch; only public aggregates are reported here.

Setup attempts were retained rather than replaced silently: attempt 1 failed before compilation because the default module cache was outside sandbox permissions; attempt 2 was stopped during preparation to include the release privacy resource; attempt 3 was stopped during preparation after a separate package preflight exposed a build-service sandbox write restriction; attempt 4 stalled in default Swift Build setup and was stopped before either cohort ran. Attempt 5 completed both cohorts with the native backend and is the accepted result. None of attempts 1–4 supplied scored results. These are infrastructure/setup attempts, with no parameter changes or candidate selection.

Separately, the existing package **18 Release tests** passed with zero failures using the native backend. Its first default-backend invocation failed on an external manifest write; the elevated default-backend retry stalled and was stopped; the native retry passed. The runner's **five synthetic comparator tests**, documentation checks and all **22 production core source hashes** pass. Production source files and `Package.swift` remain identical to v0.1.1. This work does not claim a new Debug run, physical-device result, timing qualification or full prospective-plan acceptance.
