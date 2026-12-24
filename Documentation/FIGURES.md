# Figure provenance and reproducibility

All five figures are **newly rendered for this guide**. No original participant graph, screenshot, time series, subject ID, pilot aggregate, local export or raw dataset was copied. Removing a name from a health graph is not sufficient anonymization; private-derived graphs were excluded entirely.

| Figure | Data type | Source / exact values |
|---|---|---|
| [Night candidates](figures/night-candidates.svg) | Historical public aggregate | Original Phase-B B3/B3c tables; rolling BIDSleep asleep ≥Mild: control 32.1981, between 31.0907, floor6 23.1977, c 31.5957, d 19.4992 percent. 47 subjects /206 scored nights. |
| [Awake candidates](figures/awake-candidates.svg) | Historical public aggregate | Original B3c table; MMASH own-day Mild 635/1104/1092 min; population Mild 2216/2673/2673, Moderate 0/67.5/67.5 min. Per-scenario awake denominator 19,254 min; 18 subjects. High unchanged, omitted from plot. |
| [Sleep stages](figures/sleep-stages.svg) | Historical public aggregate | Original B3 and B3c stage tables; B2 N1/N2/N3/REM 28.5764/32.0046/35.2738/31.3357%; floor6 20.165/23.251/26.084/21.717%. Stage-conditional rates, not additive totals. |
| [Recovery](figures/recovery-policy.svg) | Synthetic formula | `100 × 0.5^(minutes/30)`; isolated existing recovery helper, not a whole-engine replay or observed physiological recovery. |
| [Allowance](figures/allowance-policy.svg) | Synthetic formula | 6 bpm through 75% of 4/10/6-hour windows, then linear taper to zero; not pharmacokinetics or a measured response. |

The source values also appear in accessible Markdown tables in [Public replay](PUBLIC-REPLAY.md). See [attribution](SOURCES.md) for the underlying public cohorts and their licenses. Chart inputs are hard-coded aggregate constants; the script does not read any dataset, export, database, or original report. Publication of selected public results does not mean raw research data is MIT-licensed.

## Regenerate

With Python and matplotlib installed, from the repository root:

```sh
MPLCONFIGDIR=/path/to/writable/cache python3 Tools/render_documentation_figures.py
python3 Tools/check_documentation.py
```

Matplotlib is an **optional documentation tool**, not a Swift Package/runtime dependency. SVG text remains searchable, includes title/description metadata and omits generation dates and personal filesystem paths. The renderer uses a fixed SVG ID salt for reproducibility; SVG text/layout may still vary across matplotlib versions. The published figures were generated with matplotlib 3.9.4.

Do not describe these historical transcriptions as a new native replay. Updating a plotted number requires an identified public source and the same denominator/configuration, not selecting a more favorable result from another scenario.
