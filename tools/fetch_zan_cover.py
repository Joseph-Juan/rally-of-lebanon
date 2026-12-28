"""Sample ESA WorldCover 2021 v200 for Zane, using Pillow for GeoTIFF metadata.

© ESA WorldCover project 2021 / Contains modified Copernicus Sentinel data (2021)
processed by ESA WorldCover consortium. CC BY 4.0, cropped and resampled.
https://esa-worldcover.org/en/data-access
"""
import json
import math
import urllib.request
import zlib
from collections import Counter
from pathlib import Path

from PIL import Image

TOOLS = Path(__file__).resolve().parent
TILE = TOOLS.parent / "data/tiles/zan_0_0"
CACHE = TOOLS / "raw_cache"
URL = ("https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/"
       "ESA_WorldCover_10m_2021_v200_N33E033_Map.tif")


def main():
    meta = json.loads((TILE / "tile_meta.json").read_text())
    # Cache the GeoTIFF header and Zane blocks at their original file offsets.
    # The byte ranges correspond to this specific v200 revision.
    source = CACHE / "zan_worldcover.tif"
    CACHE.mkdir(exist_ok=True)
    if not source.exists():
        temp = source.with_suffix(".part")
        with temp.open("wb") as output:
            for start, end in [(0, 65535), (21765994, 22357371)]:
                request = urllib.request.Request(URL, headers={
                    "Range": f"bytes={start}-{end}",
                    "If-Match": '"aec58fc5dec6a62e4eb8c88dbffc1a09-4"',
                })
                with urllib.request.urlopen(request, timeout=60) as response:
                    if response.status != 206:
                        raise ValueError("WorldCover source requires HTTP range support")
                    output.seek(start)
                    output.write(response.read())
        temp.replace(source)

    # Only decode the intersecting Deflate tiles of the 36000-square source.
    Image.MAX_IMAGE_PIXELS = 36000 ** 2
    with Image.open(source) as image, source.open("rb") as stream:
        tags = image.tag_v2
        assert image.mode == "P" and tags[259] == 8 and tags[317] == 1
        width, height = tags[322], tags[323]
        stride = math.ceil(image.width / width)
        dx, dy, _ = tags[33550]
        _, _, _, west, north, _ = tags[33922]
        blocks = {}
        cover = bytearray()
        # Inverse of build_zan_tile.latlon_to_xz, sampling each cell center.
        east_scale = 111320 * math.cos(math.radians(meta["center_lat"]))
        half = meta["size_m"] / 2
        for z in range(-int(half) + 5, int(half), 10):
            lat = meta["center_lat"] - z / 111320
            row, y = divmod(math.floor((north - lat) / dy), height)
            for x in range(-int(half) + 5, int(half), 10):
                lon = meta["center_lon"] + x / east_scale
                col, u = divmod(math.floor((lon - west) / dx), width)
                index = row * stride + col
                if index not in blocks:
                    stream.seek(tags[324][index])
                    blocks[index] = zlib.decompress(stream.read(tags[325][index]))
                cover.append(blocks[index][y * width + u])

    assert len(cover) == 220 ** 2 and set(cover) <= {10, 20, 30, 40, 50, 60, 70, 80, 90, 95, 100}
    (TILE / "cover.bin").write_bytes(cover)
    print(Counter(cover))


if __name__ == "__main__":
    main()
