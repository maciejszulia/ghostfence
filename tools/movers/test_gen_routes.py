#!/usr/bin/env python3
"""Tests for gen_routes.py. Run from the repository root:
    python3 -I tools/movers/test_gen_routes.py
The data test reads Morrowind.esm from $MORROWIND_ESM or the default path below and is
skipped when the file is missing."""
import math
import os
import re
import struct
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gen_routes as G  # noqa: E402

ESM = Path(os.environ.get('MORROWIND_ESM', Path.home() / 'Games/morrowind/Data Files/Morrowind.esm'))


def flat_cell(height):
    return [float(height)] * 4225


def parse_routes_lua(text):
    routes = []
    for line in text.splitlines():
        m = re.match(r"\s*\{ id = '(\w+)', kind = '(\w+)', from = '(\w+)', to = '(\w+)'"
                     r"(?:, draft = (-?\d+))?, points = \{ (.*) \} \},$", line)
        if m:
            pts = [tuple(int(v) for v in p) for p in re.findall(r'\{(-?\d+), (-?\d+), (-?\d+)\}', m[6])]
            r = {'id': m[1], 'kind': m[2], 'from': m[3], 'to': m[4], 'points': pts}
            if m[5] is not None:
                r['draft'] = int(m[5])
            routes.append(r)
    return routes


class Unit(unittest.TestCase):
    def test_decode_vhgt(self):
        deltas = [0] * 4225
        deltas[0] = 2      # first row start: offset 1 + 2 = 3
        deltas[1] = -1     # next vertex in row 0: 3 - 1 = 2
        deltas[65] = 4     # row 1 start: 3 + 4 = 7
        v = struct.pack('<f', 1.0) + struct.pack('<4225b', *deltas) + b'\0\0\0'
        h = G.decode_vhgt(v)
        self.assertEqual((h[0], h[1], h[2], h[65], h[66]), (24, 16, 16, 56, 56))

    def test_astar_avoids_wall_and_simplify_keeps_segments_passable(self):
        # Water everywhere (-500) except a land wall at x = 2048 with a gap at y >= 6144.
        cell = flat_cell(-500)
        for y in range(48):
            cell[y * 65 + 16] = 100
        grid = G.Grid({(0, 0): cell}, 128, 0, 0, 8064, 8064)
        ok = G.passable(grid, {'water': True}, -150, bytearray(grid.w * grid.h))
        cost = G.step_cost_fn(grid, {'water': True}, ok)
        path = G.astar(grid, ok, grid.vertex(512, 512), grid.vertex(4096, 512), cost)
        self.assertIsNotNone(path)
        self.assertTrue(all(ok[v] for v in path))
        self.assertGreater(max(grid.xy(v)[1] for v in path), 6000)   # went round through the gap
        pts = G.simplify([grid.xy(v) for v in path], 256, lambda p, q: G.segment_ok(grid, ok, p, q))
        self.assertLess(len(pts), len(path))
        for a, b in zip(pts, pts[1:]):
            self.assertTrue(G.segment_ok(grid, ok, a, b))

    def test_no_path_returns_none(self):
        cell = flat_cell(-500)
        for y in range(65):
            cell[y * 65 + 16] = 100
        grid = G.Grid({(0, 0): cell}, 128, 0, 0, 8064, 8064)
        ok = G.passable(grid, {'water': True}, -150, bytearray(grid.w * grid.h))
        self.assertIsNone(G.astar(grid, ok, grid.vertex(512, 512), grid.vertex(4096, 512),
                                  G.step_cost_fn(grid, {'water': True}, ok)))

    def test_waypoints_respect_max_segment_and_prefer_dry(self):
        pts = [(i * 256.0, 0.0) for i in range(100)]
        wet = set(range(20, 26))
        idx = G.waypoints(pts, 6000, lambda k: k not in wet, lambda p, q: True)
        self.assertEqual(idx[0], 0)
        self.assertEqual(idx[-1], 99)
        for a, b in zip(idx, idx[1:]):
            self.assertLessEqual(math.dist(pts[a], pts[b]), 6000)
        self.assertFalse(wet & set(idx))

    def test_obstacle_quarter_turn_swaps_half_sizes(self):
        models = {'canton': 'x\\ex_vivec_c_04.nif'}
        (box,) = G.obstacle_boxes([('canton', '', 0.0, 0.0, 0.0, math.pi / 2)], models)
        self.assertEqual(box, (-2910, -3428, 2910, 3428))
        with self.assertRaises(SystemExit):
            G.obstacle_boxes([('canton', '', 0.0, 0.0, 0.0, 0.3)], models)

    def test_blocked_keeps_size_for_boxes_outside_the_window(self):
        grid = G.Grid({}, 256, 0, 0, 8192, 8192)
        out = grid.blocked([(-9000, 0, -5000, 4000), (9000, 0, 12000, 4000), (1000, 1000, 1300, 1300)])
        self.assertEqual(len(out), grid.w * grid.h)
        self.assertEqual(sum(out), 4)   # x, y in {1024, 1280}

    def test_lua_round_trip(self):
        r = {'id': 'sea_a_b', 'kind': 'sea', 'from': 'a', 'to': 'b', 'draft': -150,
             'points': [(1, -2, 0), (300, 400, 0)]}
        self.assertEqual(parse_routes_lua(G.to_lua([r])), [r])


@unittest.skipUnless(ESM.is_file(), f'{ESM} not found')
class Data(unittest.TestCase):
    """The committed routes.lua matches Morrowind.esm (spec module M0 criteria)."""

    @classmethod
    def setUpClass(cls):
        cls.heights, npcs, cls.refs, cls.models = G.read_esm(ESM)
        cls.edges = G.travel_edges(npcs, cls.refs, G.read_alife_nodes())
        cls.routes = parse_routes_lua(G.OUT_LUA.read_text())

    def test_travel_edges(self):
        self.assertEqual({k: len(v) for k, v in self.edges.items() if v},
                         {'sea': 22, 'gondola': 8, 'strider': 16})
        self.assertEqual(len({r['id'] for r in self.routes}), len(self.routes))
        by_kind = {}
        for r in self.routes:
            by_kind.setdefault(r['kind'], set()).add((r['from'], r['to']))
        self.assertEqual(by_kind['sea'], set(self.edges['sea']))
        self.assertEqual(by_kind['gondola'], set(self.edges['gondola']))
        self.assertEqual(by_kind['strider'], set(self.edges['strider']))
        self.assertEqual(by_kind['caravan'], set(self.edges['strider']))
        self.assertEqual(by_kind['river'], set(G.RIVERS))

    def test_routes_stay_passable(self):
        boxes = G.obstacle_boxes(self.refs, self.models)
        for r in self.routes:
            spec = G.KINDS[r['kind']]
            lim = r.get('draft', spec['limits'][-1])
            self.assertIn(lim, spec['limits'])
            xs = [p[0] for p in r['points']]
            ys = [p[1] for p in r['points']]
            win = (min(xs) - 2 * G.CELL, min(ys) - 2 * G.CELL, max(xs) + 2 * G.CELL, max(ys) + 2 * G.CELL)
            grid = G.Grid(self.heights, spec['step'], *win)
            ok = G.passable(grid, spec, lim, grid.blocked(boxes))
            G.check_route(r, grid, ok)   # every segment sample on passable terrain, caravan <= 6000
            if spec['water']:
                for x, y, z in r['points']:
                    self.assertEqual(z, 0)
                    self.assertLess(grid.z[grid.vertex(x, y)], lim, r['id'])


if __name__ == '__main__':
    unittest.main()
