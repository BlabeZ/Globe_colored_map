"""Real-globe pixels -> safe vanilla province colour samples, EU4 1.37.5.

Input files stay in their native orientations. The atlas runs north to south,
while the engine's IndirectionMap uses north-positive Z from the bottom edge.
Use point sampling at level 0. RGB holds the 13+11 integer coordinate bits;
alpha distinguishes land (255), water (128) and no political lookup (0).
"""
from pathlib import Path

import numpy as np
from PIL import Image

from balance_map import read_ids, sets
import globe_projection as geo


WIDTH, HEIGHT = 5632, 2048
INVALID = (255, 0, 0, 0)


def _centres(ids):
    """Find the centre of the largest axis-aligned square inside each province."""
    h, w = ids.shape
    # At (y,x), side is the largest constant-ID square ending at this pixel.
    # The classic min(up, up-left, left)+1 recurrence can run row-wise: apply
    # the 'left' constraint via a running minimum after subtracting x.
    side = np.ones((h, w), dtype=np.int16)
    cols = np.arange(w, dtype=np.int16)
    for y in range(1, h):
        previous, row = ids[y-1], ids[y]
        same = ((row[1:] == row[:-1]) & (row[1:] == previous[1:]) &
                (row[1:] == previous[:-1]))
        cur, up = side[y], side[y-1]
        cur[1:] += np.minimum(up[1:], up[:-1]) * same
        np.minimum.accumulate(cur - cols, out=cur)
        cur += cols
    best = np.zeros(ids.max() + 1, dtype=np.int16)
    np.maximum.at(best, ids, side)
    y, x = np.nonzero(side == best[ids])
    keys, first = np.unique(ids[y, x], return_index=True)
    inset = (best[keys] - 1) // 2
    x, y = x[first] - inset, y[first] - inset
    if not np.array_equal(ids[y, x], keys):
        raise ValueError("Vanilla lookup anchor escaped its own province")
    z = h - 1 - y
    table = np.zeros((len(best), 3), dtype=np.uint8)
    table[keys] = np.column_stack((x // 32, z // 8, (x % 32)*8 + z % 8))
    return table, best


def _atlas(ids, terrain):
    # Same longitude seam and pixel centres as seasonal_atlas.planetary_rows.
    # IDs must never pass through RGB interpolation, DXT compression or mipmaps.
    lon = (np.arange(WIDTH) + 0.5) / WIDTH
    lat = 90.0 - (np.arange(HEIGHT) + 0.5) * (180.0 / HEIGHT)
    col = np.floor(lon * geo.WIDTH).astype(int)
    row = np.floor(geo.HEIGHT - np.array([geo.latitude_to_z(d) for d in lat])).astype(int)
    inside = (row >= 0) & (row < geo.HEIGHT)
    index = np.ix_(row[inside], col)
    return inside, ids[index], ~np.isin(terrain[index], (15, 17))


def make(game: Path, balanced: Path) -> np.ndarray:
    """Return RGBA for the 5632 x 2048 visual atlas, without its storage padding."""
    original = read_ids(game)
    projected = read_ids(balanced)
    with Image.open(balanced / "map/terrain.bmp") as image:
        terrain = np.array(image)
    if (original.shape != (HEIGHT, WIDTH) or projected.shape != (geo.HEIGHT, geo.WIDTH)
            or terrain.shape != projected.shape):
        raise ValueError("Expected vanilla IDs and the balanced Mercator reference")
    anchors, sizes = _centres(original)
    if not np.array_equal(np.flatnonzero(sizes), np.unique(projected)):
        raise ValueError("Reference province IDs do not match vanilla")
    if sizes[sizes>0].min() < 2:
        raise ValueError("Vanilla colour anchors need two columns")
    defaults = sets(game, "default.map")
    water = defaults["sea_starts"] | defaults["lakes"]
    seas = defaults["sea_starts"] - defaults["lakes"]
    active = set(np.flatnonzero(sizes).tolist())
    land = active - water
    playable = land - sets(game, "climate.txt")["impassable"]
    inside, ids, surface = _atlas(projected, terrain)
    solid = surface & np.isin(ids, list(land))
    ocean = ~surface & np.isin(ids, list(water))
    # Decorative lakes and sea ice share nearby land IDs in the reference.
    # Never transfer their land colour to blue water.
    rgba = np.empty((HEIGHT, WIDTH, 4), dtype=np.uint8)
    rgba[:] = INVALID
    band = rgba[inside]
    band[..., :3] = anchors[ids]
    band[..., 3] = np.where(solid, 255, 128)
    band[~(solid | ocean)] = INVALID
    rgba[inside] = band
    count = np.bincount(ids[solid | ocean], minlength=len(sizes))
    missed = active - set(np.flatnonzero(count))
    if missed:
        raise ValueError(f"Missing original province(s) on globe: {sorted(missed)}")
    print(f"Visual lookup: {len(playable)} playable lands, {len(seas & active)} seas, "
          f"smallest playable footprint {count[list(playable)].min()} pixels, "
          f"smallest vanilla anchor {sizes[list(playable)].min()} px square", flush=True)
    return rgba
