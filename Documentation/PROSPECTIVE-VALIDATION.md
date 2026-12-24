# Prospective engineering validation plan

Protocol: **PE-PV-001, revision 1**. Status: documentation-only design; no candidate selected, study registered, datasets acquired or new replay executed. This plan preserves production decisions. It defines gates for a future engineering experiment, not clinical validation or authorization to change the released engine.

## Question and fixed reference

Can a separately authorized candidate reduce rolling asleep ≥Mild below **10%** without buying that reduction through missing assessments, changing awake decisions, or weakening existing safety and persistence behavior?

The immutable production reference is package **0.1.1**, including its fixed machine decision identifier, with the source hashes in [SOURCE-PROVENANCE](../SOURCE-PROVENANCE.md). Documentation baseline commit: `a3330d797dff72a37d504ceebac7b26ea45ff557`. Record the resolved full release-tag commit and hash manifest before execution; do not assume the documentation commit and release tag are identical. Run the reference and candidate through the same adapter, compiler, platform, calendar, inputs and availability schedule, in separate fresh stores.

The historical **23.1977%** rolling result is context, not a substitute for a newly reproduced control. Floor 6 remains an accepted partial fix with a failed <10% target. Historical B2, duration-normalized variants and ln-HRV/RMSSD variants are not alternative production controls or authorized candidates.

## Freeze before execution

Create a dated, immutable run manifest before looking at candidate outputs. Record its hash with the resulting report. All of the following are required to start a scored comparison:

| Item | Required registration |
|---|---|
| Hypothesis | One mechanism, predicted sleep benefit, possible awake/coverage costs and exact permitted decision differences. |
| Candidate | Full source commit, engine identifier, complete diff, constants, build flags and source hashes. No unspecified parameter search. |
| Reference | Resolved 0.1.1 commit, verified source hashes, toolchain and build configuration. |
| Data | Dataset versions, acquisition terms, raw/prepared content hashes, inclusion/exclusion manifest and adapter commit. Never replace missing SDNN with an estimate. |
| Replay | Exact scenario/run IDs, tick counts, measurement cadence, time zone/calendar, clock re-anchoring, baseline seeding, ordering and availability rules. |
| Gates | This revision, endpoint formulas, comparison precision, strata, handling of zero exposure and predeclared failure rules. |
| Operations | OS/hardware, store paths, chunk budgets, deterministic ordering, random seeds if any, run schedule and retained artifact inventory. |

The full historical harness and prepared inputs are not shipped here. Recover and verify their public-data preparation protocol or build a versioned replacement before running. A replacement adapter must be labeled a new protocol; it cannot silently inherit the historical denominators or claim reproduction of 990 runs. If exclusions or totals cannot be reconciled, stop comparison and report the discrepancy.

Use only public data obtained under its terms and synthetic fixtures for this plan. Keep permitted research artifacts outside the public package. Never publish private recordings or any outputs derived from them. Public reports may contain reviewed public aggregates and synthetic results, with dataset attribution; do not commit raw data or participant-level traces.

## Fixed scenarios and controls

| Block | Fixed execution |
|---|---|
| Historical reproduction | MMASH 1.0.0: the original 18 included subjects and four manifest exclusions, own-day and population scenarios. BIDSleep 1.0.1: 47 subjects/253 nights, population plus rolling with 47 first nights learning-only and 206 scored nights. Verify manifests, do not select exclusions to improve outcomes. |
| Paired candidate replay | Same eligible recordings and ticks as the reproduced reference, 30-second evaluation, original measurement cadence. Own-day and population are explicitly noncausal controls. Keep each scenario separate. |
| Causal availability | Separate chronological block: observations admitted no earlier than `availableAt`; context admitted only at its registered delivery time. Synthetic sleep delays of 0/15/30/60 minutes, unavailable/empty/partial sleep and later repair. Do not label completed-sleep-known replay as live output. |
| Mechanisms | Synthetic boundary, sleep/wake, sparse-evidence, activity, context and temporal-memory fixtures listed below. Freeze inputs and expected results before executing the candidate. |
| Persistence | Identical fixtures through uninterrupted, budget-chunked, cancelled/resumed and persistent-reopen execution; one writer per store. Compare completed committed prefixes. |

The historical 990-run matrix includes old arms; it is not the required number of runs for a new two-arm comparison. Register the exact new matrix and expected totals rather than copying that count. No pooled result may combine rolling, population and own-day scenarios.

These cohorts have already informed engineering choices. Preregistration prevents further post-hoc tuning; it does not make them unseen validation data. A new-device/population generalization claim requires a separately registered independent dataset or prospective collection, with its own eligibility, sample-size rationale, consent/access and outcome plan before collection or inspection. This protocol sets no clinical efficacy gate.

## Endpoints and fixed acceptance criteria

Calculate state exposure from evaluated 30-second ticks, **not snapshot or trace row counts**. If the public API's sparse outputs cannot recover tick truth, use an isolated, versioned research harness with verified reference parity; do not change production cadence to obtain metrics. Record published state, assessed status, sleep membership, availability and recording boundaries for every eligible tick in that harness.

Asleep ≥Mild is `(Mild + Moderate + High asleep ticks) / all eligible asleep ticks`; unassessed asleep ticks remain in the denominator. Report assessed-only rates and assessed coverage alongside it. Weight aggregate percentages by exposure. Report exact integer numerators/denominators before rounding. Zero-denominator endpoints are unavailable, never passing zeros. Thresholds apply to unrounded values.

All gates below are conjunctive. Failure or missing evidence in one block prevents promotion; improvement elsewhere cannot compensate.

| Gate | Acceptance criterion |
|---|---|
| Reference integrity | All 22 core hashes verify; existing Debug/Release package checks and Apple-platform CI pass. The reference reproduces its registered fixtures and reconciles historical counts/results before any candidate comparison is interpreted. Unexplained parity differences block the run. |
| Primary calibration | Rolling BIDSleep asleep ≥Mild **strictly <10%**, over the fixed 206 scored nights. Exactly 10% fails. Report the reference's paired result and absolute percentage-point change. |
| Coverage protection | On every paired scenario, candidate assessed tick membership equals reference assessed tick membership exactly. No new unassessed ticks, dropped recordings, changed sleep denominators or backlog truncation may make calibration pass. Report baseline readiness and HR/HRV coverage separately. |
| Sleep severity | Per scored recording/scenario, asleep ≥Moderate ≤3% and asleep High ticks =0 in these HR-only/public replay conditions; population and own-day arms must also pass. Synthetic fresh-extreme-low-HRV fixtures must preserve the override and are not subject to a blanket zero-High expectation. |
| Exercise | Per eligible recording/scenario, ≥Moderate share ≤5% during supplied activity and the following 20 minutes; candidate may introduce no new failing recordings relative to the reference. Freeze overlap/interval-union rules in the adapter. |
| Awake preservation | Every paired awake published state equals the reference, including the first ticks after episode exit. Report each state's minutes and transition counts anyway. Any difference fails this revision, even if aggregate minutes cancel; a candidate intentionally changing awake behavior needs a new protocol before execution. |
| Gaps and stability | Zero Calm representations in >20-minute HR gaps under the frozen gap check. Per person/configuration/scenario, transitions divided by total awake exposure ≤3/hour; do not average per-night rates or bridge unassessed gaps/recordings. No new failures relative to reference. |
| Protected mechanisms | All registered boundary and no-evidence assertions pass, with zero unexpected differences from the reference outside the candidate's declared sleep mechanism. Raw High, fresh-low-HRV override, readiness and context invariants below are mandatory. |
| Persistence and provenance | Chunk/restart/reopen match uninterrupted candidate execution in decisions and numerical evidence; no duplicate timestamps, committed-prefix loss or partial snapshot/trace/checkpoint writes. Late repair matches the same candidate with context delivered on time after the declared repair range; original versus repaired evidence remains distinguishable. |
| Integration | Existing package tests, source-provenance checks and supported Apple-platform builds pass for the candidate under the registered toolchain. Frozen-oracle exceptions must be explicitly scoped to the preregistered candidate delta; never update the oracle to erase a mismatch. |

If the reproduced reference fails an existing operational gate, report it as a reference failure and block promotion under this revision. Do not relax the gate after seeing results.

Sleep ≥Mild in population and own-day scenarios, per-stage rates, participant/night distributions, caffeine windows, and A→…→A returns within **≤300 seconds** are report-only endpoints. Preserve exact-five-minute returns and never bridge gaps/unassessed spans/recordings. Report-only does not mean omitted or retroactively promoted into a passing claim. Report every per-recording regression even when an aggregate gate passes.

## Mandatory mechanism fixtures

Freeze values just below, at and above each boundary using the existing tests and source as the executable contract:

- Asleep-only Night admission, ±10-minute edge exclusion, pooled awake HRV, independent segment readiness and Night floor 6. No HR-only population seeding to bypass readiness.
- Episode merges across ≤20-minute gaps; HR-driven sleep cap, fresh-low-HRV exception, entry-strain release on wake and fresh awake evidence authorization. Include inherited strain and internal episode gaps.
- Raw High: zHR >3 **and** raw margin ≥15 bpm, five-minute fresh advancing evidence, >60-second gap reset, exit persistence, moving suppression and unknown activity behavior.
- HRV measurement-age boundaries, including exactly 20 minutes; missing HRV remains nil. No SDNN/RMSSD substitution, duration normalization or altered smoothing as an incidental fix.
- Explicit stimulant 6-bpm allowance, 75% taper boundary, exact window end and maximum overlap. Missing/unsure/non-stimulant/caffeine allowance stays zero; raw zHR, duration evidence and High/wake eligibility remain undiscounted.
- Missing current HR, incomplete baselines, unavailable versus known-empty sleep, partial-night availability, late sample/context delivery, repeated target uniqueness, bounded backlog reporting and single-writer busy behavior.

An authorized candidate may alter only its registered mechanism assertions; protected invariants remain fixed. Record the original expected output and new expected output for any permitted delta before running.

## Analysis, stopping and reporting

Run one frozen candidate against the reference, with no tuning on scored outputs. Preserve every attempt, including adapter errors, failed runs, crashes and exclusions. An infrastructure repair may be rerun with a new attempt ID and documented cause; never replace the failed attempt silently. Parameter changes require a new candidate/protocol revision and remain development on these already inspected cohorts.

Report paired integer counts, state minutes, assessed coverage, absolute percentage-point differences, per-person rates and all gate failures. The primary gate is a deterministic replay threshold, not a statistical significance test; ticks and repeated nights are not independent people. Any confidence-interval analysis must be preregistered with participant-level clustering, method and seed, and remains descriptive rather than a replacement for the fixed gate.

Stop on source/hash drift, unexplained reference mismatch, dataset/availability mismatch or protected-invariant failure. Keep completed evidence and report the block as failed or incomplete. A failed <10% result remains failed, including an improvement from 23.1977% that stays above the threshold.

The report must include the manifest/hash, candidate diff, all attempts, environment, complete run accounting, denominators, primary and report-only endpoints, original/live versus repaired results, regression table and limitations. Mark each gate PASS, FAIL or NOT RUN with evidence paths; NOT RUN blocks promotion. Do not present historical measurements as new execution results.

Use external scratch storage for large downloads, prepared data and builds after checking that it is mounted and writable; create a unique task directory and pass explicit SwiftPM/Xcode output paths. Ask before a large internal-disk fallback. Retain manifests and permitted review evidence; clean only inactive, verified rebuildable output. Timing is not a calibration endpoint. Any timing study needs the separate registered paired schedule and environment described in [Testing](TESTING.md), without overriding the storage policy.

Passing this engineering plan makes a candidate eligible for review, not automatic release. Promotion still requires explicit authorization, a new decision identifier, migration/repair review and release evidence. Real-dose allowance benefit, clinical/device generalization and host retention/deletion integration remain separate work; none is established by these public/synthetic gates.
