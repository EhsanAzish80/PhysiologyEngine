# Limits and open engineering questions

## Residual night calibration

Night floor 6 is a **partial** improvement: rolling BIDSleep asleep ≥Mild remains 23.1977%, above the original <10% target. Population sleep ≥Mild is higher still. The cap can keep HR-driven publication at Mild without proving the underlying evidence is calibrated. A muted sleep presentation may be useful, but presentation must not be described as fixing the engine. No sleep-band UI ships in this package.

The rejected duration normalization changed daytime results and did not meet the target; its removal was deliberate. Reintroducing it or expanding the floor requires a new prospective evaluation, not a silent “unit cleanup.”

## Sleep availability and temporal truth

Completed sleep intervals can arrive after the night. Original live decisions, repaired history and a retrospective sleep-known replay are different evidence sets. Log the actual availability/fallback reason and repair scope; do not claim one is what the phone displayed without decision-time provenance. Caller-provided context can be wrong or incomplete. A cap does not detect sleep independently.

## Sparse evidence and coverage

The 3-HRV readiness requirement can leave HR-only histories unavailable. Missing baseline, missing current HR and stale HRV are different reasons. None establishes Calm. Snapshot cadence is sparse; a timeline must preserve coverage and gaps. The bounded backlog path can intentionally skip old missing ticks and reports its boundary. This is not a complete indefinite-history replay service.

## Activity uncertainty

Unknown activity can still admit the High-HR policy. HR-based inference of wear/stationarity does not prove immobility, and step/workout queries may be incomplete. Public exercise checks are bounded replay rules, not a guarantee against alarms during every form of movement.

## Medication and caffeine

The 6-bpm allowance is a selected engineering policy from population-level evidence, not an individualized dose-response model. Habitual medication effects may already be represented in a personal baseline. The public cohorts contain no explicitly classified stimulant events, so cohort preservation cannot establish real-dose benefit. The fixed window/taper is not a pharmacokinetic model. Raw High and wake eligibility remain protected; caffeine has zero allowance, not a claim that nobody experiences a caffeine-related change.

## Scope of validation

Public cohorts are not an ADHD diagnostic validation group. No sensitivity, specificity, treatment claim or clinical certification follows from these gates. Per-person stability can pass with report-only short returns still present. Seeded own-day and population scenarios differ from causal personal learning. Healthy/research recordings and synthetic fixtures do not establish generalization to every age, condition, medication, device or activity.

## SDK integration limits

- Apple-only frameworks and current OS minimums; no Linux/Android port.
- MainActor facade, synchronous work between yields; no battery/frame-time guarantee.
- Device calendar/time zone is used; no per-participant time-zone selector.
- No public pruning/editing/check-in/notification/HealthKit adapter APIs.
- No silent migration from existing app stores; the host owns deletion and permissions.
- History/context supplied ahead of availability can invalidate a causal replay claim.
- Existing managed source comments include historical descriptions; current code and public SDNN contract take precedence.

A future change should ship with a versioned decision contract, replayable controls, explicit migration/repair behavior, preserved failures and a reproducible prospective gate.

The [prospective validation plan](PROSPECTIVE-VALIDATION.md) fixes the production reference, coverage and awake-preservation controls, <10% rolling sleep target and protected mechanism gates for a future authorized candidate. It is an unexecuted engineering protocol, not a change to production decisions or evidence that calibration has passed.

The [public-control sleep investigation](SLEEP-INVESTIGATION.md) identifies duration-assisted accumulation and retained strain as major mechanisms and proposes one asleep-only corroboration experiment. Its diagnostic replay preserves the original control; no candidate is implemented or scored, and the <10% target remains failed.
