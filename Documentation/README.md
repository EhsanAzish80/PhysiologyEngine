# Developer and evidence guide

PhysiologyEngine is a local, stateful wellness engine for timestamped heart rate and raw SDNN. It compares readings with personal baselines and maintains a published state with temporal memory. It does not measure a person's feelings, diagnose a condition, or prove why a reading changed.

These documents consolidate the engineering decisions and recorded testing from the December 2026 development cycle. They describe the production decision version `neuroease-2.0-engine-20261223`, as packaged in 0.1.1. Historical reports are summarized rather than copied: no private participant measurements, identifiers, traces, screenshots or original graphs are published here. Charts are newly rendered from explicitly identified public-cohort aggregate tables or synthetic policy examples.

## Reading order

| Document | What it answers |
|---|---|
| [Integration guide](INTEGRATION.md) | How do I supply readings, learn baselines, resume work and display honest history? |
| [Decision reference](DECISIONS.md) | What causes each state, and what are the evidence boundaries? |
| [Engineering decision record](HISTORY.md) | Why were sleep, readiness, persistence and context policies changed? What was rejected? |
| [Public replay results](PUBLIC-REPLAY.md) | What was tested on MMASH and BIDSleep, with what denominators and failures? |
| [Testing and performance](TESTING.md) | Which evidence belongs to the original app, and which checks ship with this package? |
| [HRV experiments](HRV-EXPERIMENTS.md) | Why SDNN remains the production input; how the research-only RMSSD variants worked. |
| [Limitations and open work](LIMITATIONS.md) | What remains unresolved before broader claims or new use cases? |
| [Prospective validation plan](PROSPECTIVE-VALIDATION.md) | Which fixed controls and acceptance gates must a future calibration candidate satisfy? |
| [Control reproduction](CONTROL-REPRODUCTION.md) | How is the existing public harness reused to check exact v0.1.1 replay parity? |
| [Sleep residual investigation](SLEEP-INVESTIGATION.md) | Why does rolling Mild remain common, and what single experiment is proposed? |
| [Figure provenance](FIGURES.md) | Which values generated each graph, and how can I reproduce it? |
| [Sources and attribution](SOURCES.md) | Research sources, dataset licenses and local evidence lineage. |

Start with the [root README](../README.md) for installation and a minimal example. [ARCHITECTURE](../ARCHITECTURE.md), [source hashes](../SOURCE-PROVENANCE.md) and [extraction validation](../VALIDATION.md) remain the technical baseline.

## Evidence levels

**Source behavior** is directly inspectable in this repository. **Package verification** is the included synthetic tests and CI. **Historical public replay** is a transcription of recorded cohort results; adding these documents did not rerun those cohorts through the extracted package. **Engineering choice** is a selected policy, not a physiological law. None of these is clinical validation.

The largest remaining calibration limitation is explicit: rolling BIDSleep asleep ≥Mild is **23.1977%**, against an original **<10%** target. The Night floor was accepted as a partial improvement, not as a passed calibration gate.
