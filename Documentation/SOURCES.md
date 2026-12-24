# Sources, evidence lineage and attribution

## Local engineering evidence

The prose/tables in this guide were checked against the original project's public engineering records for the December cycle: `PHASE-B-REPORT.md` (B0–B6 and production promotion), `PUBLIC-DATA-REPLAY.md` (scenarios and stage addendum), `RELEASE-2.0-INTEGRATION-RESUME-REPORT.md` (later timing failure) and `RELEASE-2-FINALIZATION-REPORT.md` (explicit A/B acceptance). These original working reports are not redistributed: they contain app-specific paths and historical context outside the SDK. The guide uses selected public aggregate tables, not private pilot artifacts.

Current implementation references are in [source provenance](../SOURCE-PROVENANCE.md), [architecture](../ARCHITECTURE.md), [package validation](../VALIDATION.md) and the source/test files themselves. Documentation work does not constitute a rerun of the historical matrix. Version 0.1.1 CI and package tests are separately reproducible.

## Public research datasets

- Rossi et al. (2020), **Multilevel Monitoring of Activity and Sleep in Healthy People**, version 1.0.0, PhysioNet. [Dataset](https://physionet.org/content/mmash/1.0.0/), [DOI 10.13026/cerq-fc86](https://doi.org/10.13026/cerq-fc86). Source license: **ODbL 1.0**.
- Song, Zhang, Zhou & Dutta (2026), **A Multi-Night Instantaneous Heart Rate and Accelerometry Dataset with EEG Sleep Stage Labels**, version 1.0.1, PhysioNet. [Dataset](https://physionet.org/content/bidsleep-dataset/1.0.1/), [DOI 10.13026/rees-1092](https://doi.org/10.13026/rees-1092). Source license: **ODC-By 1.0**.

Only selected historical aggregate outputs appear here, with their cohort/scenario denominators. No original research downloads, prepared subject files or subject-level traces are bundled. The software's MIT license does not relicense those datasets; obtain them from their source and follow their attribution and reuse terms. No affiliation or endorsement is claimed.

## Context-policy literature

The 6-bpm stimulant policy was selected with reference to an adult trial meta-analysis reporting a pooled resting-HR increase of 5.7 bpm (95% CI 3.6–7.8). A population average is not an individual correction. [Mick, McManus & Goldberg (2013), PubMed](https://pubmed.ncbi.nlm.nih.gov/22796229/).

The original context-policy review also cited coffee RCT meta-analysis evidence with a nonsignificant pooled resting-HR difference. The production choice remains **caffeine allowance =0**; it is not a conclusion that acute caffeine never changes an individual's HR. Multi-week coffee trials cannot establish every preparation's acute effect. [Han et al. (2024), PubMed](https://pubmed.ncbi.nlm.nih.gov/37647856/).

Medication window lengths, 75% plateau/taper and max-overlap are explicit engineering choices, not estimates derived from those studies. The guide is explanatory software documentation, not dosing advice.

## Publication boundary

New narrative, tables, chart labels and chart metadata contain no private participant names, local user paths, receipt identifiers or pilot-derived measurements. Existing license/copyright and Git authorship are retained; these are not participant evidence. Research-author attribution is retained rather than anonymizing published scientific sources.
