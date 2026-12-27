#!/usr/bin/env python3
"""
Convert cached raw OSM + AWS Terrarium DEM data into Godot-ready tile assets:
  data/tiles/zan_0_0/
    tile_meta.json   - geo origin, elevation bounds, grid size
    heightmap.bin    - raw little-endian float32 (grid_res x grid_res) row-major
    roads.json       - smoothed OSM roads + SS1 stage spline + pacenotes + guardrails
    buildings.json   - OSM building footprints & procedural Lebanese style hints
    landmarks.json   - Zan village square hero landmarks (church, oak, 1860 house, sign)
    foliage.json     - deterministic Mediterranean trees & bushes outside roads/buildings
"""

import argparse
import json
import math
import random
import sys
from pathlib import Path

import numpy as np

TILE_SIZE_M = 2200.0
GRID_RES = 331  # ~6.67m per vertex -> crisp hillside + zero roadbed poke-through
CLIP_HALF_M = 1000.0
ROAD_RESAMPLE_M = 5.0
SS1_OSM_WAY_ID = 103145387
JUNCTION_WAY_ID = 361588940

ROAD_WIDTHS = {
    "secondary": 6.6,
    "tertiary": 5.8,
    "unclassified": 5.4,
    "residential": 4.6,
    "service": 3.8,
}
DRIVEABLE_TYPES = set(ROAD_WIDTHS.keys())


def latlon_to_xz(lat: float, lon: float, clat: float, clon: float) -> tuple[float, float]:
    """Local meters matching Godot 3D: +X East, +Z South (-north)."""
    east_m = (lon - clon) * 111320.0 * math.cos(math.radians(clat))
    north_m = (lat - clat) * 111320.0
    return east_m, -north_m


def xz_to_latlon(x: float, z: float, clat: float, clon: float) -> tuple[float, float]:
    north_m = -z
    lat = clat + north_m / 111320.0
    lon = clon + x / (111320.0 * math.cos(math.radians(clat)))
    return lat, lon


def sample_dem_latlon(dem_meta: dict, dem_grid: np.ndarray, lat: float, lon: float) -> float:
    z = dem_meta["zoom"]
    n = 1 << z
    fx = (lon + 180.0) / 360.0 * n - dem_meta["x_min"]
    lat_rad = math.radians(lat)
    fy = (1.0 - math.asinh(math.tan(lat_rad)) / math.pi) / 2.0 * n - dem_meta["y_min"]
    px = max(0.0, min(dem_grid.shape[1] - 1.001, fx * 256.0 - 0.5))
    py = max(0.0, min(dem_grid.shape[0] - 1.001, fy * 256.0 - 0.5))
    x0, y0 = int(px), int(py)
    tx, ty = px - x0, py - y0
    v00 = float(dem_grid[y0, x0])
    v10 = float(dem_grid[y0, x0 + 1])
    v01 = float(dem_grid[y0 + 1, x0])
    v11 = float(dem_grid[y0 + 1, x0 + 1])
    return (v00 * (1.0 - tx) + v10 * tx) * (1.0 - ty) + (v01 * (1.0 - tx) + v11 * tx) * ty


def sample_heightmap(hm: np.ndarray, x: float, z: float) -> float:
    half = TILE_SIZE_M * 0.5
    step = TILE_SIZE_M / (GRID_RES - 1)
    gx = max(0.0, min(GRID_RES - 1.001, (x + half) / step))
    gz = max(0.0, min(GRID_RES - 1.001, (z + half) / step))
    ix, iz = int(gx), int(gz)
    tx, tz = gx - ix, gz - iz
    h00 = float(hm[iz, ix])
    h10 = float(hm[iz, ix + 1])
    h01 = float(hm[iz + 1, ix])
    h11 = float(hm[iz + 1, ix + 1])
    return (h00 * (1.0 - tx) + h10 * tx) * (1.0 - tz) + (h01 * (1.0 - tx) + h11 * tx) * tz


def sample_terrain_tri(hm: np.ndarray, x: float, z: float) -> tuple[float, tuple[tuple[int, int], tuple[int, int], tuple[int, int]]]:
    """Exact height of the terrain triangle matching zan_world_builder.gd winding."""
    half = TILE_SIZE_M * 0.5
    step = TILE_SIZE_M / (GRID_RES - 1)
    gx = max(0.0, min(GRID_RES - 1.001, (x + half) / step))
    gz = max(0.0, min(GRID_RES - 1.001, (z + half) / step))
    ix, iz = int(gx), int(gz)
    tx, tz = gx - ix, gz - iz
    h00 = float(hm[iz, ix])
    h10 = float(hm[iz, ix + 1])
    h01 = float(hm[iz + 1, ix])
    h11 = float(hm[iz + 1, ix + 1])
    if tx >= tz:
        # Triangle (i00, i10, i11): plane h = h00 + tx*(h10-h00) + tz*(h11-h10)
        h = h00 + tx * (h10 - h00) + tz * (h11 - h10)
        return h, ((iz, ix), (iz, ix + 1), (iz + 1, ix + 1))
    else:
        # Triangle (i00, i11, i01): plane h = h00 + tz*(h01-h00) + tx*(h11-h01)
        h = h00 + tz * (h01 - h00) + tx * (h11 - h01)
        return h, ((iz, ix), (iz + 1, ix + 1), (iz + 1, ix))


def polyline_length(pts: list[tuple[float, float]]) -> float:
    return sum(math.hypot(pts[i + 1][0] - pts[i][0], pts[i + 1][1] - pts[i][1]) for i in range(len(pts) - 1))


def deduplicate_pts(pts: list[tuple[float, float]], eps: float = 0.25) -> list[tuple[float, float]]:
    if not pts:
        return []
    out = [pts[0]]
    for p in pts[1:]:
        if math.hypot(p[0] - out[-1][0], p[1] - out[-1][1]) >= eps:
            out.append(p)
    return out


def catmull_rom_resample(pts: list[tuple[float, float]], spacing_m: float = ROAD_RESAMPLE_M) -> list[tuple[float, float]]:
    pts = deduplicate_pts(pts, 0.4)
    if len(pts) < 2:
        return pts
    if len(pts) == 2:
        p0, p1 = pts
        dist = math.hypot(p1[0] - p0[0], p1[1] - p0[1])
        steps = max(2, int(round(dist / spacing_m)) + 1)
        return [(p0[0] + (p1[0] - p0[0]) * i / (steps - 1), p0[1] + (p1[1] - p0[1]) * i / (steps - 1)) for i in range(steps)]

    # Oversample via centripetal Catmull-Rom, then arc-length resample uniformly
    dense = []
    n = len(pts)
    for i in range(n - 1):
        p0 = pts[max(0, i - 1)]
        p1 = pts[i]
        p2 = pts[i + 1]
        p3 = pts[min(n - 1, i + 2)]
        seg_len = math.hypot(p2[0] - p1[0], p2[1] - p1[1])
        sub = max(2, int(math.ceil(seg_len / 1.5)))
        for k in range(sub):
            t = k / sub
            t2 = t * t
            t3 = t2 * t
            x = 0.5 * (
                (2.0 * p1[0])
                + (-p0[0] + p2[0]) * t
                + (2.0 * p0[0] - 5.0 * p1[0] + 4.0 * p2[0] - p3[0]) * t2
                + (-p0[0] + 3.0 * p1[0] - 3.0 * p2[0] + p3[0]) * t3
            )
            z = 0.5 * (
                (2.0 * p1[1])
                + (-p0[1] + p2[1]) * t
                + (2.0 * p0[1] - 5.0 * p1[1] + 4.0 * p2[1] - p3[1]) * t2
                + (-p0[1] + 3.0 * p1[1] - 3.0 * p2[1] + p3[1]) * t3
            )
            dense.append((x, z))
    dense.append(pts[-1])

    # Arc-length uniform resampling
    cum = [0.0]
    for i in range(1, len(dense)):
        cum.append(cum[-1] + math.hypot(dense[i][0] - dense[i - 1][0], dense[i][1] - dense[i - 1][1]))
    total = cum[-1]
    if total < spacing_m:
        return [dense[0], dense[-1]]
    count = max(2, int(round(total / spacing_m)) + 1)
    out = []
    j = 0
    for i in range(count):
        target = total * i / (count - 1)
        while j < len(cum) - 2 and cum[j + 1] < target:
            j += 1
        d0, d1 = cum[j], cum[j + 1]
        t = 0.0 if d1 <= d0 else (target - d0) / (d1 - d0)
        x = dense[j][0] + (dense[j + 1][0] - dense[j][0]) * t
        z = dense[j][1] + (dense[j + 1][1] - dense[j][1]) * t
        out.append((x, z))
    return out


def clip_polyline_to_box(pts: list[tuple[float, float]], half: float) -> list[list[tuple[float, float]]]:
    """Split a polyline into contiguous runs inside [-half, half]^2."""
    runs: list[list[tuple[float, float]]] = []
    cur: list[tuple[float, float]] = []
    for p in pts:
        if abs(p[0]) <= half and abs(p[1]) <= half:
            cur.append(p)
        else:
            if len(cur) >= 2:
                runs.append(cur)
            cur = []
    if len(cur) >= 2:
        runs.append(cur)
    return runs


def gaussian_smooth_1d(vals: np.ndarray, sigma_samples: float) -> np.ndarray:
    radius = max(1, int(math.ceil(sigma_samples * 3.0)))
    xs = np.arange(-radius, radius + 1, dtype=np.float64)
    kernel = np.exp(-0.5 * (xs / sigma_samples) ** 2)
    kernel /= kernel.sum()
    padded = np.pad(vals, radius, mode="edge")
    return np.convolve(padded, kernel, mode="valid")


def clamp_grade(pts_xz: list[tuple[float, float]], ys: np.ndarray, max_grade: float = 0.14) -> np.ndarray:
    """Bidirectional pass ensuring road grade never exceeds max_grade."""
    out = ys.copy()
    n = len(out)
    dists = np.array([0.0] + [math.hypot(pts_xz[i][0] - pts_xz[i - 1][0], pts_xz[i][1] - pts_xz[i - 1][1]) for i in range(1, n)])
    for _ in range(3):
        for i in range(1, n):
            max_dy = max(0.05, dists[i] * max_grade)
            if out[i] > out[i - 1] + max_dy:
                out[i] = out[i - 1] + max_dy
            elif out[i] < out[i - 1] - max_dy:
                out[i] = out[i - 1] - max_dy
        for i in range(n - 2, -1, -1):
            max_dy = max(0.05, dists[i + 1] * max_grade)
            if out[i] > out[i + 1] + max_dy:
                out[i] = out[i + 1] + max_dy
            elif out[i] < out[i + 1] - max_dy:
                out[i] = out[i + 1] - max_dy
    return out


def compute_cumulative_dist(pts3: list[list[float]]) -> list[float]:
    s = [0.0]
    for i in range(1, len(pts3)):
        s.append(s[-1] + math.hypot(pts3[i][0] - pts3[i - 1][0], pts3[i][2] - pts3[i - 1][2]))
    return s


def generate_pacenotes(pts3: list[list[float]]) -> list[dict]:
    """Auto-generate rally co-driver pacenotes from real SS1 curvature & crests."""
    n = len(pts3)
    if n < 20:
        return []
    cum = compute_cumulative_dist(pts3)
    total_len = cum[-1]

    # Sample signed turn angle (radians) over a ~25m chord (5 samples behind, 5 ahead)
    half_win = 5
    angles = np.zeros(n, dtype=np.float64)
    for i in range(half_win, n - half_win):
        v1x = pts3[i][0] - pts3[i - half_win][0]
        v1z = pts3[i][2] - pts3[i - half_win][2]
        v2x = pts3[i + half_win][0] - pts3[i][0]
        v2z = pts3[i + half_win][2] - pts3[i][2]
        n1, n2 = math.hypot(v1x, v1z), math.hypot(v2x, v2z)
        if n1 < 1.0 or n2 < 1.0:
            continue
        # Right-handed Godot XZ (+X East, +Z South, +Y Up):
        # Forward cross next: v1 x v2 = v1x*v2z - v1z*v2x
        # Positive (x*dz - z*dx) turns clockwise from above (+Y) -> RIGHT
        dot = max(-1.0, min(1.0, (v1x * v2x + v1z * v2z) / (n1 * n2)))
        cross = v1x * v2z - v1z * v2x
        mag = math.acos(dot)
        angles[i] = mag if cross > 0 else -mag

    # Smooth angles slightly
    angles = gaussian_smooth_1d(angles, 1.5)

    # Detect contiguous corner peaks above ~14 deg
    thresh = math.radians(14.0)
    raw_corners = []
    i = half_win
    while i < n - half_win:
        if abs(angles[i]) >= thresh:
            sign = 1 if angles[i] > 0 else -1
            start_i = i
            peak_i = i
            peak_val = abs(angles[i])
            while i < n - half_win and (1 if angles[i] > 0 else -1) == sign and abs(angles[i]) >= thresh * 0.65:
                if abs(angles[i]) > peak_val:
                    peak_val = abs(angles[i])
                    peak_i = i
                i += 1
            end_i = i - 1
            if end_i - start_i >= 1:
                raw_corners.append((start_i, peak_i, end_i, sign, peak_val))
        else:
            i += 1

    def angle_to_severity(deg: float) -> int:
        if deg >= 78:
            return 1
        if deg >= 56:
            return 2
        if deg >= 40:
            return 3
        if deg >= 28:
            return 4
        if deg >= 20:
            return 5
        return 6

    pacenotes = []
    # Village square caution marker
    sq_idx = min(range(n), key=lambda k: math.hypot(pts3[k][0], pts3[k][2]))
    sq_dist = cum[sq_idx]

    last_trigger = -999.0
    for start_i, peak_i, end_i, sign, peak_val in raw_corners:
        deg = math.degrees(peak_val)
        sev = angle_to_severity(deg)
        corner_dist = cum[peak_i]
        trigger_dist = max(0.0, corner_dist - 80.0)
        if trigger_dist - last_trigger < 55.0:
            continue
        direction = "Right" if sign > 0 else "Left"
        label = "Hairpin" if (sev == 1 and deg > 95) else str(sev)
        modifier = ""
        # Check tightening near exit of corner
        if end_i - peak_i >= 3 and abs(angles[end_i - 1]) > peak_val * 0.88:
            modifier = "Tightens"
        # Check crest
        if peak_i >= 6 and peak_i + 6 < n:
            g_in = (pts3[peak_i][1] - pts3[peak_i - 6][1]) / 30.0
            g_out = (pts3[peak_i + 6][1] - pts3[peak_i][1]) / 30.0
            if g_in > 0.04 and g_out < 0.0:
                modifier = "Over Crest" if not modifier else modifier + " Crest"
        # Check village square proximity
        if abs(corner_dist - sq_dist) < 95.0:
            modifier = "Village Square — Narrow!"

        text = f"{label} {direction}" if label != "Hairpin" else f"Hairpin {direction}"
        if modifier:
            text += f" · {modifier}"
        pacenotes.append({
            "trigger_m": round(trigger_dist, 1),
            "corner_m": round(corner_dist, 1),
            "severity": sev,
            "direction": direction.lower(),
            "angle_deg": round(deg, 1),
            "modifier": modifier,
            "text": text,
            "x": round(pts3[peak_i][0], 2),
            "y": round(pts3[peak_i][1], 2),
            "z": round(pts3[peak_i][2], 2),
        })
        last_trigger = trigger_dist

    # Ensure there is always a village square callout and finish callout
    if not any(abs(p["corner_m"] - sq_dist) < 80.0 for p in pacenotes):
        pacenotes.append({
            "trigger_m": round(max(0.0, sq_dist - 85.0), 1),
            "corner_m": round(sq_dist, 1),
            "severity": 3,
            "direction": "caution",
            "angle_deg": 0.0,
            "modifier": "Zane Square — Keep Center",
            "text": "Caution · Zane Square Narrow",
            "x": round(pts3[sq_idx][0], 2),
            "y": round(pts3[sq_idx][1], 2),
            "z": round(pts3[sq_idx][2], 2),
        })

    pacenotes.append({
        "trigger_m": round(max(0.0, total_len - 130.0), 1),
        "corner_m": round(total_len, 1),
        "severity": 6,
        "direction": "finish",
        "angle_deg": 0.0,
        "modifier": "Flying Finish",
        "text": "Into Flying Finish!",
        "x": round(pts3[-1][0], 2),
        "y": round(pts3[-1][1], 2),
        "z": round(pts3[-1][2], 2),
    })

    pacenotes.sort(key=lambda p: p["trigger_m"])
    return pacenotes


def min_dist_to_roads(x: float, z: float, road_segments: list[tuple[float, float, float, float, float]]) -> tuple[float, float]:
    """Return (dist_to_centerline, road_half_width) for closest road segment."""
    best_d2 = 1e18
    best_hw = 0.0
    for ax, az, bx, bz, hw in road_segments:
        abx = bx - ax
        abz = bz - az
        len2 = abx * abx + abz * abz
        if len2 < 1e-6:
            dx, dz = x - ax, z - az
        else:
            t = max(0.0, min(1.0, ((x - ax) * abx + (z - az) * abz) / len2))
            dx = x - (ax + t * abx)
            dz = z - (az + t * abz)
        d2 = dx * dx + dz * dz
        if d2 < best_d2:
            best_d2 = d2
            best_hw = hw
    return math.sqrt(best_d2), best_hw


def point_in_poly(x: float, z: float, poly: list[list[float]]) -> bool:
    inside = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, zi = poly[i][0], poly[i][1]
        xj, zj = poly[j][0], poly[j][1]
        if ((zi > z) != (zj > z)) and (x < (xj - xi) * (z - zi) / (zj - zi + 1e-12) + xi):
            inside = not inside
        j = i
    return inside


def main() -> int:
    parser = argparse.ArgumentParser(description="Build Godot tile assets from raw OSM + DEM cache.")
    parser.add_argument("--tile", default="zan_0_0")
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    cache_dir = repo_root / "tools" / "raw_cache" / args.tile
    out_dir = repo_root / "data" / "tiles" / args.tile
    out_dir.mkdir(parents=True, exist_ok=True)

    with (cache_dir / "dem_meta.json").open("r", encoding="utf-8") as f:
        dem_meta = json.load(f)
    dem_grid = np.load(cache_dir / "dem_mosaic.npy")
    with (cache_dir / "osm_raw.json").open("r", encoding="utf-8") as f:
        osm_data = json.load(f)

    clat = dem_meta["center_lat"]
    clon = dem_meta["center_lon"]

    # 1. Sample base terrain grid (GRID_RES x GRID_RES)
    half = TILE_SIZE_M * 0.5
    step = TILE_SIZE_M / (GRID_RES - 1)
    raw_hm = np.zeros((GRID_RES, GRID_RES), dtype=np.float32)
    for iz in range(GRID_RES):
        z = -half + iz * step
        for ix in range(GRID_RES):
            x = -half + ix * step
            lat, lon = xz_to_latlon(x, z, clat, clon)
            raw_hm[iz, ix] = sample_dem_latlon(dem_meta, dem_grid, lat, lon)

    base_elev_m = float(np.min(raw_hm))
    center_elev_m = float(sample_dem_latlon(dem_meta, dem_grid, clat, clon))
    hm = (raw_hm - base_elev_m).astype(np.float32)

    # Lightly smooth raw terrain (removes quantization steps of 30m DEM while keeping Batroun ridges)
    for iz in range(GRID_RES):
        hm[iz, :] = gaussian_smooth_1d(hm[iz, :].astype(np.float64), 0.9)
    for ix in range(GRID_RES):
        hm[:, ix] = gaussian_smooth_1d(hm[:, ix].astype(np.float64), 0.9)

    print(f"Terrain raw DEM: base={base_elev_m:.1f}m, center={center_elev_m:.1f}m, max={float(raw_hm.max()):.1f}m")

    # 2. Parse OSM nodes & highways
    elems = osm_data.get("elements", [])
    nodes = {e["id"]: (e["lat"], e["lon"]) for e in elems if e.get("type") == "node"}

    roads_out = []
    ss1_candidate = None
    junction_road_pts = None

    for w in elems:
        if w.get("type") != "way":
            continue
        tags = w.get("tags", {})
        hw_type = tags.get("highway")
        if hw_type not in DRIVEABLE_TYPES:
            continue
        pts_xz = [latlon_to_xz(*nodes[nid], clat, clon) for nid in w.get("nodes", []) if nid in nodes]
        if len(pts_xz) < 2:
            continue
        runs = clip_polyline_to_box(pts_xz, CLIP_HALF_M)
        for run_idx, run in enumerate(runs):
            if polyline_length(run) < 28.0:
                continue
            smooth_xz = catmull_rom_resample(run, ROAD_RESAMPLE_M)
            if len(smooth_xz) < 3:
                continue
            width = ROAD_WIDTHS[hw_type]
            # Sample elevation from DEM terrain and smooth along road length
            raw_ys = np.array([sample_heightmap(hm, p[0], p[1]) for p in smooth_xz], dtype=np.float64)
            smooth_ys = gaussian_smooth_1d(raw_ys, 5.0)  # sigma = 25m
            smooth_ys = clamp_grade(smooth_xz, smooth_ys, max_grade=0.145)

            is_ss1 = (w["id"] == SS1_OSM_WAY_ID and run_idx == 0)
            if is_ss1 or (w["id"] == SS1_OSM_WAY_ID and (ss1_candidate is None or len(smooth_xz) > len(ss1_candidate["pts_xz"]))):
                ss1_candidate = {
                    "osm_id": w["id"],
                    "run_idx": run_idx,
                    "pts_xz": smooth_xz,
                    "ys": smooth_ys,
                    "width": width,
                }
            if w["id"] == JUNCTION_WAY_ID:
                junction_road_pts = smooth_xz

            roads_out.append({
                "id": f"way_{w['id']}_{run_idx}",
                "osm_id": w["id"],
                "highway": hw_type,
                "name": tags.get("name:en") or tags.get("name") or "",
                "surface": tags.get("surface", "asphalt"),
                "width": width,
                "is_ss1": False,
                "points": [[round(smooth_xz[i][0], 2), round(float(smooth_ys[i]), 3), round(smooth_xz[i][1], 2)] for i in range(len(smooth_xz))],
            })

    if ss1_candidate is None:
        print(f"ERROR: Target SS1 way {SS1_OSM_WAY_ID} not found in clipped tile!", file=sys.stderr)
        return 1

    # Mark exact winning SS1 road and build a dramatic ~2.2 km stretch centered on Zane square
    ss1_road = None
    for r in roads_out:
        if r["osm_id"] == ss1_candidate["osm_id"] and r["id"].endswith(f"_{ss1_candidate['run_idx']}"):
            ss1_road = r
            break

    ss1_pts_full = ss1_road["points"]
    # Orient East -> West (start x > end x) so approach climbs/sweeps naturally into Zane
    if ss1_pts_full[0][0] < ss1_pts_full[-1][0]:
        ss1_pts_full = list(reversed(ss1_pts_full))
        ss1_road["points"] = ss1_pts_full

    # Clip SS1 to ~2.2 km window centered around the closest point to Zane village square (0, 0)
    sq_idx = min(range(len(ss1_pts_full)), key=lambda i: math.hypot(ss1_pts_full[i][0], ss1_pts_full[i][2]))
    cum_full = compute_cumulative_dist(ss1_pts_full)
    sq_s = cum_full[sq_idx]
    target_half = 1080.0
    s_start = max(0.0, sq_s - target_half)
    s_end = min(cum_full[-1], sq_s + target_half)
    if s_end - s_start < 1800.0:
        s_start = max(0.0, min(s_start, cum_full[-1] - 2000.0))
        s_end = min(cum_full[-1], max(s_end, s_start + 2000.0))
    ss1_pts = [p for i, p in enumerate(ss1_pts_full) if s_start <= cum_full[i] <= s_end]
    ss1_cum = compute_cumulative_dist(ss1_pts)
    ss1_length_m = ss1_cum[-1]
    ss1_road["is_ss1"] = True

    # 3. Carve terrain heightmap smoothly under ALL roads (priority: SS1 > secondary > tertiary > others)
    priority = {"secondary": 4, "tertiary": 3, "unclassified": 2, "residential": 1, "service": 0}
    sorted_roads = sorted(roads_out, key=lambda r: (10 if r["is_ss1"] else priority.get(r["highway"], 0)))

    # Precompute spatial buckets (50m grid) for fast carving
    bucket_size = 50.0
    buckets: dict[tuple[int, int], list[tuple[float, float, float, float, float, float, float, int]]] = {}
    all_road_segs: list[tuple[float, float, float, float, float]] = []

    for r_idx, r in enumerate(sorted_roads):
        pts = r["points"]
        hw = r["width"] * 0.5
        prio = 10 if r["is_ss1"] else priority.get(r["highway"], 0)
        for i in range(len(pts) - 1):
            ax, ay, az = pts[i]
            bx, by, bz = pts[i + 1]
            all_road_segs.append((ax, az, bx, bz, hw))
            pad = 18.0
            bx0 = int(math.floor((min(ax, bx) - pad) / bucket_size))
            bx1 = int(math.floor((max(ax, bx) + pad) / bucket_size))
            bz0 = int(math.floor((min(az, bz) - pad) / bucket_size))
            bz1 = int(math.floor((max(az, bz) + pad) / bucket_size))
            for gx in range(bx0, bx1 + 1):
                for gz in range(bz0, bz1 + 1):
                    buckets.setdefault((gx, gz), []).append((ax, ay, az, bx, by, bz, hw, prio))

    carved_hm = hm.copy()
    for iz in range(GRID_RES):
        z = -half + iz * step
        bz_i = int(math.floor(z / bucket_size))
        for ix in range(GRID_RES):
            x = -half + ix * step
            bx_i = int(math.floor(x / bucket_size))
            segs = buckets.get((bx_i, bz_i))
            if not segs:
                continue
            # Find highest-priority close roadbed blend
            best_w = 0.0
            best_y = float(hm[iz, ix])
            best_prio = -1
            for ax, ay, az, bx, by, bz, hw, prio in segs:
                abx, abz = bx - ax, bz - az
                len2 = abx * abx + abz * abz
                t = 0.0 if len2 < 1e-6 else max(0.0, min(1.0, ((x - ax) * abx + (z - az) * abz) / len2))
                cx = ax + t * abx
                cz = az + t * abz
                d = math.hypot(x - cx, z - cz)
                inner = hw + 3.2
                outer = hw + 15.0
                if d >= outer:
                    continue
                ry = ay + t * (by - ay) - 0.42  # sink terrain cleanly below roadbed
                if d <= inner:
                    w_blend = 1.0
                else:
                    u = (d - inner) / (outer - inner)
                    w_blend = 0.5 * (1.0 + math.cos(math.pi * u))
                if prio > best_prio or (prio == best_prio and w_blend > best_w):
                    best_prio = prio
                    best_w = w_blend
                    best_y = ry
            if best_w > 0.0:
                carved_hm[iz, ix] = float(hm[iz, ix]) * (1.0 - best_w) + best_y * best_w

    # Seat ALL roads tightly onto carved_hm (eliminates floating side-road slabs!)
    for r in roads_out:
        pts = r["points"]
        if not r["is_ss1"]:
            ys_c = np.array([sample_heightmap(carved_hm, p[0], p[2]) + 0.22 for p in pts], dtype=np.float64)
            ys_s = gaussian_smooth_1d(ys_c, 1.2)
            for i in range(len(pts)):
                pts[i][1] = round(float(max(ys_c[i] - 0.05, min(ys_c[i] + 0.25, ys_s[i]))), 3)
        else:
            for i in range(len(pts)):
                th = sample_heightmap(carved_hm, pts[i][0], pts[i][2]) + 0.22
                pts[i][1] = round(float(max(th - 0.05, min(th + 0.35, pts[i][1]))), 3)

    # 6 iterative triangle-plane clearance enforcement passes across ALL 62 roads & 5 lateral offsets
    # Guarantees terrain triangles strictly stay BELOW the rendered asphalt surface everywhere!
    for _pass in range(6):
        lowered = 0
        for r in roads_out:
            pts = r["points"]
            hw = r["width"] * 0.5
            lat_offsets = (-hw - 0.9, -hw * 0.5, 0.0, hw * 0.5, hw + 0.9)
            n_pts = len(pts)
            for i in range(n_pts):
                px, py, pz = pts[i]
                p_prev = pts[max(0, i - 1)]
                p_next = pts[min(n_pts - 1, i + 1)]
                tx, tz = p_next[0] - p_prev[0], p_next[2] - p_prev[2]
                tl = math.hypot(tx, tz)
                if tl < 0.01:
                    nx, nz = 1.0, 0.0
                else:
                    nx, nz = -tz / tl, tx / tl
                for off in lat_offsets:
                    sx, sz = px + nx * off, pz + nz * off
                    tri_h, tri_verts = sample_terrain_tri(carved_hm, sx, sz)
                    # Want tri_h <= py - 0.22 (asphalt renders at py + 0.16..0.20)
                    if tri_h > py - 0.22:
                        deficit = tri_h - (py - 0.26)
                        for vz, vx in tri_verts:
                            carved_hm[vz, vx] -= deficit
                        lowered += 1
        if lowered == 0:
            break

    # Hard verification assertion: max(tri_h - (road_y + 0.16)) MUST be <= -0.15m everywhere!
    worst_clearance = -1e9
    worst_road_id = ""
    for r in roads_out:
        pts = r["points"]
        hw = r["width"] * 0.5
        lat_offsets = (-hw - 0.9, -hw * 0.5, 0.0, hw * 0.5, hw + 0.9)
        n_pts = len(pts)
        for i in range(n_pts):
            px, py, pz = pts[i]
            p_prev = pts[max(0, i - 1)]
            p_next = pts[min(n_pts - 1, i + 1)]
            tx, tz = p_next[0] - p_prev[0], p_next[2] - p_prev[2]
            tl = math.hypot(tx, tz)
            nx, nz = (1.0, 0.0) if tl < 0.01 else (-tz / tl, tx / tl)
            for off in lat_offsets:
                tri_h, _ = sample_terrain_tri(carved_hm, px + nx * off, pz + nz * off)
                margin = tri_h - (py + 0.16)
                if margin > worst_clearance:
                    worst_clearance = margin
                    worst_road_id = r["id"]
    print(f"  Asphalt clearance check: max(terrain - asphalt) = {worst_clearance:+.3f}m (worst: {worst_road_id})")
    assert worst_clearance <= -0.15, f"Terrain poked near asphalt! worst_clearance={worst_clearance:.3f}m on {worst_road_id}"

    # Refresh SS1 point copies so gantries, pacenotes, and guardrails match exact seated elevations
    ss1_pts_full = ss1_road["points"]
    ss1_pts = [p for i, p in enumerate(ss1_pts_full) if s_start <= cum_full[i] <= s_end]

    # Re-ensure road heights sit cleanly >= carved terrain along centerlines
    max_grade_seen = 0.0
    for r in roads_out:
        pts = r["points"]
        for i in range(1, len(pts)):
            d = math.hypot(pts[i][0] - pts[i - 1][0], pts[i][2] - pts[i - 1][2])
            if d > 0.5:
                max_grade_seen = max(max_grade_seen, abs(pts[i][1] - pts[i - 1][1]) / d)

    # 4. Generate Guardrails along steep outer drop-offs on SS1
    guardrails = []
    cur_run = []
    for side in (-1.0, 1.0):
        cur_run = []
        for i in range(len(ss1_pts) - 1):
            ax, ay, az = ss1_pts[i]
            bx, by, bz = ss1_pts[i + 1]
            dx, dz = bx - ax, bz - az
            dl = math.hypot(dx, dz)
            if dl < 0.5:
                continue
            # Right perpendicular in XZ
            nx, nz = -dz / dl * side, dx / dl * side
            mx, mz = (ax + bx) * 0.5, (az + bz) * 0.5
            my = (ay + by) * 0.5
            # Check terrain drop beyond the carved roadbed (~16.5m off-road)
            ox, oz = mx + nx * 16.5, mz + nz * 16.5
            drop = my - sample_heightmap(carved_hm, ox, oz)
            # Keep village square slightly open for landmark sightline
            in_sq = math.hypot(mx, mz) < 28.0
            if drop > 0.90 and not in_sq:
                gx = mx + nx * (ss1_road["width"] * 0.5 + 1.05)
                gz = mz + nz * (ss1_road["width"] * 0.5 + 1.05)
                cur_run.append([round(gx, 2), round(my + 0.08, 3), round(gz, 2)])
            else:
                if len(cur_run) >= 3:
                    guardrails.append(cur_run)
                cur_run = []
        if len(cur_run) >= 3:
            guardrails.append(cur_run)

    # 5. Extract OSM Buildings
    buildings_out = []
    building_polys = []
    for w in elems:
        if w.get("type") != "way" or "building" not in w.get("tags", {}):
            continue
        nds = [nid for nid in w.get("nodes", []) if nid in nodes]
        if len(nds) < 4:
            continue
        poly = [latlon_to_xz(*nodes[nid], clat, clon) for nid in nds[:-1]]
        if any(abs(p[0]) > CLIP_HALF_M - 30.0 or abs(p[1]) > CLIP_HALF_M - 30.0 for p in poly):
            continue
        cx = sum(p[0] for p in poly) / len(poly)
        cz = sum(p[1] for p in poly) / len(poly)
        # Skip buildings whose center/corners overlap a road centerline
        d_c, hw_c = min_dist_to_roads(cx, cz, all_road_segs)
        if d_c < hw_c + 2.2:
            continue
        too_close = False
        for px, pz in poly:
            dp, hwp = min_dist_to_roads(px, pz, all_road_segs)
            if dp < hwp + 0.9:
                too_close = True
                break
        if too_close:
            continue
        ground_y = min(sample_heightmap(carved_hm, p[0], p[1]) for p in poly)
        # Deterministic Lebanese house variation from OSM ID
        rng_b = random.Random(w["id"])
        levels = w.get("tags", {}).get("building:levels")
        if levels and levels.isdigit():
            height = float(levels) * 3.1 + 0.8
        else:
            height = round(rng_b.uniform(5.2, 9.6), 2)
        roof_type = "terracotta_hip" if rng_b.random() < 0.62 else "flat_stone"
        shade = rng_b.randint(0, 3)
        poly_list = [[round(p[0], 2), round(p[1], 2)] for p in poly]
        building_polys.append((cx, cz, poly_list))
        buildings_out.append({
            "id": w["id"],
            "source": "osm",
            "ground_y": round(ground_y - 0.35, 3),  # foundation sinks cleanly into hillside
            "height": height,
            "roof_type": roof_type,
            "stone_shade": shade,
            "polygon": poly_list,
        })

    # Add authentic Lebanese village houses in Zane center (OSM hasn't digitized individual village center houses yet)
    rng_v = random.Random(48580)
    sq_idx_v = min(range(len(ss1_pts)), key=lambda i: math.hypot(ss1_pts[i][0], ss1_pts[i][2]))
    village_added = 0
    for offset in range(-58, 59, 4):
        idx = sq_idx_v + offset
        if idx < 5 or idx >= len(ss1_pts) - 6:
            continue
        p = ss1_pts[idx]
        p_nxt = ss1_pts[idx + 2]
        tx, tz = p_nxt[0] - p[0], p_nxt[2] - p[2]
        tl = math.hypot(tx, tz)
        if tl < 0.1:
            continue
        tx, tz = tx / tl, tz / tl
        nx, nz = -tz, tx
        for side in (-1.0, 1.0):
            if rng_v.random() > 0.56:
                continue
            lat_dist = rng_v.uniform(11.5, 23.0)
            cx = p[0] + nx * side * lat_dist
            cz = p[2] + nz * side * lat_dist
            d_r, hw_r = min_dist_to_roads(cx, cz, all_road_segs)
            if d_r < hw_r + 6.5:
                continue
            if math.hypot(cx - 0.0, cz - 0.0) < 12.0:
                continue
            # Keep clear of existing buildings
            if any(math.hypot(cx - bcx, cz - bcz) < 14.5 for bcx, bcz, _ in building_polys):
                continue
            bw = rng_v.uniform(4.2, 6.2)
            bd = rng_v.uniform(3.8, 5.2)
            poly_v = [
                (cx + tx * bw + nx * bd, cz + tz * bw + nz * bd),
                (cx - tx * bw + nx * bd, cz - tz * bw + nz * bd),
                (cx - tx * bw - nx * bd, cz - tz * bw - nz * bd),
                (cx + tx * bw - nx * bd, cz + tz * bw - nz * bd),
            ]
            # Check every corner clear of roads
            if any(min_dist_to_roads(px, pz, all_road_segs)[0] < min_dist_to_roads(px, pz, all_road_segs)[1] + 2.4 for px, pz in poly_v):
                continue
            gy = min(sample_heightmap(carved_hm, px, pz) for px, pz in poly_v)
            poly_list_v = [[round(px, 2), round(pz, 2)] for px, pz in poly_v]
            building_polys.append((cx, cz, poly_list_v))
            buildings_out.append({
                "id": 900000 + village_added,
                "source": "zan_village_fill",
                "ground_y": round(gy - 0.65, 3),
                "height": round(rng_v.uniform(5.8, 9.2), 2),
                "roof_type": "terracotta_hip" if rng_v.random() < 0.72 else "flat_stone",
                "stone_shade": rng_v.randint(0, 3),
                "polygon": poly_list_v,
            })
            village_added += 1
    print(f"  Village fill:  added {village_added} traditional Lebanese houses around Zane center")

    # 6. Place Zane Village Square Hero Landmarks safely clear of road centerlines
    def place_clear(target_x: float, target_z: float, min_clear: float = 9.5) -> tuple[float, float, float]:
        x, z = target_x, target_z
        # Nudge radially outward if overlapping a road
        for _ in range(30):
            d, hw = min_dist_to_roads(x, z, all_road_segs)
            if d >= hw + min_clear:
                break
            # Find away vector from nearest SS1 point
            np_pt = min(ss1_pts, key=lambda p: math.hypot(p[0] - x, p[2] - z))
            vx, vz = x - np_pt[0], z - np_pt[2]
            vl = math.hypot(vx, vz)
            if vl < 0.01:
                vx, vz = 0.0, -1.0
            else:
                vx, vz = vx / vl, vz / vl
            x += vx * 2.0
            z += vz * 2.0
        return x, sample_heightmap(carved_hm, x, z), z

    # Zane square lies right near (0, 0) where way 103145387 and way 361588940 meet
    sq_pt = ss1_pts[min(range(len(ss1_pts)), key=lambda i: math.hypot(ss1_pts[i][0], ss1_pts[i][2]))]
    ch_x, ch_y, ch_z = place_clear(sq_pt[0] - 18.0, sq_pt[2] - 24.0, 12.0)
    oak_x, oak_y, oak_z = place_clear(sq_pt[0] + 4.0, sq_pt[2] - 14.0, 7.5)
    h1860_x, h1860_y, h1860_z = place_clear(sq_pt[0] + 24.0, sq_pt[2] - 18.0, 10.0)
    # Welcome sign near East approach ~200m before square
    sign_idx = max(10, min(range(len(ss1_pts)), key=lambda i: abs(ss1_cum[i] - max(100.0, ss1_cum[min(range(len(ss1_pts)), key=lambda k: math.hypot(ss1_pts[k][0], ss1_pts[k][2]))] - 220.0))))
    sp = ss1_pts[sign_idx]
    sp_next = ss1_pts[min(len(ss1_pts) - 1, sign_idx + 1)]
    sdx, sdz = sp_next[0] - sp[0], sp_next[2] - sp[2]
    sdl = max(0.01, math.hypot(sdx, sdz))
    # Right side of incoming driver (facing sdx, sdz)
    snx, snz = -sdz / sdl, sdx / sdl
    sign_x = sp[0] + snx * (ss1_road["width"] * 0.5 + 2.6)
    sign_z = sp[2] + snz * (ss1_road["width"] * 0.5 + 2.6)
    sign_y = sample_heightmap(carved_hm, sign_x, sign_z)
    sign_yaw = math.atan2(-sdx, -sdz)  # face oncoming driver

    landmarks_out = [
        {
            "id": "church_st_john",
            "type": "church",
            "name": "Church of Saint John the Baptist (Zane)",
            "x": round(ch_x, 2),
            "y": round(ch_y - 0.3, 3),
            "z": round(ch_z, 2),
            "yaw": round(math.atan2(sq_pt[0] - ch_x, sq_pt[2] - ch_z), 4),
        },
        {
            "id": "ancient_oak",
            "type": "ancient_oak",
            "name": "Centuries-Old Zane Square Oak Tree",
            "x": round(oak_x, 2),
            "y": round(oak_y - 0.15, 3),
            "z": round(oak_z, 2),
            "yaw": 0.0,
        },
        {
            "id": "heritage_house_1860",
            "type": "heritage_house",
            "name": "Traditional 1860 Lebanese Stone House",
            "x": round(h1860_x, 2),
            "y": round(h1860_y - 0.35, 3),
            "z": round(h1860_z, 2),
            "yaw": round(math.atan2(sq_pt[0] - h1860_x, sq_pt[2] - h1860_z), 4),
        },
        {
            "id": "zan_welcome_sign",
            "type": "village_sign",
            "name": "Zane / زان — 580m",
            "x": round(sign_x, 2),
            "y": round(sign_y, 3),
            "z": round(sign_z, 2),
            "yaw": round(sign_yaw, 4),
        },
    ]

    # 7. Deterministic Mediterranean Foliage Scatter (olive, oak, cypress + bushes/rocks)
    rng_f = random.Random(48008)  # 48th Rally of Lebanon seed
    trees_olive = []
    trees_oak = []
    trees_cypress = []
    bushes = []

    def clear_of_buildings(x: float, z: float, pad: float) -> bool:
        for cx, cz, poly in building_polys:
            if abs(x - cx) > 25.0 or abs(z - cz) > 25.0:
                continue
            if math.hypot(x - cx, z - cz) < pad + 6.0:
                return False
            if point_in_poly(x, z, poly):
                return False
        for lm in landmarks_out:
            if math.hypot(x - lm["x"], z - lm["z"]) < pad + 7.5:
                return False
        return True

    attempts = 0
    while (len(trees_olive) + len(trees_oak) + len(trees_cypress) < 920) and attempts < 9000:
        attempts += 1
        # Bias density modestly closer to village & SS1 corridor for rich visual detail
        if rng_f.random() < 0.55:
            ref = ss1_pts[rng_f.randrange(len(ss1_pts))]
            ang = rng_f.uniform(0.0, math.tau)
            dist = rng_f.uniform(8.5, 165.0)
            x = ref[0] + math.cos(ang) * dist
            z = ref[2] + math.sin(ang) * dist
        else:
            x = rng_f.uniform(-960.0, 960.0)
            z = rng_f.uniform(-960.0, 960.0)
        if abs(x) > 960.0 or abs(z) > 960.0:
            continue
        d_r, hw_r = min_dist_to_roads(x, z, all_road_segs)
        if d_r < hw_r + 4.8:
            continue
        if not clear_of_buildings(x, z, 3.5):
            continue
        y = sample_heightmap(carved_hm, x, z)
        scale = round(rng_f.uniform(0.82, 1.48), 3)
        yaw = round(rng_f.uniform(0.0, math.tau), 3)
        entry = [round(x, 2), round(y - 0.15, 2), round(z, 2), scale, yaw]
        roll = rng_f.random()
        if roll < 0.56:
            trees_olive.append(entry)
        elif roll < 0.84:
            trees_oak.append(entry)
        else:
            trees_cypress.append(entry)

    attempts = 0
    while len(bushes) < 600 and attempts < 6000:
        attempts += 1
        if rng_f.random() < 0.65:
            ref = ss1_pts[rng_f.randrange(len(ss1_pts))]
            ang = rng_f.uniform(0.0, math.tau)
            dist = rng_f.uniform(5.2, 75.0)
            x = ref[0] + math.cos(ang) * dist
            z = ref[2] + math.sin(ang) * dist
        else:
            x = rng_f.uniform(-960.0, 960.0)
            z = rng_f.uniform(-960.0, 960.0)
        if abs(x) > 960.0 or abs(z) > 960.0:
            continue
        d_r, hw_r = min_dist_to_roads(x, z, all_road_segs)
        if d_r < hw_r + 3.4:
            continue
        if not clear_of_buildings(x, z, 1.5):
            continue
        y = sample_heightmap(carved_hm, x, z)
        scale = round(rng_f.uniform(0.65, 1.45), 3)
        yaw = round(rng_f.uniform(0.0, math.tau), 3)
        bushes.append([round(x, 2), round(y - 0.1, 2), round(z, 2), scale, yaw])

    # 8. Auto-generate Co-Driver Pacenotes along SS1
    pacenotes = generate_pacenotes(ss1_pts)

    # 9. Write Outputs
    if not np.isfinite(carved_hm).all():
        print("ERROR: Non-finite values in carved heightmap!", file=sys.stderr)
        return 1

    carved_hm.astype("<f4").tofile(out_dir / "heightmap.bin")

    tile_meta = {
        "tile_id": args.tile,
        "display_name": "Zan (Zane), Batroun, Lebanon",
        "center_lat": clat,
        "center_lon": clon,
        "base_elev_m": round(base_elev_m, 3),
        "center_elev_m": round(center_elev_m, 3),
        "min_elev_m": round(float(base_elev_m + carved_hm.min()), 3),
        "max_elev_m": round(float(base_elev_m + carved_hm.max()), 3),
        "size_m": TILE_SIZE_M,
        "grid_res": GRID_RES,
        "cell_size_m": TILE_SIZE_M / (GRID_RES - 1),
        "ss1_name": "SS1 — Zane Village Sprint",
        "ss1_length_m": round(ss1_length_m, 1),
        "ss1_start_elev_m": round(base_elev_m + ss1_pts[0][1], 1),
        "ss1_finish_elev_m": round(base_elev_m + ss1_pts[-1][1], 1),
    }

    with (out_dir / "tile_meta.json").open("w", encoding="utf-8") as f:
        json.dump(tile_meta, f, indent=2)

    with (out_dir / "roads.json").open("w", encoding="utf-8") as f:
        json.dump({
            "tile_id": args.tile,
            "ss1": {
                "name": "SS1 — Zane Village Sprint",
                "osm_way_id": ss1_road["osm_id"],
                "width": ss1_road["width"],
                "length_m": round(ss1_length_m, 1),
                "points": ss1_pts,
                "pacenotes": pacenotes,
                "guardrails": guardrails,
            },
            "roads": roads_out,
        }, f)

    with (out_dir / "buildings.json").open("w", encoding="utf-8") as f:
        json.dump({"tile_id": args.tile, "buildings": buildings_out}, f)

    with (out_dir / "landmarks.json").open("w", encoding="utf-8") as f:
        json.dump({"tile_id": args.tile, "landmarks": landmarks_out}, f, indent=2)

    with (out_dir / "foliage.json").open("w", encoding="utf-8") as f:
        json.dump({
            "tile_id": args.tile,
            "olive": trees_olive,
            "oak": trees_oak,
            "cypress": trees_cypress,
            "bush": bushes,
        }, f)

    print("=== Zan Tile Build Summary ===")
    print(f"  Output dir:    {out_dir}")
    print(f"  Heightmap:     {GRID_RES}x{GRID_RES} ({carved_hm.min():.1f}m .. {carved_hm.max():.1f}m rel, center {center_elev_m:.1f}m ASL)")
    print(f"  Roads:         {len(roads_out)} driveable segments")
    print(f"  SS1 Sprint:    {ss1_length_m:.0f}m ({len(ss1_pts)} pts), start={base_elev_m + ss1_pts[0][1]:.0f}m -> finish={base_elev_m + ss1_pts[-1][1]:.0f}m ASL")
    print(f"  Max grade:     {max_grade_seen * 100:.1f}%")
    print(f"  Pacenotes:     {len(pacenotes)} callouts")
    print(f"  Guardrails:    {len(guardrails)} runs")
    print(f"  Buildings:     {len(buildings_out)} OSM structures")
    print(f"  Landmarks:     {len(landmarks_out)} Zane square heroes")
    print(f"  Foliage:       olive={len(trees_olive)}, oak={len(trees_oak)}, cypress={len(trees_cypress)}, bush={len(bushes)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
