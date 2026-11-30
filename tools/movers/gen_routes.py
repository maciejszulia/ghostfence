#!/usr/bin/env python3
"""Offline generator of mover routes for Brutal Morrowind (module M0).

Reads Morrowind.esm (read only): LAND heights, the travel-service NPCs (DODT
destinations), their exterior references and the Vivec canton statics. Builds
one route per undirected travel edge by A* on the terrain height grid, then
writes a plain Lua data file that movers/core.lua loads.

Usage, from the repository root:
    python3 -I tools/movers/gen_routes.py ESM [OUT_LUA]

Every tuning number marked PLACEHOLDER is a playtest hypothesis (design spec 4.2).
"""
import heapq
import math
import re
import struct
import sys
from array import array
from collections import deque
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ALIFE_DATA = ROOT / 'files/data-brutal/scripts/brutal_morrowind/alife/sim/data.lua'
OUT_LUA = ROOT / 'files/data-brutal/scripts/brutal_morrowind/movers/routes.lua'

CELL = 8192
VERTS = 64                 # LAND vertices per cell side, without the shared border
VSTEP = CELL // VERTS      # 128 units between LAND vertices
DEFAULT_HEIGHT = -2048.0   # cell without LAND (components/esm3/loadland.hpp:77)
NODE_SNAP = 2 * CELL       # a stop maps to an A-Life node at most this far away
DEST_SNAP = 4096           # a DODT destination maps to the nearest service NPC within this
RDP_EPS = 256              # PLACEHOLDER simplification tolerance
MAX_SNAP_STEPS = 64        # endpoint search radius in grid steps

# kind -> water route?, height limits tried in order, grid step, caravan limits.
# Water: passable where height < limit (sea level 0, limit = hull draft). A water route
# keeps the first limit that gives a path and stores it as `draft`: -150 = longboat,
# -60 and -20 = rowboat (Molag Mar lies on a lake behind a shallow channel).
# Land: passable where height >= limit (strider wading depth). Caravans try dry land
# first, then wade up to 128 units (statics such as bridges are not in LAND); their
# waypoints stay on dry land wherever the path allows it.
KINDS = {
    'sea': dict(water=True, limits=(-150, -60), step=256),  # PLACEHOLDER drafts
    'river': dict(water=True, limits=(-20,), step=128),  # PLACEHOLDER; the Odai breaks at -30
    'gondola': dict(water=True, limits=(-150,), step=128),
    'strider': dict(water=False, limits=(-200,), step=256),  # PLACEHOLDER wading depth
    'caravan': dict(water=False, limits=(0, -128), step=256,
                    max_slope=0.9, max_seg=6000),  # PLACEHOLDER slope; AiTravel limit is 7168
}
ORDER = ('sea', 'river', 'gondola', 'strider', 'caravan')

# Travel NPCs by class; the NPC ids add the services whose NPC has another class.
SERVICE_CLASSES = {'Shipmaster': 'sea', 'Caravaner': 'strider', 'Gondolier': 'gondola'}
SERVICE_NPCS = {'rindral dralor': 'sea',     # Molag Mar shipmaster, class Rogue
                'blatta hateria': 'sea',     # Ebonheart -> Holamayan, class Pauper
                'vevrana aryon': 'sea'}      # Holamayan -> Ebonheart, class Monk
STOP_IDS = {'vevrana aryon': 'holamayan'}    # stop outside every A-Life node and named cell
RIVERS = [('balmora', 'hla_oad')]            # Odai river, endpoints = A-Life nodes

# Statics that LAND does not show: Vivec stands in open water. Each reference of a model
# with this prefix blocks a rectangle of these half-sizes (units, before its quarter-turn
# rotation). Half-sizes come from the underwater waterspouts on the canton walls (3428 and
# 2910 units from the canton centre) and from the 4 temple and palace quarters, 2 x 1344
# units apart; they are not mesh bounds. The canals between cantons are about 570 units wide.
OBSTACLES = (('x\\ex_vivec_c_0', 3428, 2910),
             ('x\\ex_vivec_hfq_0', 1344, 1344), ('x\\ex_vivec_pq_0', 1344, 1344))

CLEARANCE_W = 3.0   # water cost x (1 + w / steps to the shore): keep to mid-channel
SLOPE_W = 10.0      # land cost x (1 + w * slope^2)
WADE_W = 2.0        # land extra cost per unit below sea level
HEURISTIC_W = 1.3   # weighted A*: faster, path at most 30 % above the optimum


def records(data):
    i = 0
    while i < len(data):
        tag = data[i:i + 4]
        size = struct.unpack_from('<I', data, i + 4)[0]
        body = data[i + 16:i + 16 + size]
        i += 16 + size
        subs, j = [], 0
        while j < len(body):
            n = body[j:j + 4]
            s = struct.unpack_from('<I', body, j + 4)[0]
            subs.append((n, body[j + 8:j + 8 + s]))
            j += 8 + s
        yield tag, subs


def zstr(b):
    return b.split(b'\0')[0].decode('latin1')


def decode_vhgt(v):
    """VHGT delta grid -> 65 x 65 heights, row-major from the south-west corner
    (components/esm3/loadland.cpp:322-337)."""
    row = struct.unpack_from('<f', v)[0]
    d = struct.unpack_from('<4225b', v, 4)
    out = [0.0] * 4225
    for y in range(65):
        row += d[y * 65]
        col = row
        out[y * 65] = col * 8
        for x in range(1, 65):
            col += d[y * 65 + x]
            out[y * 65 + x] = col * 8
    return out


def read_esm(path):
    """Returns heights {(gx, gy): [4225]}, npcs {id: (class, [(x, y, z)])},
    refs [(id, cell name, x, y, z, rz)] of exterior cells, models {static id: model}."""
    heights, npcs, refs, models = {}, {}, [], {}
    for tag, subs in records(Path(path).read_bytes()):
        if tag == b'LAND':
            d = dict(subs)
            if b'VHGT' in d:
                heights[struct.unpack('<ii', d[b'INTV'][:8])] = decode_vhgt(d[b'VHGT'])
        elif tag == b'STAT':
            d = dict(subs)
            models[zstr(d[b'NAME']).lower()] = zstr(d.get(b'MODL', b'')).lower()
        elif tag == b'NPC_':
            d = dict(subs)
            dests = [struct.unpack('<3f', b[:12]) for n, b in subs if n == b'DODT']
            if dests:
                npcs[zstr(d[b'NAME']).lower()] = (zstr(d.get(b'CNAM', b'')), dests)
        elif tag == b'CELL':
            name, interior, cur = None, False, None
            for n, b in subs:
                if n == b'NAME' and name is None:
                    name = zstr(b)
                elif n == b'DATA' and cur is None:
                    interior = bool(struct.unpack('<I', b[:4])[0] & 1)
                elif n == b'FRMR':
                    cur = {}
                elif n == b'NAME' and cur is not None:
                    cur['id'] = zstr(b).lower()
                elif n == b'DATA' and cur is not None and not interior:
                    x, y, z, _, _, rz = struct.unpack('<6f', b[:24])
                    refs.append((cur.get('id'), name, x, y, z, rz))
    return heights, npcs, refs, models


def read_alife_nodes(path=ALIFE_DATA):
    nodes = {}
    for line in Path(path).read_text().splitlines():
        m = re.search(r"\{ id = '(\w+)'.*\bx = (-?\d+), y = (-?\d+)", line)
        if m:
            nodes[m[1]] = (float(m[2]), float(m[3]))
    return nodes


def slug(name):
    return re.sub(r'[^a-z0-9]+', '_', name.lower()).strip('_')


def travel_edges(npcs, refs, nodes):
    """Returns {kind: {(a, b): ((xa, ya), (xb, yb))}}, a < b: one entry per undirected
    travel edge, with the positions of the two service NPCs."""
    services = {}
    for rid, (cls, dests) in sorted(npcs.items()):
        kind = SERVICE_NPCS.get(rid) or SERVICE_CLASSES.get(cls)
        if not kind:
            continue
        where = [r for r in refs if r[0] == rid]
        if len(where) != 1:
            raise SystemExit(f'travel NPC {rid}: {len(where)} exterior references, expected 1')
        _, cell, x, y, _, _ = where[0]
        if kind == 'gondola':
            stop = slug(cell)
        elif rid in STOP_IDS:
            stop = STOP_IDS[rid]
        else:
            stop, d = min(((n, math.dist((x, y), p)) for n, p in nodes.items()), key=lambda e: e[1])
            if d > NODE_SNAP:
                raise SystemExit(f'travel NPC {rid}: nearest A-Life node {stop} is {d:.0f} units away')
        services[rid] = (kind, stop, (x, y), dests)
    edges = {k: {} for k in KINDS}
    for rid, (kind, stop, pos, dests) in sorted(services.items()):
        for dx, dy, _ in dests:
            cands = [(math.dist((dx, dy), s[2]), o) for o, s in services.items() if s[0] == kind]
            d, other = min(cands)
            if d > DEST_SNAP:
                raise SystemExit(f'{rid}: destination ({dx:.0f}, {dy:.0f}) has no service NPC')
            ostop, opos = services[other][1], services[other][2]
            if ostop == stop:
                raise SystemExit(f'{rid}: destination {ostop} is its own stop')
            key, val = ((stop, ostop), (pos, opos)) if stop < ostop else ((ostop, stop), (opos, pos))
            edges[kind].setdefault(key, val)
    return edges


class Grid:
    """Terrain heights at every `step` units over a window of the world, plus obstacles."""

    def __init__(self, heights, step, x0, y0, x1, y1):
        self.step = step
        self.x0, self.y0 = x0 // step * step, y0 // step * step
        self.w = (x1 - self.x0) // step + 1
        self.h = (y1 - self.y0) // step + 1
        z = array('f', bytes(4 * self.w * self.h))
        for j in range(self.h):
            gy = (self.y0 + j * step) // VSTEP
            for i in range(self.w):
                gx = (self.x0 + i * step) // VSTEP
                c = heights.get((gx // VERTS, gy // VERTS))
                z[j * self.w + i] = DEFAULT_HEIGHT if c is None else c[(gy % VERTS) * 65 + gx % VERTS]
        self.z = z

    def vertex(self, x, y):
        i = round((x - self.x0) / self.step)
        j = round((y - self.y0) / self.step)
        return j * self.w + i if 0 <= i < self.w and 0 <= j < self.h else None

    def xy(self, v):
        return self.x0 + (v % self.w) * self.step, self.y0 + (v // self.w) * self.step

    def blocked(self, boxes):
        """bytearray: 1 where a vertex lies inside one of the (x0, y0, x1, y1) boxes."""
        out = bytearray(self.w * self.h)
        for bx0, by0, bx1, by1 in boxes:
            i0 = max(0, math.ceil((bx0 - self.x0) / self.step))
            i1 = min(self.w - 1, math.floor((bx1 - self.x0) / self.step))
            if i1 < i0:   # box outside the window: a negative slice end would cut the array
                continue
            for j in range(max(0, math.ceil((by0 - self.y0) / self.step)),
                           min(self.h - 1, math.floor((by1 - self.y0) / self.step)) + 1):
                out[j * self.w + i0:j * self.w + i1 + 1] = b'\1' * (i1 - i0 + 1)
        return out


def obstacle_boxes(refs, models):
    boxes = []
    for rid, _, x, y, _, rz in refs:
        model = models.get(rid, '')
        for prefix, hx, hy in OBSTACLES:
            if model.startswith(prefix):
                quarter = rz / (math.pi / 2)
                if abs(quarter - round(quarter)) > 0.01:
                    raise SystemExit(f'obstacle {rid} at ({x:.0f}, {y:.0f}) is not axis-aligned')
                if round(quarter) % 2:
                    hx, hy = hy, hx
                boxes.append((x - hx, y - hy, x + hx, y + hy))
    return boxes


def passable(grid, spec, lim, blocked):
    if spec['water']:
        return bytearray(1 if z < lim and not b else 0 for z, b in zip(grid.z, blocked))
    return bytearray(1 if z >= lim and not b else 0 for z, b in zip(grid.z, blocked))


NEIGHBOURS = ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1))


def clearance(grid, ok, cap=8):
    """Grid steps (8-connected) from every passable vertex to the nearest blocked one."""
    w, h = grid.w, grid.h
    dist = bytearray(cap if o else 0 for o in ok)
    q = deque(v for v in range(w * h) if not ok[v])
    while q:
        v = q.popleft()
        i, j, d = v % w, v // w, dist[v] + 1
        if d >= cap:
            continue
        for di, dj in NEIGHBOURS:
            ii, jj = i + di, j + dj
            if 0 <= ii < w and 0 <= jj < h and dist[jj * w + ii] > d:
                dist[jj * w + ii] = d
                q.append(jj * w + ii)
    return dist


def snap(grid, ok, x, y):
    """Nearest passable vertex to (x, y), searched in rings up to MAX_SNAP_STEPS."""
    v = grid.vertex(x, y)
    if v is None:
        raise SystemExit(f'point ({x:.0f}, {y:.0f}) is outside the grid')
    ci, cj = v % grid.w, v // grid.w
    for r in range(MAX_SNAP_STEPS + 1):
        best = None
        for j in range(cj - r, cj + r + 1):
            for i in range(ci - r, ci + r + 1):
                if max(abs(i - ci), abs(j - cj)) != r or not (0 <= i < grid.w and 0 <= j < grid.h):
                    continue
                u = j * grid.w + i
                if ok[u]:
                    d = math.dist(grid.xy(u), (x, y))
                    if best is None or d < best[0]:
                        best = (d, u)
        if best:
            return best[1]
    raise SystemExit(f'no passable vertex within {MAX_SNAP_STEPS} steps of ({x:.0f}, {y:.0f})')


def astar(grid, ok, start, goal, step_cost):
    """8-connected A* without corner cutting; step_cost(u, v, length) -> cost >= length or None."""
    w, h, s = grid.w, grid.h, grid.step
    gx, gy = goal % w, goal // w

    def heur(v):
        dx, dy = abs(v % w - gx), abs(v // w - gy)
        return HEURISTIC_W * s * (max(dx, dy) + (math.sqrt(2) - 1) * min(dx, dy))

    g = {start: 0.0}
    came = {}
    heap = [(heur(start), start)]
    closed = set()
    while heap:
        _, u = heapq.heappop(heap)
        if u == goal:
            path = [u]
            while u in came:
                u = came[u]
                path.append(u)
            return path[::-1]
        if u in closed:
            continue
        closed.add(u)
        i, j = u % w, u // w
        for di, dj in NEIGHBOURS:
            ii, jj = i + di, j + dj
            if not (0 <= ii < w and 0 <= jj < h):
                continue
            v = jj * w + ii
            if not ok[v] or v in closed:
                continue
            if di and dj and not (ok[j * w + ii] and ok[jj * w + i]):
                continue
            c = step_cost(u, v, s * (1.4142135623730951 if di and dj else 1.0))
            if c is None:
                continue
            nv = g[u] + c
            if nv < g.get(v, math.inf):
                g[v] = nv
                came[v] = u
                heapq.heappush(heap, (nv + heur(v), v))
    return None


def segment_ok(grid, ok, a, b):
    """Every sample every step / 4 along a-b lies on a passable vertex."""
    n = max(1, math.ceil(math.dist(a, b) / (grid.step / 4)))
    for k in range(n + 1):
        t = k / n
        v = grid.vertex(a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1]))
        if v is None or not ok[v]:
            return False
    return True


def simplify(pts, eps, seg_ok):
    """Ramer-Douglas-Peucker that also splits every segment seg_ok rejects."""
    keep = {0, len(pts) - 1}
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        if b - a < 2:
            continue
        (ax, ay), (bx, by) = pts[a], pts[b]
        L = math.dist(pts[a], pts[b]) or 1e-9
        far, k = -1.0, a + 1
        for m in range(a + 1, b):
            d = abs((bx - ax) * (ay - pts[m][1]) - (ax - pts[m][0]) * (by - ay)) / L
            if d > far:
                far, k = d, m
        if far > eps or not seg_ok(pts[a], pts[b]):
            keep.add(k)
            stack += [(a, k), (k, b)]
    return [pts[i] for i in sorted(keep)]


def waypoints(pts, max_seg, dry, seg_ok):
    """Indices of greedy waypoints on a dense path: from each waypoint, the farthest later
    vertex within max_seg that is joined by a passable segment, dry vertices (and the last
    one) first; a wet vertex only where no dry one is reachable."""
    out, cur = [0], 0
    while cur < len(pts) - 1:
        best = {True: None, False: cur + 1}   # neighbouring path vertices are always joined
        for k in range(cur + 1, len(pts)):
            if math.dist(pts[cur], pts[k]) > max_seg:
                break
            if seg_ok(pts[cur], pts[k]):
                best[dry(k) or k == len(pts) - 1] = k
        cur = best[True] if best[True] is not None else best[False]
        out.append(cur)
    return out


def step_cost_fn(grid, spec, ok):
    if spec['water']:
        clear = clearance(grid, ok)
        return lambda u, v, L: L * (1 + CLEARANCE_W / clear[v])
    z, max_slope = grid.z, spec.get('max_slope')

    def cost(u, v, L):
        slope = abs(z[v] - z[u]) / L
        if max_slope is not None and slope > max_slope:
            return None
        return L * (1 + SLOPE_W * slope * slope) + (WADE_W * L if z[v] < 0 else 0)
    return cost


def build_route(kind, a, b, pa, pb, grid, ok, cost):
    """Route dict, or None when A* finds no path."""
    spec = KINDS[kind]
    path = astar(grid, ok, snap(grid, ok, *pa), snap(grid, ok, *pb), cost)
    if path is None:
        return None
    pts = [grid.xy(v) for v in path]
    seg_ok = lambda p, q: segment_ok(grid, ok, p, q)
    if 'max_seg' in spec:
        pts = [pts[k] for k in waypoints(pts, spec['max_seg'], lambda k: grid.z[path[k]] >= 0, seg_ok)]
    else:
        pts = simplify(pts, RDP_EPS, seg_ok)
    out = []
    for x, y in pts:
        z = 0 if spec['water'] else grid.z[grid.vertex(x, y)]
        out.append((round(x), round(y), round(z)))
    return {'id': f'{kind}_{a}_{b}', 'kind': kind, 'from': a, 'to': b, 'points': out}


def check_route(route, grid, ok):
    """Raises ValueError when a point or a segment leaves the passable area or a
    segment is longer than the kind allows."""
    spec, pts = KINDS[route['kind']], [p[:2] for p in route['points']]
    for a, b in zip(pts, pts[1:]):
        if not segment_ok(grid, ok, a, b):
            raise ValueError(f"{route['id']}: segment {a} -> {b} leaves the passable area")
        if math.dist(a, b) > spec.get('max_seg', math.inf) + 1:
            raise ValueError(f"{route['id']}: segment {a} -> {b} longer than {spec['max_seg']}")


def kind_grid(kind, lim, heights, refs, models, cache, ends):
    """Water and land grids of step 256 cover the whole map; step-128 grids cover the
    bounding box of the route ends plus 3 cells."""
    spec = KINDS[kind]
    if spec['step'] == 256:
        xs = [k[0] for k in heights]
        ys = [k[1] for k in heights]
        win = ((min(xs) - 4) * CELL, (min(ys) - 4) * CELL, (max(xs) + 5) * CELL, (max(ys) + 5) * CELL)
    else:
        xs = [p[0] for p in ends]
        ys = [p[1] for p in ends]
        win = (int(min(xs)) - 3 * CELL, int(min(ys)) - 3 * CELL, int(max(xs)) + 3 * CELL, int(max(ys)) + 3 * CELL)
    if (spec['step'], win) not in cache:
        grid = Grid(heights, spec['step'], *win)
        cache[spec['step'], win] = (grid, grid.blocked(obstacle_boxes(refs, models)))
    if (kind, lim, win) not in cache:
        grid, blocked = cache[spec['step'], win]
        ok = passable(grid, spec, lim, blocked)
        cache[kind, lim, win] = (grid, ok, step_cost_fn(grid, spec, ok))
    return cache[kind, lim, win]


def generate(esm):
    heights, npcs, refs, models = read_esm(esm)
    nodes = read_alife_nodes()
    edges = travel_edges(npcs, refs, nodes)
    edges['caravan'] = dict(edges['strider'])
    edges['river'] = {tuple(sorted(e)): (nodes[min(e)], nodes[max(e)]) for e in RIVERS}
    routes, cache = [], {}
    for kind in ORDER:
        if KINDS[kind]['step'] == 128:   # one window per kind: all its ends
            ends = [p for pair in edges[kind].values() for p in pair]
        else:
            ends = None
        for (a, b), (pa, pb) in sorted(edges[kind].items()):
            for lim in KINDS[kind]['limits']:
                grid, ok, cost = kind_grid(kind, lim, heights, refs, models, cache, ends)
                route = build_route(kind, a, b, pa, pb, grid, ok, cost)
                if route:
                    break
            if route is None:
                raise SystemExit(f'{kind} {a} -> {b}: no path')
            check_route(route, grid, ok)
            if KINDS[kind]['water']:
                route['draft'] = lim
            routes.append(route)
            print(f"{route['id']}: {len(route['points'])} points, limit {lim}", file=sys.stderr)
    return routes


def to_lua(routes):
    lines = ['-- Generated by tools/movers/gen_routes.py from Morrowind.esm. Do not edit by hand.',
             '-- One route per undirected travel edge: {id, kind, from, to, points = {{x, y, z}, ...}}.',
             '-- Water routes have z = 0 (sea level) and `draft`: every point and segment lies on',
             '-- terrain lower than draft. Land routes have the terrain height.',
             'return {']
    for r in routes:
        pts = ', '.join('{%d, %d, %d}' % p for p in r['points'])
        draft = f", draft = {r['draft']}" if 'draft' in r else ''
        lines.append(f"    {{ id = '{r['id']}', kind = '{r['kind']}', from = '{r['from']}', "
                     f"to = '{r['to']}'{draft}, points = {{ {pts} }} }},")
    lines.append('}')
    return '\n'.join(lines) + '\n'


def main(argv):
    if len(argv) not in (2, 3):
        raise SystemExit(__doc__)
    out = Path(argv[2]) if len(argv) == 3 else OUT_LUA
    routes = generate(argv[1])
    out.write_text(to_lua(routes))
    counts = {k: sum(r['kind'] == k for r in routes) for k in ORDER}
    print(f'{out}: {len(routes)} routes {counts}')


if __name__ == '__main__':
    main(sys.argv)
