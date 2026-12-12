"""Province image and graph primitives. Coordinates use row 0 at the north edge."""
from pathlib import Path
from io import BytesIO
import re

import numpy as np
from PIL import Image


def sets(root: Path, filename: str):
    text = (root / "map" / filename).read_text("latin1")
    text = re.sub(r"#.*", "", text)
    return {name: set(map(int, re.findall(r"\b\d+\b", body)))
            for name, body in re.findall(r"(\w+)\s*=\s*\{([^{}]*)\}", text)}


def palette(root: Path):
    entries = {}
    for line in (root/"map/definition.csv").read_text("latin1").splitlines():
        fields = line.split(";")
        if fields[0].strip().isdigit():
            entries[int(fields[0])] = tuple(map(int, fields[1:4]))
    table = np.zeros((max(entries) + 1, 3), dtype=np.uint8)
    for i, color in entries.items():
        table[i] = color
    return table


def read_ids(root: Path):
    table = palette(root)
    lookup = np.full((256, 256, 256), -1, dtype=np.int32)
    lookup[tuple(table[1:].T)] = np.arange(1, len(table), dtype=np.int32)
    with Image.open(root/"map/provinces.bmp") as image:
        pixels = np.asarray(image.convert("RGB"))
    ids = lookup[tuple(np.moveaxis(pixels, 2, 0))]
    if ids.min() < 1:
        raise ValueError(f"Unrecognised province colour in {root}")
    return ids


def edges(ids):
    """Four-neighbour province contacts, including the international date seam."""
    pairs = set()
    for a, b in ((ids[:-1], ids[1:]), (ids, np.roll(ids, 1, axis=1))):
        sel = a != b
        left, right = a[sel], b[sel]
        codes = np.minimum(left, right) * 65536 + np.maximum(left, right)
        pairs.update(divmod(int(k), 65536) for k in np.unique(codes))
    return pairs


def _write_layer(path, values):
    with Image.open(BytesIO(path.read_bytes())) as image:
        if image.size != (values.shape[1], values.shape[0]) or image.mode not in ("L", "P"):
            raise ValueError(f"Unexpected layer {path}")
        out = image.copy()
    out.frombytes(values.tobytes())
    out.save(path)


def coast_layers(game, mod, ids, source):
    """Keep physical sea ice and small lakes blue when submerged under wasteland IDs."""
    config = sets(game, "default.map")
    impassable = sets(game, "climate.txt")["impassable"]
    physical_water = np.isin(ids, list(config["sea_starts"] | config["lakes"]))
    folder = mod/"map"
    def layer(name):
        with Image.open(BytesIO((folder/name).read_bytes())) as im:
            return np.array(im)
    terrain = layer("terrain.bmp")
    height = layer("heightmap.bmp")
    rivers = layer("rivers.bmp")
    old_water = np.isin(terrain, (15, 17))
    # New Arctic lakes remain cartographic details, with no own ID or gameplay.
    visual_water = old_water & (np.isin(ids, list(impassable)) |
                                np.isin(source, (4949, 4950, 4951, 4952, 4953, 4954, 4955, 4957)))
    to_water = ~old_water & physical_water
    to_land = old_water & ~(physical_water | visual_water)
    terrain[to_land] = 0
    height[to_land] = np.maximum(height[to_land], 97)
    rivers[to_land & (rivers >= 254)] = 254
    terrain[to_water] = 15
    height[to_water] = np.minimum(height[to_water], 92)
    rivers[to_water & (rivers >= 254)] = 255
    if to_water.any():
        # The former Antarctic gameplay fragment is open ocean, including
        # its low-resolution surface normals. No new province is required.
        normal = layer("world_normal.bmp")
        h, w = normal.shape[:2]
        removed = to_water.reshape(h, 2, w, 2).all(axis=(1, 3))
        normal[removed] = np.median(normal[-12:, :200], axis=(0, 1))
        Image.fromarray(normal).save(folder/"world_normal.bmp")
    _write_layer(folder/"terrain.bmp", terrain)
    _write_layer(folder/"heightmap.bmp", height)
    _write_layer(folder/"rivers.bmp", rivers)
    print(f"Physical shores: +{to_land.sum()} land pixels, +{to_water.sum()} water pixels. "
          f"{(visual_water & ~physical_water).sum()} non-navigable water pixels", flush=True)


def apply(game, mercator, mod):
    import balance_land
    import balance_water
    import balance_positions
    import balance_rules
    import balance_rivers

    original = read_ids(game)
    reference = read_ids(mercator)
    ids = reference.copy()
    balance_land.apply(original, ids)
    balance_water.apply(original, ids)
    balance_rules.apply(game, mercator, mod, original)
    if set(np.unique(ids)) != set(np.unique(original)):
        raise ValueError("Projected province IDs differ from the installed game")
    Image.fromarray(palette(game)[ids]).save(mod/"map/provinces.bmp")
    coast_layers(game, mod, ids, reference)
    balance_rivers.apply(mercator, mod, ids)
    balance_positions.apply(game, mercator, mod, ids)
