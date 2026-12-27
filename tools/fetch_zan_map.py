#!/usr/bin/env python3
"""
Fetch real-world OpenStreetMap and AWS Terrarium DEM elevation data for a
Lebanon map tile. Defaults to Zan (Zane), Batroun (34.2239721 N, 35.7556438 E).

Usage:
    python3 tools/fetch_zan_map.py
    python3 tools/fetch_zan_map.py --tile zan_0_0 --lat 34.2239721 --lon 35.7556438
"""

import argparse
import json
import math
import os
import sys
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image

USER_AGENT = "RallyOfLebanonDev/0.1 (godot4-gis-pipeline)"
DEFAULT_TILE = "zan_0_0"
DEFAULT_LAT = 34.2239721
DEFAULT_LON = 35.7556438
# ~2.4 km x 2.4 km fetch bounding box centered on Zan
DEFAULT_WEST = 35.743
DEFAULT_SOUTH = 34.213
DEFAULT_EAST = 35.769
DEFAULT_NORTH = 34.235
DEM_ZOOM = 13


def deg2tile(lat_deg: float, lon_deg: float, zoom: int) -> tuple[int, int]:
    lat_rad = math.radians(lat_deg)
    n = 1 << zoom
    xtile = int((lon_deg + 180.0) / 360.0 * n)
    ytile = int((1.0 - math.asinh(math.tan(lat_rad)) / math.pi) / 2.0 * n)
    return xtile, ytile


def tile2lon(x: float, zoom: int) -> float:
    return x / (1 << zoom) * 360.0 - 180.0


def tile2lat(y: float, zoom: int) -> float:
    n = math.pi - 2.0 * math.pi * y / (1 << zoom)
    return math.degrees(math.atan(0.5 * (math.exp(n) - math.exp(-n))))


def download_file(url: str, dest: Path, force: bool = False) -> Path:
    dest.parent.mkdir(parents=True, exist_ok=True)
    if dest.exists() and not force and dest.stat().st_size > 0:
        print(f"  [cache] {dest.name} ({dest.stat().st_size:,} bytes)")
        return dest
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    print(f"  [fetch] {url}")
    with urllib.request.urlopen(req, timeout=30) as resp:
        data = resp.read()
    dest.write_bytes(data)
    print(f"  [saved] {dest.name} ({len(data):,} bytes)")
    return dest


def decode_terrarium_png(path: Path) -> np.ndarray:
    img = Image.open(path).convert("RGB")
    arr = np.asarray(img, dtype=np.float32)
    # Terrarium encoding: (R * 256 + G + B / 256) - 32768
    return (arr[:, :, 0] * 256.0 + arr[:, :, 1] + arr[:, :, 2] / 256.0) - 32768.0


def sample_dem_elevation(dem_meta: dict, dem_grid: np.ndarray, lat: float, lon: float) -> float:
    z = dem_meta["zoom"]
    n = 1 << z
    fx = (lon + 180.0) / 360.0 * n - dem_meta["x_min"]
    lat_rad = math.radians(lat)
    fy = (1.0 - math.asinh(math.tan(lat_rad)) / math.pi) / 2.0 * n - dem_meta["y_min"]
    px = np.clip(fx * 256.0 - 0.5, 0.0, dem_grid.shape[1] - 1.001)
    py = np.clip(fy * 256.0 - 0.5, 0.0, dem_grid.shape[0] - 1.001)
    x0, y0 = int(px), int(py)
    tx, ty = px - x0, py - y0
    v00 = dem_grid[y0, x0]
    v10 = dem_grid[y0, x0 + 1]
    v01 = dem_grid[y0 + 1, x0]
    v11 = dem_grid[y0 + 1, x0 + 1]
    return float((v00 * (1 - tx) + v10 * tx) * (1 - ty) + (v01 * (1 - tx) + v11 * tx) * ty)


def main() -> int:
    parser = argparse.ArgumentParser(description="Fetch OSM + AWS Terrarium DEM for a Rally of Lebanon tile.")
    parser.add_argument("--tile", default=DEFAULT_TILE)
    parser.add_argument("--lat", type=float, default=DEFAULT_LAT)
    parser.add_argument("--lon", type=float, default=DEFAULT_LON)
    parser.add_argument("--west", type=float, default=DEFAULT_WEST)
    parser.add_argument("--south", type=float, default=DEFAULT_SOUTH)
    parser.add_argument("--east", type=float, default=DEFAULT_EAST)
    parser.add_argument("--north", type=float, default=DEFAULT_NORTH)
    parser.add_argument("--zoom", type=int, default=DEM_ZOOM)
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    cache_dir = repo_root / "tools" / "raw_cache" / args.tile
    cache_dir.mkdir(parents=True, exist_ok=True)

    print(f"=== Fetching real GIS data for tile '{args.tile}' ===")
    print(f"Center: {args.lat:.7f} N, {args.lon:.7f} E")
    print(f"BBox:   W={args.west}, S={args.south}, E={args.east}, N={args.north}")

    # 1. OpenStreetMap API v0.6 JSON
    osm_url = (
        f"https://api.openstreetmap.org/api/0.6/map.json"
        f"?bbox={args.west},{args.south},{args.east},{args.north}"
    )
    osm_path = cache_dir / "osm_raw.json"
    download_file(osm_url, osm_path, force=args.force)

    with osm_path.open("r", encoding="utf-8") as f:
        osm_data = json.load(f)
    elems = osm_data.get("elements", [])
    n_highways = sum(1 for e in elems if e.get("type") == "way" and "highway" in e.get("tags", {}))
    n_buildings = sum(1 for e in elems if e.get("type") == "way" and "building" in e.get("tags", {}))
    print(f"OSM summary: {len(elems)} elements, {n_highways} highway ways, {n_buildings} buildings")
    if n_highways < 5:
        print("ERROR: Too few highway ways returned by OSM.", file=sys.stderr)
        return 1

    # 2. AWS Terrarium DEM tiles
    x_min, y_min = deg2tile(args.north, args.west, args.zoom)
    x_max, y_max = deg2tile(args.south, args.east, args.zoom)
    cols = x_max - x_min + 1
    rows = y_max - y_min + 1
    print(f"DEM zoom {args.zoom}: tiles x=[{x_min}..{x_max}] y=[{y_min}..{y_max}] ({cols}x{rows} tiles)")

    mosaic = np.zeros((rows * 256, cols * 256), dtype=np.float32)
    for r, ty in enumerate(range(y_min, y_max + 1)):
        for c, tx in enumerate(range(x_min, x_max + 1)):
            tile_url = f"https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{args.zoom}/{tx}/{ty}.png"
            tile_path = cache_dir / f"terrarium_{args.zoom}_{tx}_{ty}.png"
            download_file(tile_url, tile_path, force=args.force)
            mosaic[r * 256 : (r + 1) * 256, c * 256 : (c + 1) * 256] = decode_terrarium_png(tile_path)

    dem_meta = {
        "tile_id": args.tile,
        "center_lat": args.lat,
        "center_lon": args.lon,
        "west": args.west,
        "south": args.south,
        "east": args.east,
        "north": args.north,
        "zoom": args.zoom,
        "x_min": x_min,
        "y_min": y_min,
        "x_max": x_max,
        "y_max": y_max,
        "width_px": int(mosaic.shape[1]),
        "height_px": int(mosaic.shape[0]),
        "lon_min": tile2lon(x_min, args.zoom),
        "lon_max": tile2lon(x_max + 1, args.zoom),
        "lat_max": tile2lat(y_min, args.zoom),
        "lat_min": tile2lat(y_max + 1, args.zoom),
    }

    center_elev = sample_dem_elevation(dem_meta, mosaic, args.lat, args.lon)
    print(f"DEM elevation stats: min={mosaic.min():.1f}m, max={mosaic.max():.1f}m, center={center_elev:.1f}m")
    if not (300.0 <= center_elev <= 900.0):
        print(f"ERROR: Unexpected center elevation {center_elev:.1f}m for Zan!", file=sys.stderr)
        return 1
    if not np.isfinite(mosaic).all():
        print("ERROR: Non-finite values detected in DEM mosaic!", file=sys.stderr)
        return 1

    np.save(cache_dir / "dem_mosaic.npy", mosaic)
    with (cache_dir / "dem_meta.json").open("w", encoding="utf-8") as f:
        json.dump(dem_meta, f, indent=2)

    print(f"Saved DEM mosaic + metadata to {cache_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
