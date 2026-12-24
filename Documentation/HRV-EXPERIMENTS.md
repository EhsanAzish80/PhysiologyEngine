# HRV research choices and non-production experiments

## Production contract: raw SDNN

PhysiologyEngine accepts SDNN in milliseconds and learns SDNN baselines. Do not substitute RMSSD, ln(SDNN) or normalized values into `hrvSDNN`. The formulas may compile with another metric but their learned scales and evidence thresholds would no longer have the documented meaning.

Measurement age and availability are distinct. The current HRV vote tapers with age and becomes zero at 20 minutes; a fetched-old reading is still old. No missing HRV is synthesized, and BIDSleep public replays remain HR-only. HRV freshness is not proof that the reading is artifact-free or caused by stress.

## Beat-series experiments

A separate app test host read heartbeat series associated with existing HRV readings. It computed RMSSD per series from RR intervals, with these preselected artifact policies:

| Variant | RR handling | Series rejection |
|---|---|---|
| Deletion reference | Drop RR outside 300–2000 ms and successive differences >20%. | Reject if >10% removed. |
| A4 correction | Mark the same artifacts, linearly interpolate neighboring valid intervals. | Reject if >20% corrected or <30 beats. |

RMSSD is the square root of the mean squared difference between successive valid/corrected RR intervals. Interpolation policy changes what “successive” means and must be recorded with the result. A whole rejected series is unavailable, not zero HRV. Do not reconstruct missing series from an SDNN scalar, and do not assume sleep/workout/movement explains every rejection.

The original experiment requested availability, rejected-series counts, per-day SDNN/RMSSD correlation and overlap with step samples. Those outputs and graphs depend on private recordings and are deliberately **not reproduced or numerically summarized here**. Synthetic tests covered the artifact methods; the production decision engine was not wired to RMSSD.

## Log HRV and sleep segmentation

Research-only variants compared raw SDNN with ln-HRV robust baselines and sleep-aware segmentation, including separate asleep Night HRV and pooled awake HRV. For a log-domain median m and robust scale s, a displayed −2/−3 scale boundary can be back-transformed as exp(m−2s) / exp(m−3s); these are not raw-millisecond SDNN thresholds and are not guaranteed normal-distribution percentiles.

No ln-HRV or RMSSD engine path was promoted in the production 2.0 engine. Sleep-aware admission, pooling and episode handling were promoted separately, with raw SDNN preserved. Public-data absence of HRV cannot validate an HRV channel, and correlation between SDNN and RMSSD would not establish interchangeability.

## Reproducing future work safely

Keep the metric, units, artifact policy, missing-data rule and availability timestamp explicit. Separate beat-quality rejection from physiological interpretation. Pre-register the comparison and retain rejected counts rather than selecting only clean-looking series. Do not publish participant traces or derived graphs merely by removing a name; use synthetic examples or properly attributed public inputs.
