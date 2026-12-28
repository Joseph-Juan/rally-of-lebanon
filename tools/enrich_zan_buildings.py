"""After build_zan_tile.py, run python tools/enrich_zan_buildings.py (numpy, shapely 2).

Keep the tile's OSM footprints and replace the random village fill with
Microsoft Global ML Building Footprints (CDLA Permissive 2.0). The polygons
are satellite estimates. Roof style, wall color and fallback height are art.
https://github.com/microsoft/GlobalMLBuildingFootprints
"""
import gzip
import json
import random
from collections import Counter
from pathlib import Path
from urllib.request import urlretrieve

import numpy as np
from shapely import LineString, Point, Polygon, STRtree, box
from shapely.affinity import rotate, translate
from shapely.geometry.polygon import orient

from build_zan_tile import GRID_RES, latlon_to_xz, sample_heightmap

ROOT = Path(__file__).resolve().parents[1]
TILE = ROOT / "data/tiles/zan_0_0"
CACHE = ROOT / "tools/raw_cache/lebanon-122112210.gz"
# Pinned Lebanon entry in global-buildings/dataset-links.csv, February 2026.
URL = (
    "https://minedbuildings.z5.web.core.windows.net/global-buildings/2026-02-03/"
    "global-buildings.geojsonl/RegionName=Lebanon/quadkey=122112210/"
    "part-00150-4feead82-d499-422b-94cb-c036c212127a.c000.csv.gz"
)


def read(name):
    return json.loads((TILE / name).read_text(encoding="utf-8"))


def exclusion_zones():
    zones = []
    for road in read("roads.json")["roads"]:
        path = LineString([(x, z) for x, _, z in road["points"]])
        # Asphalt, 1.65 m shoulder, 0.65 m skirt and rounding clearance.
        zones.append(path.buffer(road["width"] / 2 + 2.4))
    for item in read("landmarks.json")["landmarks"]:
        x, z = item["x"], item["z"]
        if item["type"] == "church":
            shape = box(-6, -9, 9, 10)
        elif item["type"] == "heritage_house":
            shape = box(-7, -6, 7, 7)
        else:
            zones.append(Point(x, z).buffer(6 if item["type"] == "ancient_oak" else 3))
            continue
        zones.append(translate(rotate(shape, -item["yaw"], use_radians=True), x, z))
    return STRtree(zones)


def candidates(meta):
    if not CACHE.exists():
        CACHE.parent.mkdir(exist_ok=True)
        partial = CACHE.with_suffix(".part")
        urlretrieve(URL, partial)
        partial.replace(CACHE)
    limit = meta["size_m"] / 2 - 20
    with gzip.open(CACHE) as stream:
        for row, line in enumerate(stream, start=1):
            feature = json.loads(line)
            ring = feature["geometry"]["coordinates"][0]
            coords = []
            for lon, lat in ring:
                x, z = latlon_to_xz(lat, lon, meta["center_lat"], meta["center_lon"])
                if max(abs(x), abs(z)) > limit:
                    break
                coords.append((round(x, 2), round(z, 2)))
            else:
                poly = Polygon(coords)
                if poly.is_valid and poly.area >= 25:
                    yield row, orient(poly, sign=-1), feature["properties"]


def make_building(row, poly, props, terrain):
    rng = random.Random(row)
    vertices = list(poly.exterior.coords)[:-1]
    ground = min(sample_heightmap(terrain, x, z) for x, z in vertices)
    height = props.get("height", -1)
    if not 3 <= height <= 30:
        height = rng.uniform(4.5, 9.6)
    return {
        "id": -row,  # Negative source line number distinguishes these from OSM ways.
        "source": "microsoft_ml",
        "ground_y": round(ground - 0.35, 3),
        "height": round(height, 2),
        "roof_type": "terracotta_hip" if rng.random() < 0.62 else "flat_stone",
        "stone_shade": rng.randrange(4),
        "polygon": vertices,
    }


def main():
    meta = read("tile_meta.json")
    terrain = np.fromfile(TILE / "heightmap.bin", "<f4").reshape(GRID_RES, GRID_RES)
    data = read("buildings.json")
    buildings = [b for b in data["buildings"] if b["source"] == "osm"]
    blocked = exclusion_zones()
    occupied = []
    for building in buildings:
        poly = Polygon(building["polygon"])
        # A couple of original ways extend onto the widened road shoulders.
        for index in blocked.query(poly, predicate="intersects"):
            poly = poly.difference(blocked.geometries[index].buffer(0.1)).simplify(0.04)
            if not isinstance(poly, Polygon) or poly.is_empty:
                raise ValueError(f"Review OSM way {building['id']} at road edge")
            building["polygon"] = [[round(x, 2), round(z, 2)] for x, z in poly.exterior.coords[:-1]]
            poly = Polygon(building["polygon"])
        occupied.append(poly)
    counts = Counter()
    for row, poly, props in sorted(candidates(meta), key=lambda item: -item[1].area):
        if blocked.query(poly, predicate="intersects").size:
            counts["roads or landmarks"] += 1
            continue
        if any(poly.distance(other) < 0.8 for other in occupied):
            counts["duplicates or adjacent"] += 1
            continue
        buildings.append(make_building(row, poly, props, terrain))
        occupied.append(poly)
        counts["added"] += 1
    print(counts)
    if not counts["added"]:
        raise ValueError("No new footprints found")
    data["buildings"] = buildings
    foliage = read("foliage.json")
    houses = STRtree(occupied)
    for species, distance in {"oak": 3.2, "olive": 2.8, "cypress": 1.5, "bush": 1.2}.items():
        trees = foliage[species]
        foliage[species] = [
            tree for tree in trees
            if not houses.query(Point(tree[0], tree[2]), predicate="dwithin",
                                distance=distance * tree[3]).size
        ]
        print(species, "removed", len(trees) - len(foliage[species]))
    for name, content in [("buildings.json", data), ("foliage.json", foliage)]:
        (TILE / name).write_text(json.dumps(content), encoding="utf-8")


if __name__ == "__main__":
    main()
