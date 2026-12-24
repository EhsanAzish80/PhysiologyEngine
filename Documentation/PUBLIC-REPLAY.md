# Historical public-cohort replay

These are **recorded historical aggregate results**, not a new package benchmark or clinical study. No private pilot result is included. The original app replay harness supplied the frozen engines; the extracted package has its own smaller synthetic parity suite.

## Inputs and scenarios

| Cohort | Prepared subset actually used | Inputs and caveats |
|---|---|---|
| MMASH 1.0.0 | 18 subjects; 4 manifest-flagged exclusions from 22 | Prepared HR roughly every five minutes; sparse SDNN, activity and diary events. Input cadence retained; clocks re-anchored under the recorded protocol. |
| BIDSleep 1.0.1 | 47 subjects, 253 nights | Real watch HR and EEG sleep stages. **No SDNN supplied; no HRV synthesized.** |

Sources: [MMASH](https://physionet.org/content/mmash/1.0.0/) and [BIDSleep](https://physionet.org/content/bidsleep-dataset/1.0.1/). See [attribution](SOURCES.md); code licensing does not replace dataset terms.

- **Own-day (MMASH):** baselines seeded from the same person's own recording. An optimistic same-day reference, **not causal live learning**.
- **Population:** fixed reference baselines. Useful sensitivity/control scenario, not proof of personal learning or defaults shipped by the SDK.
- **Rolling multi-night (BIDSleep):** learn from earlier nights and score the next. 47 first nights are learning-only; **206 scored nights**. Preserve this public protocol rather than silently changing it to a different learner window.
- Every engine evaluates at **30-second ticks** while prepared input measurements keep their original cadence. A five-minute tick run was rejected because the High persistence policy resets after gaps >60 seconds.
- A complete comparison matrix is **990 runs / 988,796 ticks**, including historical fix11 and candidate/production arms. Runs are configuration/scenario recordings, not 990 independent people.

## Frozen score definitions

| Check | Rule |
|---|---|
| Exercise | ≥Moderate share ≤5% during activity and 20 minutes afterward. |
| Sleep | ≥Moderate share ≤3% during supplied asleep spans, High ticks =0. |
| Missing data | Gaps >20 minutes without HR must not be represented as Calm. |
| Stability | Per person/config/scenario: total transitions / total awake exposure; flag >3/hour. Do not average per-night rates. |
| Short returns | A→…→A within **≤300 seconds**, including exactly five minutes, is report-only. Never bridge gaps/unassessed ticks/recordings. |
| Night calibration | Asleep ≥Mild <10% on rolling baselines was the additional target; **still failed**. |
| Caffeine, label correlation, stages | Report-only; no post-hoc passing threshold. |

Sleep percentages divide by **all eligible asleep ticks**, including unassessed coverage in the denominator; they are not rates only among assessed ticks. Aggregate sleep rates are weighted by tick exposure, not a simple average of subjects or nights.

“Zero violations” refers to these operational replay rules, not diagnostic sensitivity/specificity. Some controls fail the sleep rules, and the residual Mild target remains explicitly unmet.

## Sleep spread and rejected candidates

![Historical public rolling sleep comparison](figures/night-candidates.svg)

| Rolling BIDSleep configuration | Asleep ≥Mild | Decision |
|---|---:|---|
| B2 control | 32.1981% | Comparison baseline |
| (a) between-night decomposition | 31.0907% | Not selected |
| (b) Night floor 6 | 23.1977% | Accepted **partial** fix, target failed |
| (c) duration normalized to active scale | 31.5957% | Rejected |
| (d) (c) + floor 6 | 19.4992% | Rejected, target failed and awake cost |

(a) uses within=max(3, 1.4826×MAD of night-centered residuals), between=sample SD of nightly medians, scale=√(within²+between²), grouped noon-to-noon. The original pooled MAD already contains between-night variability: this decomposition **lowered** the scale on 40/206 recordings. It is not automatically a broader denominator.

## Awake cost of the duration experiments

Each MMASH scenario contains **19,254 awake minutes**, including 632 Not assessed. Shares below use all awake ticks. These are model outputs without ground-truth labels.

| Scenario / variant | Mild min | Moderate min | High min |
|---|---:|---:|---:|
| own-day / B2 control | 635 | 0 | 67.5 |
| own-day / c | 1104 | 0 | 67.5 |
| own-day / d | 1092 | 0 | 67.5 |
| population / B2 control | 2216 | 0 | 116 |
| population / c | 2673 | 67.5 | 116 |
| population / d | 2673 | 67.5 | 116 |

![Public awake cost of rejected candidates](figures/awake-candidates.svg)

## Stage breakdown does not isolate one sleep stage

These are rolling BIDSleep **stage-conditional asleep ≥Mild percentages**, not each stage's share of all alarms. They must not be summed.

| Stage | B2 control | Floor 6 selected | (c) | (d) |
|---|---:|---:|---:|---:|
| N1 | 28.5764% | 20.165% | 28.1028% | 17.2002% |
| N2 | 32.0046% | 23.251% | 30.4749% | 18.6103% |
| N3 | 35.2738% | 26.084% | 36.9939% | 24.1679% |
| REM | 31.3357% | 21.717% | 30.2772% | 17.8749% |

![Public sleep-stage rates](figures/sleep-stages.svg)

The broad rates, including N3, motivated a night-offset/spread investigation rather than a claim that REM alone explains Mild. No sleep-stage-specific production rule was added.

## Accepted B6 configuration, preserved through production promotion

| Scenario | Asleep ≥Mild | Sleep ≥Moderate failures / High ticks | Exercise / gap / person-stability failures | ≤5-minute returns |
|---|---:|---|---|---:|
| BIDSleep rolling | 23.1977% | 0 / 0 | 0 / 0 / 0 | 1 |
| BIDSleep population | 54.9715% | 0 / 0 | 0 / 0 / 0 | 3 |
| MMASH own-day | 8.4204% | 0 / 0 | 0 / 0 / 0 | 1 |
| MMASH population | 23.1194% | 0 / 0 | 0 / 0 / 0 | 2 |

High=0 applies to **asleep ticks**, not every awake portion of a night recording. Sleep Mild remains common. Per-person stability passes while short-return flags remain present. Population results must not be pooled with rolling results as though they measured the same baseline quality.

B1 introduced two short-return flags and removed one across the public matrix; later accepted floor6 reduced rolling returns. Reporting a passing stability rate never erased those additions. Per-night rates remain report-only because short awake exposure can inflate a one-transition rate.

## Context preservation and synthetic checks

MMASH has 13 diary caffeine events, evaluated in 90-minute windows (2,340 ticks per configuration/scenario, all assessed). B6 changed **zero state ticks** in those windows. Accepted v2 own-day minutes were 1170 Calm /0 Mild /0 Moderate /0 High; population was 721.5 /433 /0 /15.5. These are event-window sums, not whole-day minutes; overlapping windows would count twice. Event-start availability is an explicit replay assumption.

Neither public cohort supplies explicitly classified stimulant-dose observations. The selected 6-bpm policy therefore has synthetic mechanism evidence, not cohort dose-response evidence. The recorded stationary synthetic example (baseline 70 bpm, scale 6, 120.5 assessed minutes) stayed Calm for +5 bpm with an explicit stimulant; +20 bpm sustained produced 106 High minutes. The raw High rule was not muted. Boundary/class/overlap tests complete that mechanism evidence.

## Release promotion parity and limits

The final production Release gate retained the accepted B6 physiological/coverage/stability results over the same 990 runs. Existing decision payloads matched; **989/990 whole trace files** were byte-identical. One trace added empty/zero context provenance on 207 ticks, with no state, strain, z-score, assessment or input change. Do not turn “decision-equivalent” into “every file identical.”

These tables were transcribed from the original aggregate report and are not independently recomputed by this documentation change. Raw research downloads, prepared records, subject-level outputs and the original full replay harness are not bundled with the SDK. A cohort rerun requires obtaining the datasets under their own terms and a matching preparation/availability adapter.
