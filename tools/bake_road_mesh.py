"""Bake one seamless driving surface from the Zan road centerlines.

Requires numpy, scipy, shapely >= 2.1 (GEOS constrained Delaunay).
The game consumes only the indexed triangles, not the GIS dependencies.
"""
import json
import struct
from pathlib import Path

import numpy as np
import shapely as geo
from scipy.ndimage import gaussian_filter1d
from scipy.spatial import cKDTree

TILE = Path(__file__).resolve().parents[1] / "data/tiles/zan_0_0"


def triangles(region):
    faces = geo.get_parts(geo.constrained_delaunay_triangles(region))
    xy = geo.get_coordinates(faces).reshape(-1, 4, 2)[:, :3].copy()
    # Godot uses clockwise faces when viewed from above.
    negative = np.cross(xy[:, 1] - xy[:, 0], xy[:, 2] - xy[:, 0]) < 0
    xy[negative] = xy[negative, ::-1]
    assert abs(geo.area(faces).sum() - region.area) < 0.001
    return xy


def smooth_grades(roads, guardrails):
    # SS1 samples are ~5 m apart. Soften isolated elevation steps over one
    # sample, preserving the launch and finish and limiting shifts near props.
    for road in roads:
        if not road["is_ss1"]:
            continue
        points = np.asarray(road["points"])
        heights = points[:, 1]
        rise = (gaussian_filter1d(heights, 1.0) - heights).clip(-0.18, 0.18)
        rise[:2] = rise[-2:] = 0
        heights += rise
        road["points"] = points

        # Carry the same correction to the offset rail posts before clipping.
        tree = cKDTree(points[:, ::2])
        for rail in guardrails:
            _, indices = tree.query(np.asarray(rail)[:, ::2])
            for post, delta in zip(rail, rise[indices]):
                post[1] += float(delta)


    # Some short OSM connectors were independently seated at very different
    # heights. Distribute those steps over the approaches, keeping SS1 fixed.
    pts = np.concatenate([r["points"] for r in roads])
    mobility = np.repeat([0.0 if r["is_ss1"] else 1.0 for r in roads],
                         [len(r["points"]) for r in roads])
    pos = pts[:, ::2]
    a, b = cKDTree(pos).query_pairs(11, output_type="ndarray").T
    limit = np.linalg.norm(pos[a] - pos[b], axis=1) * 0.245
    for _ in range(180):
        diff = pts[a, 1] - pts[b, 1]
        correction = diff - np.clip(diff, -limit, limit)
        move = np.zeros(len(pos))
        np.add.at(move, a, -correction)
        np.add.at(move, b, correction)
        pts[:, 1] += mobility * move * 0.13
    i = 0
    for r in roads:
        n = len(r["points"])
        r["points"] = pts[i:i+n].copy()
        i += n


def grade(roads, xz):
    # Blend local tangent planes instead of stacking independent ribbons.
    # A plane follows its road longitudinally and stays level across the lane.
    centers, slopes, weights = [], [], []
    for road in roads:
        p = np.asarray(road["points"])[:, [0, 2, 1]]
        p[:, 2] += 0.20 if road["is_ss1"] else 0.16
        tangent = np.gradient(p, axis=0)
        if road["is_ss1"]:
            # Soften heading steps that twist the deck across tight bends.
            tangent[:, :2] = gaussian_filter1d(tangent[:, :2], 1.0, axis=0)
        norm = np.linalg.norm(tangent[:, :2], axis=1).clip(0.01)
        centers.extend(p)
        slopes.extend(tangent[:, :2] / norm[:, None] *
                      (tangent[:, 2] / norm).clip(-0.28, 0.28)[:, None])
        weights.extend([6.0 if road["is_ss1"] else 1.0] * len(p))
    p = np.asarray(centers)
    dist, idx = cKDTree(p[:, :2]).query(xz, k=18)
    offset = xz[:, None, :] - p[idx, :2]
    values = p[idx, 2] + (np.asarray(slopes)[idx] * offset).sum(axis=2)
    w = np.exp(-0.5 * (dist / 3.3) ** 2) * np.asarray(weights)[idx]
    return (values * w).sum(axis=1) / w.sum(axis=1)


def terrain(xz, adjust=None):
    meta = json.loads((TILE / "tile_meta.json").read_text())
    n = meta["grid_res"]
    heights = ground
    coords = ((xz + meta["size_m"] / 2) / meta["cell_size_m"]).clip(0, n - 1.001)
    x, z = coords.astype(int).T
    u, v = (coords - coords.astype(int)).T
    if adjust is not None:
        for ix, iz in [(x, z), (x+1, z), (x, z+1), (x+1, z+1)]:
            np.maximum.at(adjust[0], (iz, ix), adjust[1])
    return (heights[z, x] * (1 - np.maximum(u, v)) + heights[z+1, x+1] * np.minimum(u, v)
            + heights[z, x+1] * (u-v).clip(0) + heights[z+1, x] * (v-u).clip(0))


def paint(tris, heights, strips):
    # Cut paint at every asphalt triangle and use its plane, including at crests.
    polys = geo.polygons(tris)
    patches = geo.get_parts(strips)
    part, face = geo.STRtree(polys).query(patches, predicate="intersects")
    pieces, owner = geo.get_parts(geo.intersection(patches[part], polys[face]), return_index=True)
    keep = geo.area(pieces) > 1e-7
    clipped, owner2 = geo.get_parts(geo.constrained_delaunay_triangles(pieces[keep]), return_index=True)
    ids = face[owner[keep][owner2]]
    shape = geo.get_coordinates(clipped).reshape(-1, 4, 2)[:, 2::-1]
    sides = tris[ids, 1:] - tris[ids, :1]
    rise = heights[ids, 1:] - heights[ids, :1]
    gradient = np.linalg.solve(sides, rise[..., None])
    y = heights[ids, :1] + ((shape - tris[ids, :1]) @ gradient)[:, :, 0]
    return xyz(shape, y + 0.012)


def xyz(xz, y):
    return np.stack([xz[..., 0], y, xz[..., 1]], axis=-1)


def write_surface(f, mesh):
    vertices, indices = np.unique(mesh.reshape(-1, 3).astype("<f4"), axis=0, return_inverse=True)
    indices = indices.reshape(-1, 3)
    a, b, c = vertices[indices].transpose(1, 0, 2)
    area = np.cross(c - a, b - a)[:, 1]
    indices = indices[abs(area) > 1e-7]
    indices[area[abs(area) > 1e-7] < 0] = indices[area[abs(area) > 1e-7] < 0, ::-1]
    f.write(struct.pack("<II", len(vertices), indices.size))
    f.write(vertices.tobytes())
    f.write(indices.astype("<i4").tobytes())


def main():
    global ground
    ground = np.fromfile(TILE / "heightmap.bin", "<f4").reshape(331, 331)
    original = ground.copy()
    data = json.loads((TILE / "roads.json").read_text(encoding="utf-8"))
    roads = data["roads"]
    smooth_grades(roads, data["ss1"]["guardrails"])
    lines = [geo.LineString(np.array(r["points"])[:, ::2]) for r in roads]
    sheets = [l.buffer(r["width"] * 0.5, quad_segs=5) for l, r in zip(lines, roads)]
    # Round sharp inside corners so the intersection has an actual turning apron.
    union = geo.union_all(sheets)
    asphalt = union.buffer(1.3, quad_segs=4).buffer(-1.3, quad_segs=4).simplify(0.065)
    asphalt = asphalt.segmentize(3.6)
    verge = asphalt.buffer(1.25, quad_segs=3).simplify(0.10).segmentize(3.6)
    bank = verge.buffer(1.35, quad_segs=3).simplify(0.12).segmentize(3.6)
    layers = [asphalt, verge - asphalt, bank - verge]
    surfaces = []
    for i, region in enumerate(layers):
        tri = triangles(region)
        xz, idx = np.unique(tri.reshape(-1, 2), axis=0, return_inverse=True)
        y = grade(roads, xz)
        if i == 0:
            deck = tri
            deck_y = y[idx].reshape(-1, 3)
            # Check a barycentric lattice across the deck, not just its centerline.
            cut = np.zeros_like(ground)
            for a in range(9):
                for b in range(9-a):
                    weights = np.array([a, b, 8-a-b]) / 8
                    check = weights @ tri
                    deficit = terrain(check) + 0.12 - (deck_y * weights).sum(axis=1)
                    hit = deficit > 0
                    terrain(check[hit], (cut, deficit[hit]))
            ground -= cut
            print("Adjusted terrain vertices:", np.count_nonzero(cut), "max cut:", cut.max())
        else:
            outer = geo.dwithin([verge, bank][i-1].boundary,
                               geo.points(xz), 0.001)
            if i == 1:
                y[outer] -= 0.11
            else:
                y -= 0.11
                y[outer] = terrain(xz[outer]) - 0.12
        surfaces.append(xyz(tri, y[idx].reshape(-1, 3)))
    # Only paint major roads. Edge stripes follow the union boundary, so they
    # turn into junctions rather than crossing the mouth of a side street.
    major = [line for r, line in zip(roads, lines) if r["highway"] == "secondary"]
    extent = geo.union_all([line.buffer(3.65) for line in major])
    edges = (asphalt.buffer(-0.22) - asphalt.buffer(-0.33)) & extent
    dashes = []
    for line in major:
        for start in np.arange(0, line.length - 2.8, 6.5):
            ends = line.interpolate(start), line.interpolate(start + 2.8)
            dashes.append(geo.LineString(ends).buffer(0.06, cap_style="flat"))
    surfaces += [paint(deck, deck_y, edges), paint(deck, deck_y, geo.MultiPolygon(dashes))]
    # Keep guardrail openings free of both posts and collision boxes.
    side = geo.union_all([a for a, r in zip(sheets, roads) if not r["is_ss1"]]).buffer(0.75)
    runs = []
    for rail in data["ss1"]["guardrails"]:
        run = [rail[0]]
        for a, b in zip(rail, rail[1:]):
            if side.intersects(geo.LineString([a[::2], b[::2]])):
                if len(run) > 1:
                    runs.append(run)
                run = []
            run.append(b)
        if len(run) > 1:
            runs.append(run)
    with (TILE / "road_mesh.bin").open("wb") as f:
        for mesh in surfaces:
            write_surface(f, mesh)
        changed = np.flatnonzero(original != ground)
        extra = {"guardrails": runs, "cut": [[int(i), float(ground.flat[i])] for i in changed]}
        f.write(json.dumps(extra, separators=(",", ":")).encode())
    print("Overlapping pavement removed (m²):", round(sum(p.area for p in sheets) - union.area))
    print("Triangles by layer:", [len(s) for s in surfaces], "guardrail runs:", len(runs))


if __name__ == "__main__":
    main()
