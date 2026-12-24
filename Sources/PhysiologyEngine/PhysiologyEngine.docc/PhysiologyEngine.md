# ``PhysiologyEngine``

Assess sustained changes in heart rate and raw SDNN relative to personal baselines.

## Overview

The host supplies readings, asleep intervals, activity and availability context.
This package performs no HealthKit queries, networking, UI or notifications.
It is a wellness algorithm, not a diagnostic or treatment system.

Create one ``PhysiologySession`` per participant/store and keep one writer.
Ingest ``PhysiologyReading`` values and advance chronologically with a complete
``PhysiologyContext`` snapshot. Display ``PhysiologyAssessment/state`` rather
than the legacy physiological channel. Snapshot rows are sparse and cannot be
counted as state minutes.

The raw HRV metric is SDNN in milliseconds. Missing evidence remains unavailable;
do not substitute RMSSD or manufacture HRV. The current public rolling sleep
result is 23.2% Mild-or-higher asleep ticks against an unmet target below 10%.
Neither tests nor that cohort replay establishes clinical validity.

Cancellation throws `CancellationError`; budgets ≤0.25 seconds are rejected.
An incomplete zero-tick slice throws ``PhysiologyError/insufficientBudget``;
increase the budget or reschedule. Preparation cost is outside that budget.
Default ``PhysiologyReadingLimits`` are software bounds, not clinical ranges.

The device calendar/time zone drives segmentation. Per-session calendars,
correction, pruning and reset APIs are not yet provided. The host owns consent,
retention, backup policy and complete participant deletion after closing stores.

## Topics

### Processing observations

- ``PhysiologySession``
- ``PhysiologyReading``
- ``PhysiologyReadingLimits``
- ``PhysiologyContext``
- ``PhysiologyProgress``
- ``PhysiologyError``

### Supplying evidence

- ``SleepContext``
- ``DailySleepSummary``
- ``StepInterval``
- ``DailySignal``
- ``PhysiologyContextEvent``

### Inspecting results

- ``PhysiologyAssessment``
- ``PhysiologyState``
- ``PhysiologyDecisionTrace``
- ``PhysiologyBaseline``
