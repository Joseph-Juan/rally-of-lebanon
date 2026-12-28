"""Bake a level test site. Requires Shapely 2.1+, run from any directory."""
import json
import math
from pathlib import Path

import shapely as geo

# Cubic control points in local metres, X east, Z south. Start facing north.
points = [(0, 195)]


def bend(a, b, c):
    p = points[-1]
    count = math.ceil((math.dist(p, a) + math.dist(a, b) + math.dist(b, c)) / 3)
    for i in range(1, count + 1):
        t = i / count
        u = 1 - t
        points.append(tuple(u**3*p[j] + 3*u*u*t*a[j] + 3*u*t*t*b[j] + t**3*c[j] for j in (0, 1)))


bend((0, 50), (0, -100), (0, -245))
bend((0, -372), (194, -372), (194, -245))
bend((194, -172), (122, -173), (122, -98))
bend((122, -18), (267, -48), (267, 43))
bend((267, 123), (100, 73), (100, 161))
bend((100, 177), (139, 196), (139, 251))
bend((139, 350), (0, 350), (0, 251))
bend((0, 235), (0, 210), (0, 195))
route = geo.LineString(points)
assert route.is_simple
# Two links let the player enter and leave the constant-radius pad.
access = geo.LineString([(0, 130), (-160, 130), (-160, -135), (0, -135)])
pad = geo.Point(-160, 0).buffer(90, quad_segs=72)
apron = geo.union_all([route.buffer(8.5), access.buffer(9), pad])
assert apron.is_valid
faces = geo.get_parts(geo.constrained_delaunay_triangles(apron))
assert abs(sum(geo.area(faces)) - apron.area) < 0.01


def xy(coords):
    return [[round(x, 3), round(z, 3)] for x, z in coords]


data = {
    "route": xy(points),
    "length": round(route.length, 2),
    "access": xy(access.coords),
    "edges": [xy(r.coords) for r in [apron.exterior, *apron.interiors]],
    "triangles": [p for f in faces for p in xy(f.exterior.coords)[:3]],
}
target = Path(__file__).resolve().parents[1] / "data/test_airfield.json"
target.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")
print(target, len(faces), data["length"])
