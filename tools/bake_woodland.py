"""Place tree clusters in 10 m WorldCover cells, clearing roadbeds and buildings.

Run after fetch_zan_cover.py and enrich_zan_buildings.py. Species, size,
and individual positions are art direction, not a survey of individual trees.
"""
import json
from pathlib import Path

import numpy as np
import shapely as geo
from scipy.ndimage import gaussian_filter

TILE = Path(__file__).resolve().parents[1] / "data/tiles/zan_0_0"


def read(name):
    return json.loads((TILE / name).read_text(encoding="utf-8"))


def main():
    rng = np.random.default_rng(340223)
    cover = np.fromfile(TILE / "cover.bin", "u1").reshape(220, 220)
    roads = read("roads.json")["roads"]
    blocked = [geo.LineString(np.array(r["points"])[:, ::2]).buffer(r["width"]/2 + 2.9)
               for r in roads]
    blocked.extend(geo.Polygon(b["polygon"]).buffer(3.8) for b in read("buildings.json")["buildings"])
    blocked.extend(geo.Point(lm["x"], lm["z"]).buffer(13) for lm in read("landmarks.json")["landmarks"])
    blocked.append(geo.Point(0, 0).buffer(32))
    tree = geo.STRtree(blocked)
    z, x = np.indices(cover.shape)
    # Low-frequency variation gives stands a common habit while allowing gaps.
    stands = gaussian_filter(rng.normal(size=cover.shape), 3.0)
    density = np.where(cover == 10, 0.62, np.where(cover == 20, 0.14, 0.0))
    keep = rng.random(cover.shape) < density
    pos = np.stack([x[keep], z[keep]], axis=1) * 10 - 1095 + rng.uniform(-4, 4, (keep.sum(), 2))
    clear = np.ones(len(pos), dtype=bool)
    clear[tree.query(geo.points(pos), predicate="intersects")[0]] = False
    pines = (stands[keep] > -0.045) & (cover[keep] == 10)
    scale = rng.uniform(0.73, 1.28, len(pos))
    height = np.where(pines, 10.5, 6.3) * scale
    width = np.where(pines, 8.8, 6.8) * scale * rng.uniform(0.86, 1.22, len(pos))
    yaw = rng.uniform(0, np.pi, len(pos))
    out = np.column_stack([pos, height, width, yaw, pines])[clear]
    rng.shuffle(out)
    out.astype("<f4").tofile(TILE / "woodland.bin")
    print(f"{len(out)} trees, {sum(pines[clear])} pine forms, others broadleaf")


if __name__ == "__main__":
    main()
