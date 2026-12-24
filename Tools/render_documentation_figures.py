"""Render public historical aggregates and synthetic policy curves only.

Optional documentation dependency: matplotlib. Never reads participant data,
app reports, local datasets, network resources or a SwiftData store.
"""
import math
from pathlib import Path
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'Documentation' / 'figures'
OUT.mkdir(parents=True, exist_ok=True)
plt.rcParams.update({'font.family': 'DejaVu Sans', 'font.size': 11,
                     'svg.fonttype': 'none', 'svg.hashsalt': 'physiology-docs-v1',
                     'axes.spines.top': False, 'axes.spines.right': False,
                     'axes.titleweight': 'bold', 'savefig.facecolor': 'white'})
GREEN, BLUE, ORANGE, PURPLE, GRAY = '#267C65', '#386EB5', '#B95D23', '#78539E', '#596575'

def save(fig, filename, title, description):
    fig.savefig(OUT / filename, bbox_inches='tight', metadata={
        'Date': None, 'Creator': 'PhysiologyEngine documentation',
        'Title': title, 'Description': description})
    plt.close(fig)

fig, ax = plt.subplots(figsize=(10, 4.8))
labels = ['B2 control', '(a) Between-night', '(b) Night floor 6', '(c) Duration scale', '(d) Duration + floor 6']
values = [32.1981, 31.0907, 23.1977, 31.5957, 19.4992]
bars = ax.barh(labels, values, color=[GRAY, BLUE, GREEN, PURPLE, PURPLE])
ax.invert_yaxis(); ax.set_xlim(0, 40)
ax.axvline(10, color=ORANGE, linestyle='--', label='Original target: strictly below 10%')
for bar, value in zip(bars, values):
    ax.text(value + .4, bar.get_y() + bar.get_height()/2, f'{value:.2f}%', va='center')
ax.set_xlabel('Share of asleep ticks classified Mild or higher (%)')
ax.set_title('Rolling BIDSleep: none of the candidates met the target', pad=14)
ax.legend(loc='lower right', frameon=False)
fig.text(.01, -.035, 'Historical public aggregates · 47 subjects / 206 scored nights · Floor 6 accepted as partial; c/d rejected.', fontsize=9, color=GRAY)
save(fig, 'night-candidates.svg', 'Night calibration candidates',
     'Historical public BIDSleep rolling rates: control 32.1981%, between 31.0907%, floor6 23.1977%, c 31.5957%, d 19.4992%. Target below 10%, unmet. Not new measurements.')

fig, axes = plt.subplots(1, 2, figsize=(10.6, 4.4), sharey=True)
for ax, title, mild, moderate in zip(axes, ['Own-day (optimistic)', 'Population'],
                                    [[635, 1104, 1092], [2216, 2673, 2673]],
                                    [[0, 0, 0], [0, 67.5, 67.5]]):
    x = list(range(3)); ax.bar(x, mild, color=BLUE, label='Mild')
    ax.bar(x, moderate, bottom=mild, color=ORANGE, label='Moderate')
    ax.set_xticks(x, ['B2 control', '(c)', '(d)']); ax.set_title(title)
    for i, (m, n) in enumerate(zip(mild, moderate)):
        ax.text(i, m+n+40, f'{m:g}' + (f' + {n:g}' if n else ''), ha='center', fontsize=10)
    ax.set_ylim(0, 3150)
axes[0].set_ylabel('Awake state minutes, summed across recordings')
axes[1].legend(frameon=False, loc='upper left')
fig.suptitle('Rejected duration variants increased awake classifications', fontweight='bold')
fig.text(.01, -.035, 'Historical public MMASH · 18 subjects · 19,254 awake minutes per scenario · High unchanged and not plotted.', fontsize=9, color=GRAY)
save(fig, 'awake-candidates.svg', 'Awake cost of rejected duration candidates',
     'MMASH own-day Mild: 635,1104,1092 minutes; population Mild: 2216,2673,2673; population Moderate: 0,67.5,67.5. Other Moderate zero. These are outputs, not ground-truth errors.')

fig, ax = plt.subplots(figsize=(9, 4.8))
x = list(range(4)); w = .36
before = [28.5764, 32.0046, 35.2738, 31.3357]
after = [20.165, 23.251, 26.084, 21.717]
ax.bar([i-w/2 for i in x], before, w, color=GRAY, label='B2 control')
ax.bar([i+w/2 for i in x], after, w, color=GREEN, label='Selected Night floor 6')
ax.set_xticks(x, ['N1', 'N2', 'N3', 'REM']); ax.set_ylim(0, 42)
ax.set_ylabel('Within-stage asleep ticks ≥Mild (%)'); ax.legend(frameon=False)
ax.set_title('Residual night Mild spans all four sleep stages', pad=14)
fig.text(.01, -.035, 'Historical public BIDSleep rolling · Stage-conditional percentages: do not sum or average without exposure weights.', fontsize=9, color=GRAY)
save(fig, 'sleep-stages.svg', 'Stage-conditional public sleep rates',
     'B2 N1/N2/N3/REM 28.5764/32.0046/35.2738/31.3357%; floor6 20.165/23.251/26.084/21.717%. Not stage shares of all alarms.')

fig, ax = plt.subplots(figsize=(9, 4.5))
minutes = list(range(121)); strain = [100 * math.pow(.5, t/30) for t in minutes]
ax.plot(minutes, strain, color=BLUE, linewidth=2.5)
ax.axhline(75, color=ORANGE, linestyle='--', label='Moderate exit: below 75')
ax.axhline(15, color=GREEN, linestyle=':', label='Mild exit: below 15')
ax.set(xlim=(0,120), ylim=(0,110), xlabel='Minutes in the isolated recovery branch', ylabel='Strain units', title='Synthetic recovery helper: 30-minute half-life')
ax.legend(frameon=False)
fig.text(.01, -.035, 'Synthetic formula illustration, initial strain 100 · No readings, sleep, trends or smoothing simulated.', fontsize=9, color=GRAY)
save(fig, 'recovery-policy.svg', 'Synthetic strain decay helper',
     'Pure helper curve 100*0.5^(minutes/30). Not a recorded participant trace or full engine replay.')

fig, ax = plt.subplots(figsize=(9, 4.5))
for hours, color in [(4, BLUE), (10, GREEN), (6, PURPLE)]:
    ts = [i/100 for i in range(hours*100+1)]
    ys = [6 if t <= .75*hours else max(0, 6*(hours-t)/(.25*hours)) for t in ts]
    ax.plot(ts, ys, label=f'{hours}-hour window', color=color, linewidth=2.5)
ax.set(xlim=(0,10.5), ylim=(-.2,7), xlabel='Hours since explicit stimulant event', ylabel='Allowance (bpm)', title='Synthetic allowance policy: plateau then linear taper')
ax.legend(frameon=False)
fig.text(.01, -.035, 'Policy only, not pharmacokinetics · Overlaps use max, not sum · Raw High-HR eligibility is unchanged.', fontsize=9, color=GRAY)
save(fig, 'allowance-policy.svg', 'Synthetic medication allowance policy',
     '6 bpm through 75% of 4/10/6-hour windows, then linear taper to zero. Not measured dose-response data.')
print('Rendered 5 documentation figures from public aggregate constants and synthetic formulas')
