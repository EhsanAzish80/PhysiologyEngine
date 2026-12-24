# Residual rolling sleep Mild: control investigation and one proposed experiment

Date: 24 December 2026. Reference: **v0.1.1**, commit `a7a67175bfc71a1050c23cd24e01b544e605261e`, engine `neuroease-2.0-engine-20261223`. Production behavior is unchanged. The only new engine execution here is an instrumented **production control** plus one synthetic production fixture. **No candidate was implemented or scored.**

## What was measured

The [diagnostic runner](../Tools/investigate_sleep_control.py) consumes the accepted [control reproduction](CONTROL-REPRODUCTION.md), copies its unchanged release sources into external scratch, and adds read-only fields to the existing research test's per-tick output. These fields expose current HR/duration scores, activity, strain before update and actual decay. After removing the added diagnostic field, all **206 rolling traces /173,981 ticks** exactly match the accepted production traces in every original field and numerical value. Core source hashes remain unchanged. One synthetic production mechanism fixture also passed.

Diagnostic registration SHA-256: `8bbd6f7195b93cab773834d0f25260885ac06e2a658853a7fb45d19b7f8db31c`. The successful run used the same local Apple Swift 6.4.4/native-backend setup as control reproduction. Inputs and participant-level results remain exclusively in external scratch. The following are public-cohort aggregates, not private-derived evidence or clinical false-positive labels.

Asleep membership comes from the supplied asleep intervals. It does not use the legacy forensic `sleepPresent` placeholder, the `decisionFlags` load label or composite risk score as evidence that strain is accumulating. The actual accumulation gate uses **current HR + age-weighted HRV evidence**, excluding day modifiers; those modifiers can only increase the amount accumulated after the gate passes.

| Rolling production observation | Exact count / denominator | Interpretation |
|---|---:|---|
| Published asleep ≥Mild | 36,197 /156,037 ticks =23.1977031% | All are Mild; zero asleep Moderate/High. |
| Assessed asleep coverage | 155,602 /156,037 =99.7212% | 435 unassessed ticks remain in the primary denominator. Assessed-only Mild is a separate rate. |
| Night floor 6 binds | 189 /206 runs | The selected floor is already active in most runs. |
| Current evidence passes accumulation gate | 26,374 assessed asleep ticks | This is a channel/gate count, not a published-state count. |
| Duration is necessary to pass that gate | 22,157 /26,374 =84.0108% | HR alone is ≤0.13; HR + duration is >0.13. HRV is absent in this cohort. |
| Standalone HR passes the gate | 4,217 /26,374 | The complementary accumulation group. |
| Mild while current evidence accumulates | 20,389 /36,197 ticks | Includes 16,828 duration-dependent ticks. |
| Mild while current evidence does not accumulate | 15,808 /36,197 =43.6721% | Every one has actual decay recorded: memory is retaining Mild during recovery. |
| Mild with zHR ≤1 | 20,806 /36,197 =57.4799% | Median zHR across Mild ticks is 0.861111. Current zHR alone does not explain published severity. |
| Mild with Calm preliminary state | 498 /36,197 =1.3758% | A small tail is publication smoothing alone. |
| Mild with strain ≥90 | 9,499 /36,197 | The episode cap can publish Mild even when the strain band would be Moderate. |
| Mild with observed episode-entry strain ≥20 | 4,560 /36,197 | Some episodes start with existing strain; this is not a counterfactual attribution of every such tick. |

These rows describe overlapping properties and must not be added together. Mild occurs in 106/206 scored runs; the unweighted median per-run Mild share is 3.3780%, versus the exposure-weighted aggregate 23.1977%. Per-run shares have an upper quartile of 46.6289%. This is uneven across nights, not a uniform 23% in each recording. Current-night asleep HR medians minus the prior-night reference median have median 0 bpm and interquartile range −3…+2.5 bpm; those are retrospective descriptive offsets, not a causal current-night baseline or evidence for a universal offset correction.

## Why floor 6 did not finish calibration

The [source pipeline](DECISIONS.md) explains the observed combination:

1. Floor 6 reduces `zHR = (HR − Night median) / scale`. It does **not** change the separate recent-hour duration threshold, which remains Night median plus the RMS of recent deviations from that median. Duration saturates at 30 supported minutes within an hour. No rejected duration-normalization variant is present.
2. With absent HRV, the current-evidence gate is `0.20 × clamp(zHR/3, 0, 1) + 0.10 × durationScore > 0.13`. A saturated duration channel needs only zHR >0.45 for this combined gate to pass. HR alone would need zHR >1.95. These are algebraic boundaries of the selected software policy, not physiological thresholds.
3. Once the gate passes, strain accumulates observed time, with optional day amplification. At low load it decays with a 30-minute half-life. Mild enters at 20 strain and exits below 15; the state therefore outlasts the current trigger. For example, isolated decay from 90 to below 15 takes slightly more than `30 × log2(90/15)`, approximately 77.55 minutes; renewed load can prolong it. This is a formula example, not a measured recovery time.
4. The sleep cap prevents HR-driven publication above Mild; it does not require Calm, reset strain on entry, or speed sleep recovery. B1 releases net sleep-attributed strain **after wake**, so it does not remove the asleep Mild time. Only 498 Mild ticks are waiting on a Calm preliminary state: changing publication confirmations alone would not address most of this residual.

The supported engineering explanation is therefore **duration-assisted accumulation plus retained strain**, with between-night/reference variation and some inherited strain. It is not evidence that these readings represent psychological stress or that every Mild tick is wrong. This control-only analysis does not establish how much a candidate would change the final stateful outcome.

## Synthetic production mechanism check

The runner adds a fully fictitious stationary, HR-only case: Night median 70 bpm, scale 6, HR alternating 77/81 bpm every 30 seconds, one hour of preceding readings, then 90 evaluated minutes, with known sleep and no optional day modifiers or events. The roughly 79-bpm average gives zHR about 1.5: the standalone HR contribution is below 0.13, while supported time at the higher level makes the combined HR/duration contribution exceed 0.13.

Unchanged production yields **40 Calm +140 Mild ticks** (20 Calm +70 Mild minutes); all 180 ticks pass the combined gate while failing the standalone-HR gate. This verifies that the mechanism can generate sustained Mild without HRV or an extreme average HR deviation. It is not a candidate result, a population default baseline, a claim about an actual person or a reason to synthesize missing HRV.

## One candidate proposal: asleep duration corroboration gate

Proposal ID: **PE-SLEEP-DURATION-01**. Status: **proposed, not implemented, not registered for scored execution**. Hypothesis: duration-assisted accumulation at modest current HR deviation accounts for enough sleep strain that requiring independent HR/HRV corroboration may reduce rolling Mild without changing the baseline or recovery policy. No floor, duration horizon, threshold or coefficient search is proposed.

Define the single intended delta precisely:

- Let `h` be the existing normalized HR-deviation score **after the existing context allowance/activity policy**, `v` the existing age-weighted HRV contribution and `e` the existing duration score.
- Reference accumulation eligibility is `0.20*h + 0.10*e + v > 0.13`.
- **Only when sleep context is available and the tick is inside an actual supplied asleep interval**, candidate eligibility becomes `0.20*h + v > 0.13`. Use the existing scores directly, not subtraction from a rounded total. Known-awake ticks, short awake gaps inside a merged episode and unavailable/fallback sleep keep reference eligibility.
- A tick failing the new gate follows the existing recovery/breathing branch. A passing tick keeps the existing accumulation amount, day multiplier, trend-penalty behavior and ceiling. The same gate controls the existing load-conditioned trend penalty. No new decay, reset, allowance or population baseline is added.

This removes duration's ability to establish accumulation during known sleep; it does **not** normalize duration by segment scale, recompute its RMS threshold or remove its score from reporting. Both raw HR and duration diagnostics remain available. Keep the composite score, baseline admission/readiness, Night floor 6, SDNN contract, HRV age rules, episode merging/cap, B1 release, smoothing and published-state mapping fixed. Raw High eligibility/persistence and the fresh-extreme-low-HRV override remain independent and unchanged. The proposal does not fabricate Calm or change whether a tick is assessed.

The expected direction is fewer sleep accumulation ticks followed by less retained strain. **No candidate sleep percentage is predicted from the 22,157 instantaneous gate counts.** Removing a trigger can affect later memory nonlinearly, and inherited strain or strong HR can still produce Mild. With the fixed denominator, <10% requires at most **15,603** Mild-or-higher ticks, a reduction of at least **20,594** from the reference. An improvement that falls short remains a failure.

## Prospective execution and rejection rules

Apply [PE-PV-001 revision 1](PROSPECTIVE-VALIDATION.md) without relaxing a gate. The proposal is selected from previously inspected control data and is developmental, not an unseen-cohort validation.

Before any candidate output, create an isolated research implementation with a distinct research engine identifier, full source commit/diff and hashes. Freeze its input/reference indexes, all synthetic fixtures/expected deltas, adapter/harness hashes, compiler/OS, calendar/availability schedules and output paths in an immutable registration. The production package and v0.1.1 source manifest remain unchanged. These implementation identities do not exist yet; this document is not a completed execution registration or permission to promote a change.

Use one candidate and the same fixed 495-run public input matrix. A fresh reference/candidate pair contains 990 public runs /988,796 ticks; its two arms are **v0.1.1 and this candidate**, unlike the historical production/fix11 matrix with the same total. Keep MMASH own-day/population and BIDSleep rolling/population separate. Reverify the reference before interpretation and retain every attempt. Do not use data exclusions, reduced coverage or a different denominator to pass.

Freeze the following candidate mechanism assertions before execution, in addition to the existing mandatory fixtures:

- During known sleep, a score pair with `0.20*h ≤0.13` and `0.20*h+0.10*e >0.13`, absent HRV, takes recovery instead of accumulation. Test strict equality and adjacent representable values at the new gate. The synthetic 77/81-bpm fixture above must retain all 180 assessed ticks; its proposed no-HRV/no-day, zero-entry-strain candidate expectation is 180 Calm ticks. This expectation is untested.
- A sustained standalone HR contribution >0.13 still accumulates. Fresh HRV contributes the same age-weighted amount, and fresh zHRV <−3 remains High-eligible. Exact-20-minute HRV and the separate smoothing-staleness boundary stay fixed.
- Raw zHR >3 AND margin ≥15 bpm still needs the original advancing-HR persistence; moving suppression, unknown activity and gaps retain their existing behavior. No new sleep gate may mute that override.
- Known awake, episode internal awake gaps and unavailable/partial sleep use the original gate. Freeze 0/15/30/60-minute sleep-delivery cases and verify existing repair behavior, completed prefixes, repeated-target uniqueness, chunking, cancellation and persistent reopen.

Acceptance still requires rolling asleep ≥Mild **strictly <10%**, exact assessed tick membership, all sleep/exercise/gap/stability gates and **every paired awake published state equal to reference**, including the first ticks after wake. Inspect raw state minutes and report-only returns/stages/distributions as specified in the plan. No aggregate tradeoff can replace an awake mismatch or an unmet primary gate.

**The principal rejection risk is shared temporal memory.** Although the new eligibility formula applies only asleep, reduced strain and a different last smoothed state can alter the first awake decisions or later checkpoints. Unchanged awake formulas do not guarantee unchanged awake outputs. Freeze inherited-entry-strain and near-wake fixtures first; any awake-state mismatch rejects this candidate under revision 1. Do not add a shadow engine, synthetic strain restoration, special wake grace period or looser tolerance to rescue it within this experiment.

The change could also suppress meaningful sustained HR shifts for which duration currently supplies corroboration. These public cohorts have no clinical stress ground truth; even a gate pass would not establish preserved clinical sensitivity, real-dose benefit or device generalization. Source hashes, parity and persistence evidence remain engineering checks.

## Reproduce the investigation

Run only against the accepted public control output, using a fresh directory under the configured external scratch root:

```sh
python3 Tools/investigate_sleep_control.py \
  --control-run <accepted-control-reproduction-directory> \
  --output <fresh-directory-under-external-codex-scratch>
```

The runner seals input/source/harness identities before execution, requires all original trace fields to remain equal, checks the synthetic production result and emits `summary.json`. It reads no private exports and implements no candidate. Do not publish its participant-level inputs, diagnostic traces or calibration files. Only the aggregate evidence above is included in this guide.
