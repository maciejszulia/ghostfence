# Charts for docs/fork. Every value is computed from the engine formulas or read from Morrowind.esm.
# usage: python3 esm_extract.py <Morrowind.esm> <work>/out/morrowind.json
#        python3 charts.py <work> docs/fork/img [files/data-brutal/scripts/brutal_morrowind/alife/sim/data.lua]   (needs numpy and matplotlib)
import json, sys
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Patch

S, IMG = sys.argv[1], sys.argv[2]
plt.rcParams.update({'font.family': 'DejaVu Sans', 'font.size': 10, 'axes.spines.top': False, 'axes.spines.right': False})
f32 = np.float32

def swing(weight, mult, attack):
    # Mirror of BrutalStamina::ordinarySwingFraction (brutalstamina.hpp:65-87, branch feat/attack-fatigue-scaling).
    base = np.clip(f32(.012) + f32(.0006) * np.maximum(f32(0), f32(weight)), f32(.015), f32(.04))
    return np.minimum(f32(.045), base * f32(mult) * f32({'chop': 1.15, 'slash': 1.0, 'thrust': .85}[attack]))

# Self-check against the worked examples in the #17 change description.
assert abs(swing(3, 1, 'slash') - .015) < 1e-6 and abs(swing(3, 1, 'thrust') - .01275) < 1e-6
assert abs(swing(20, 1.75, 'slash') - .042) < 1e-6 and abs(swing(20, 1.75, 'thrust') - .0357) < 1e-6
assert swing(20, 1.75, 'chop') == f32(.045) and swing(60, 1.75, 'thrust') == f32(.045)

data = json.load(open(f'{S}/out/morrowind.json'))
W = np.linspace(0, 100, 1001)
colors = {'chop': '#c0392b', 'slash': '#2c3e50', 'thrust': '#2874a6'}
fig, ax = plt.subplots(figsize=(9, 5.2), dpi=110)
for a in ('chop', 'slash', 'thrust'):
    ax.plot(W, 100 * swing(W, 1.75, a), color=colors[a], lw=2.2, label=f'full charge, {a}')
    ax.plot(W, 100 * swing(W, 1.0, a), color=colors[a], lw=1.4, ls='--', label=f'quick stroke 1-4, {a}')
ax.axhline(4.5, color='#7f7f7f', lw=1, ls=':'); ax.text(100, 4.56, '4.5% cap', ha='right', va='bottom', color='#555')
ax.axhline(5.0, color='#b9770e', lw=1, ls=':'); ax.text(100, 5.06, 'cheapest guard contact 5%', ha='right', va='bottom', color='#b9770e')
for wid in ('iron dagger', 'iron longsword', 'steel claymore', 'ebony longsword', 'daedric claymore'):
    w = data['weapons'][wid]
    ax.axvline(w['weight'], color='#d5d8dc', lw=0.8, zorder=0)
    ax.text(w['weight'] + 0.6, 0.35, f"{w['name']} ({w['weight']:g})", rotation=90, fontsize=8, color='#566573', va='bottom')
cut = {a: next(x for x in W if swing(x, 1.75, a) >= f32(.045)) for a in ('chop', 'slash', 'thrust')}
ax.set_title(f"A full-charge swing hits the 4.5% cap from weight about {cut['chop']:.0f} (chop), "
             f"{cut['slash']:.0f} (slash) or {cut['thrust']:.0f} (thrust);\nabove that, weight and attack type stop changing its cost",
             loc='left', fontsize=11)
ax.set_xlabel('Weapon weight W (Morrowind weight units, from Morrowind.esm)')
ax.set_ylabel('Fatigue cost, % of base maximum fatigue')
ax.set_xlim(0, 100); ax.set_ylim(0, 5.6)
ax.legend(ncol=2, fontsize=8, frameon=False, loc='center right', bbox_to_anchor=(1.0, 0.42))
fig.tight_layout(); fig.savefig(f'{IMG}/fatigue-cost-by-weight.png'); print('cut', cut)

# Corpse throw: CorpseThrow::throwSpeed and sGibSpeed (corpsethrow.hpp:13-40, branch feat/throwable-corpses, work in progress).
st = np.linspace(0, 120, 241)
v = 300 + 6 * np.clip(st, 0, 100)
fig, ax = plt.subplots(figsize=(8, 4.4), dpi=110)
ax.plot(st, v, color='#2c3e50', lw=2.2, label='launch speed = 300 + 6 * clamp(Strength, 0, 100)')
ax.axhline(600, color='#c0392b', lw=1.2, ls='--', label='break-apart threshold, impact speed >= 600 units/s')
ax.fill_between(st, 600, v, where=v >= 600, color='#c0392b', alpha=.12)
ax.axvline(50, color='#7f7f7f', lw=.8, ls=':')
fall = float(np.sqrt(2 * 627 * 150))  # testcorpsethrow.cpp:47-48: 150-unit fall under ~627 units/s^2
ax.axhline(fall, color='#27ae60', lw=1.2, ls='-.', label=f'landing after a fall from carrying height (150 units): {fall:.0f} units/s')
assert 300 + 6 * 50 == 600 and fall < 600
ax.set_title('Only Strength 50+ throws can break a body apart on a head-on wall hit;\na body dropped from carrying height lands well below the threshold (not playtested)', loc='left', fontsize=11)
ax.set_xlabel('Modified Strength of the thrower'); ax.set_ylabel('Speed, game units per second')
ax.set_xlim(0, 120); ax.set_ylim(0, 1000); ax.legend(frameon=False, fontsize=8, loc='lower right')
fig.tight_layout(); fig.savefig(f'{IMG}/corpse-throw-speed.png')

# Map of Vvardenfell exterior cells by region (Morrowind.esm), planned emission zone = Red Mountain Region,
# and the A-Life nodes (smart terrains) of the simulation core: files/data-brutal/scripts/brutal_morrowind/alife/sim/data.lua
# (optional 3rd argument).
import re
nodes = []
if len(sys.argv) > 3:
    for line in open(sys.argv[3]):
        m = re.search(r"\{ id = '([^']+)', cell = \"([^\"]*)\".*type = '([^']+)', owner = '([^']+)', cap = \d+, protected = (true|false), x = (-?\d+), y = (-?\d+)", line)
        if m:
            nodes.append({'id': m[1], 'cell': m[2], 'type': m[3], 'owner': m[4], 'protected': m[5] == 'true',
                          'gx': int(m[6]) / 8192, 'gy': int(m[7]) / 8192})
cells = [c for c in data['cells'] if c['region']]
regs = sorted({c['region'] for c in cells})
pal = ['#aed6f1', '#c39bd3', '#76d7c4', '#a9dfbf', '#f7dc6f', '#f0b27a', '#e6b0aa', '#d5dbdb', '#d7ccc8']
cmap = {r: pal[i % len(pal)] for i, r in enumerate(regs)}
cmap['Red Mountain Region'] = '#922b21'
fig, ax = plt.subplots(figsize=(8, 9.6), dpi=100)
for c in cells:
    ax.add_patch(plt.Rectangle((c['gx'], c['gy']), 1, 1, color=cmap[c['region']], lw=0))
red_cells = {(c['gx'], c['gy']) for c in cells if c['region'] == 'Red Mountain Region'}
marker = {'town': 's', 'fort': 'D', 'camp': '^', 'stronghold': 'o', 'plantation': 'P', 'wild': 'x', 'blight': '*'}
for t, m in marker.items():
    sel = [n for n in nodes if n['type'] == t]
    for prot in (True, False):
        pts = [n for n in sel if n['protected'] == prot]
        if not pts:
            continue
        ax.scatter([n['gx'] for n in pts], [n['gy'] for n in pts], marker=m, s=60 if t == 'blight' else 30,
                   facecolors=('black' if prot or m in 'x+' else 'white'), edgecolors=(None if m in 'x+' else 'black'), linewidths=1, zorder=3,
                   label=f"{t} node" + (' (protected)' if prot else '') if t != 'wild' or prot is False else None)
for n in nodes:
    if n['type'] in ('town', 'fort', 'blight') and n['id'] in ('balmora', 'seyda_neen', 'vivec', 'ghostgate', 'ald_ruhn',
                                                             'sadrith_mora', 'dagoth_ur', 'maar_gan', 'gnisis', 'molag_mar'):
        ax.text(n['gx'] + .6, n['gy'], n['cell'].split(',')[0], fontsize=8, va='center')
gx = [c['gx'] for c in cells]; gy = [c['gy'] for c in cells]
ax.set_xlim(min(gx) - 1, max(gx) + 2); ax.set_ylim(min(gy) - 1, max(gy) + 2); ax.set_aspect('equal')
ax.set_xlabel('Exterior cell grid X (1 cell = 8192 units)'); ax.set_ylabel('Exterior cell grid Y')
inside = [n for n in nodes if (int(np.floor(n['gx'])), int(np.floor(n['gy']))) in red_cells]
if nodes:
    title = (f'Only {len(inside)} of {len(nodes)} A-Life nodes lie in the emission zone (dark red, '
             f'{len(red_cells)} cells);\nGhostgate stays outside it (cells from Morrowind.esm, nodes from alife/sim/data.lua)')
else:
    title = (f'The planned emission and blight zone is the Red Mountain Region:\n{len(red_cells)} of {len(cells)} '
             'region cells of Vvardenfell (planned; cells from Morrowind.esm)')
ax.set_title(title, loc='left', fontsize=10.5)
handles = [Patch(color=cmap[r], label=data['regions'].get(r, r) + (' (emission zone)' if r == 'Red Mountain Region' else ''))
           for r in regs]
h2, l2 = ax.get_legend_handles_labels()
ax.legend(handles=handles + h2, fontsize=7, frameon=False, loc='upper left', bbox_to_anchor=(0, -0.08), ncol=3)
fig.savefig(f'{IMG}/vvardenfell-regions.png', bbox_inches='tight')
print('nodes', len(nodes), 'inside', [n['id'] for n in inside])
