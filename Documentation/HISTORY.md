# Engineering decision record: December development cycle

This is a decision history, not a chronological dump of private reports. The decisions below were developed during the roughly two-week cycle ending with the 23 December 2026 production engine. They remain relevant to users of the extracted package. Private experiments are described only as mechanisms; their recordings, participant identities and derived measurements are omitted entirely.

## 1. Make persistence reflect the published state

**Problem:** a saved legacy physiological state could disagree with the smoothed state shown to the user. Deferred writes could also suppress forensic evaluation logging, and mixed live/buffer exports could look like duplicate physiological chains.

**Decision:** decouple evaluation insertion from save timing; persist on published-state change, preliminary-state change or five minutes. Save published state on snapshots, retain provenance, and export persisted canonical evaluations rather than mixing in-memory buffers. A single evaluator/checkpoint owns each tick. Timestamp uniqueness is a final storage defense.

**Repair:** use the existing version-change/chunk path to replace affected snapshots and evaluations together. A separate repair epoch allowed a historical presentation repair without misrepresenting a decision-formula change. Preserve completed chunks, original check-ins and their decision-time evidence. Reconstruction/backfill must be labelled; never rewrite them as observations that were truly published at the time.

**SDK boundary:** the session uses the same coordinator and dedicated schema. The full app's CSV exporter, notification receipts, check-in UI and retention jobs are not shipped here.

## 2. Treat sleep as data with availability

**Problem:** clock-based Night and daytime bins can mix asleep and awake physiology. Sleep intervals may arrive after an episode ends, so a live decision can legitimately lack context that a retrospective replay knows.

**Decision:** asleep-only Night learning, pooled awake HRV, ±10-minute admission edges and explicit awake-night mapping. Merge episodes across ≤20-minute gaps for the cap. Require both standardized and absolute raw-HR eligibility for High. Keep raw SDNN.

**Why no silent sleep assumption:** missing or failed queries cannot safely mean “awake” or “Calm.” Production uses logged clock/legacy fallback and later repairs through the existing rewind path when sleep becomes available. An empty read cannot prove denied permission versus no records; provenance must retain that ambiguity.

## 3. B0 — distinguish backlog truncation from data loss

A failing catch-up test expected `droppedBefore` after clearing the saved engine version. That setup invoked **version repair**, not ordinary same-version backlog processing. Version repair records its 24-hour bounds separately; nil `droppedBefore` was not raw-sample deletion.

The test was corrected, with separate coverage for ordinary backlog capping and version repair. Existing raw rows and older unaffected snapshots were verified unchanged, and replacement timestamps unique. The coordinator can deliberately leave older missing ticks unassessed; the host must surface that boundary rather than invent history.

## 4. B1 — release only sleep-attributed strain

A cap alone can still leave accumulated sleep strain to publish after waking. Capture episode entry strain/band, remove only net episode gain on exit, and require fresh awake current evidence before inherited Moderate/High publication. Preserve extreme fresh-low-HRV evidence. No new fixed post-wake grace period or threshold was introduced.

## 5. B2 — repair late sleep, without a second writer

Keep the existing rewind bounds, transactions, historical watermark and immutable decision-time evidence. Sleep observer/summary changes mark an in-memory dirty generation; persist only dirty/acknowledgment edges. A newer delivery must survive an older awaited slice. Invalidate the cache only for a dirty ticket.

Profiling found repeated environment/flag dictionary bridging on the no-repair path, not a needed per-tick repair query. Cache immutable launch configuration in the experimental harness; production ultimately removes the behavior switches altogether. The healthy path adds no sleep-marker SwiftData fetch per tick. [Testing](TESTING.md) keeps the original timing failures and the later acceptance separate.

## 6. B3 — evaluate spread candidates, accept a partial fix

The original aim was **<10% asleep ≥Mild on rolling BIDSleep**. Candidate (a), √(within²+between²), produced **31.0907%** versus **32.1981%** control. Candidate (b), max(existing Night HR scale, 6 bpm), produced **23.1977%**. Neither met the target.

The Night floor was later accepted explicitly as a **partial improvement**, with the failed target retained. It changes Night scale, not awake baseline parameters. Stateful carry-over can still change awake output: MMASH own-day awake Mild fell **635→620 minutes**, while its Moderate and High totals stayed unchanged. “Night-only parameter” does not mean “all awake ticks byte-identical.” A separate UI sleep-band idea was not implemented by the engine or this package.

## 7. B3c — reject both duration normalization variants

The duration channel uses an RMS-deviation rule rather than the segment scale. Two pre-registered experiments applied the active scale to duration eligibility in every segment: (c) alone, and (d) plus Night floor 6. Both kept the 0.10 contribution cap and 0.13 accumulation threshold.

Rolling BIDSleep remained **31.5957% / 19.4992%**, both above target. MMASH population awake Mild increased **2216→2673 minutes** and Moderate **0→67.5 minutes**. Passing exercise/gap/stability checks did not justify calling these extra daytime classifications correct. Both variants were rejected; their selectors and decision paths were removed from production and retained only in the original experimental harness. No alternative threshold was searched until a score passed.

## 8. B4 — independent segment readiness

An all-four-baselines barrier blocked ready daytime segments because another segment lacked training. Save/withdraw each segment independently, preserving the existing 20 HR / 3 HRV / 3-day minima and 3-current-HR assessment requirement. Unready periods are explicit Not assessed coverage, never a borrowed Calm.

The acceptance rule was corrected to “assess a ready segment once its current evidence is sufficient,” applied equally to before/after. A demand to assess every burst regardless of readiness was rejected rather than met by lowering minima. Public seeded traces stayed unchanged; cold-start tests verified honest unavailability.

## 9. B5 — decision-time provenance

Persist actual baseline parameters/versions, input counts/timestamps, selected segment, activity/sleep availability, strain before/after, decay and checkpoint scope. Audit data must not alter the runtime checkpoint identity or decision arithmetic. Missing/corrupt legacy evidence remains unknown. Input receipt is not a fabricated historical HealthKit arrival time; sleep-query observation time is separate. Repair preserves the original evidence and labels the replacement.

## 10. B6 — explicit stimulant classification, no caffeine discount

Select 6 bpm only for explicitly classified stimulant medication, with the existing 4/10/6-hour windows, a 75% plateau, linear taper and max-overlap rule. Missing class decodes to unsure. Caffeine stays a named zero-bpm parameter with explanatory context.

An early draft also discounted wake authorization; that was removed before acceptance and a raw-HR wake-boundary regression added. The raw High rule, raw zHR, duration channel and readiness remain unchanged. Public cohort traces without classified stimulant events establish preservation, not real-dose efficacy. Synthetic dose tests establish the intended mechanism only.

## 11. Production promotion and package extraction

All accepted behavior became unconditional in Debug and Release under the existing checkpoint-compatible engine identifier. Old UserDefaults/environment values cannot disable production features. The version change enters the explicit 24-hour repair. Missing sleep is a logged fallback, not a thrown catch-up failure. Historical fix11 and rejected variants remain separate controls in the original harness, not runtime options in the SDK.

The package extraction preserves the decision path, removes UI/HealthKit convenience dependencies and provides a public DTO/session facade. Three source adaptations are hash-documented: remove a presentation-only color, remove an app-only HealthKit convenience, and add a compiler-compatible explicit initializer. Source and frozen-oracle parity are separate from broader cohort evidence; see [validation](../VALIDATION.md).
