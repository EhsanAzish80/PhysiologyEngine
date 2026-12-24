# Production decision reference

Scope: production decisions packaged in 0.1.1. This describes implementation, not medical thresholds. Older source comments can describe superseded scoring; executable policies and tests are authoritative.

## Pipeline

```mermaid
flowchart TD
    A[Timestamped HR and SDNN + available context] --> B[Validate, merge, retain timestamps]
    B --> C[Personal segment baseline / explicit fallback]
    C --> D{Baseline and current evidence sufficient?}
    D -- No --> E[Not assessed coverage]
    D -- Yes --> F[HR, duration, age-weighted HRV evidence]
    F --> G[Strain accumulation / recovery / hysteresis]
    G --> H[High override + sleep and wake bounds]
    H --> I[Preliminary state]
    I --> J[Smoothing and published state]
    J --> K[Atomic snapshots, evaluation provenance, checkpoint]
```

This diagram groups responsibilities; it is not a claim that each helper executes in this exact call order. The implementation constructs the eligible High policy before final state mapping.

## Personal baseline and standardized signals

Location: `Internal/BaselineEngine.swift`, `ActivityHistory.swift`, `EngineSafeguards.swift`.

| Rule | Production policy | Reason for keeping it |
|---|---|---|
| Center | Per-segment robust median | Compare with personal context, not a population stress threshold. |
| Scale | Scaled MAD with floors: HR Night 6 bpm, awake 3 bpm; HRV 5 ms | Avoid near-zero denominators; Night 6 is a partial calibration choice. |
| Standardization | (observation − center) / floored scale | Positive HR and negative HRV are the load-related directions. “z” here uses a robust scale, not a guaranteed Gaussian SD. |
| Window/readiness | 28 prior completed days; HR 20, HRV 3, 3 qualifying days | Preserve evidence requirements rather than turning missing training into Calm. |
| Segments | Asleep → Night; awake stationary → clock-based Morning/Midday/Evening | Separate asleep physiology from daytime learning. |
| Awake 00–06 | Excluded from training; evaluated against Evening when sleep context is available | Avoid contaminating asleep-only Night. |
| Sleep edges | ±10 minutes excluded from baseline admission | Reduce boundary ambiguity; exclusion is for learning, not automatic removal of assessed ticks. |
| HRV pools | One awake pool; separate asleep Night pool | Sparse awake HRV should not make every clock segment depend on its own few samples. |
| Missing sleep | Clock segments + legacy baseline method, with reason | Missing context must not stop catch-up or manufacture an assessed state. |

Clock ranges are local 06:00–12:00 Morning, 12:00–18:00 Midday and 18:00–24:00 Evening. The clock-only fallback uses 00:00–06:00 Night. Asleep membership takes precedence when sleep context is available.

Per-segment readiness means the current segment is checked independently; readiness in another segment cannot certify this one. Current evidence additionally needs at least **3 valid HR readings**. The core uses recent windows and a latest-HR age boundary of 10 minutes; a fresh HRV cannot replace missing required HR.

## Current evidence and temporal memory

Location: `RiskEngine.swift` (`CurrentLoadEvidence`), `HistoricalReadCache.swift`, `StrainBandPolicy.swift`, `StrainRecoveryPolicy.swift`.

- Deviation scores are directional and clamped: HR=`clamp(zHR/3, 0, 1)`, low HRV=`clamp(−zHRV/3, 0, 1)`. Medication changes only the HR score input, while trace zHR remains raw.
- HR-channel contribution: `0.20 × hrDeviationScore + 0.10 × elevatedDurationScore`.
- HRV contribution, while age is nonnegative and **strictly <20 minutes**: `0.40 × (1 − age / 20 minutes) × lowHRVScore`. Otherwise zero. Age uses the original measurement time, not fetch or save time.
- Current evidence accumulates strain only when its sum is **>0.13**. Optional day factors do not redistribute weight into current HR/HRV when unavailable; they can scale accumulation by up to 20%.
- Observed accumulation time is bounded to at most one minute per update. This prevents an old cursor from treating a long gap as continuous observed load.
- In the recovery branch strain decays exponentially with a **30-minute half-life**, bounded to **0…150**. The existing detected-breathing branch preserves strain rather than interpreting an abrupt HRV jump as measured whole-body recovery. Trend penalties and the rest of the existing stateful path remain in force.
- Mild enters at strain **20**, exits below **15**. Moderate enters at **90**, exits below **75**. Hysteresis reduces immediate back-and-forth changes. **High is an independent override**, not a fourth strain threshold.

The duration channel intentionally retains its historical recent-hour RMS-derived deviation threshold. Normalizing it by segment scale was tested and rejected because its whole-suite effect was not the expected simple calming change. Do not assume every evidence component is measured in the same units.

![Synthetic strain recovery policy](figures/recovery-policy.svg)

The figure evaluates the isolated exponential helper only. It does not simulate complete engine output, state smoothing, breathing detection, sleep or renewed load.

## Smoothing is separate from evidence freshness

Worsening publication needs two consecutive preliminary states at the new severity. Improvement needs four confirmations, or six when HRV is absent or older than 20 minutes. These are evaluation counts, not independently sampled readings or a new five-minute timer. The reference is the last smoothed runtime state, never an arbitrary persisted row.

At exactly 20 minutes, the current HRV vote is already zero (`age <20`), but the inherited smoothing stale predicate is `age >20`; the four-confirmation branch still applies at that exact boundary. This distinction is preserved, not silently harmonized in documentation or extraction. Sleep/wake bounds and no-evidence handling still apply around smoothing.

## High and activity

Location: `HighOverridePolicy.swift`, `RiskEngine.swift`.

HR-based High requires **zHR >3 AND raw HR at least 15 bpm above the segment median**, plus the existing five-minute persistence/continuity rule. The policy requires fresh, advancing HR evidence; a >60-second evaluation gap resets its timers. Its exit uses the eligible policy zHR <2.5 sustained for two minutes; failing the absolute margin supplies policy zHR=0. Reprocessing one old reading does not earn five minutes of persistence.

Explicit moving activity suppresses the HR override. **Unknown activity does not**; this is an inherited limitation worth handling honestly in explanations. Fresh extreme low HRV, **zHRV <−3**, is a separate override. High-HR eligibility and wake authorization use raw HR even when a medication allowance exists.

## Sleep cap and leaving sleep

Asleep intervals separated by at most **20 minutes** form a merged sleep episode. The HR-driven published result is capped at Mild within the episode, including its short internal gaps. The fresh-low-HRV override remains eligible. `elevatedSleepHR` records the elevated sleep HR observation; it is not a diagnosis or a notification.

B1 records entry strain/band. At episode exit it retains `min(current, entry)` strain, removing net sleep-attributed gain without restoring already-recovered strain or inventing recovery below entry. Inherited Moderate/High needs fresh awake current evidence before it can publish after wake. This is **not** a fixed-duration post-wake grace period; that experiment was not promoted.

## Explicit context allowance

Only explicitly classified **stimulant** events receive a **6-bpm** allowance for the Mild/Moderate HR-deviation load path. Profile windows are 4/10/6 hours. Full allowance lasts through the first 75% of the window; then it tapers linearly to zero. The exact end is excluded. Overlapping events use the maximum allowance, never a sum.

![Synthetic stimulant allowance](figures/allowance-policy.svg)

This is a policy curve, not a measured drug-response curve. Classification is supplied by the host, never inferred from a medication name. Missing/unsure/non-stimulant classification receives zero. Caffeine receives **0 bpm**, while its context remains in provenance. Duration evidence, raw High eligibility, raw zHR and post-wake authorization are not discounted. See [sources](SOURCES.md) for the limited population evidence behind this engineering choice.

## Durable truth and replay

`RiskSnapshot` holds the published state alongside its legacy physiological channel. `RiskEngineEvaluation` holds published/preliminary decisions at change-or-five-minute cadence, with engine version, save time and provenance. Persistence deferral batches saves; it does not disable evaluation logging. Forensic backfill is not a genuine published decision. Sleep repair is identified as repaired history and preserves the original audit boundary in the app.

One evaluator owns each tick through the catch-up watermark; foreground work resumes after it from the shared checkpoint. Unique timestamp constraints defend storage, but are not a substitute for single-writer runtime state. Rewind removes/replaces snapshots and evaluations in the same committed prefix. Version changes use the existing explicit **24-hour repair**, not a parallel launch replay job.
