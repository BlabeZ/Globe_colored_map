"""Retain Mercator coordinates on vanilla IDs and validate the final coastline."""
from pathlib import Path
import re

import numpy as np

from balance_map import read_ids, sets


PORT = 3  # fourth of the seven (x, z) marker pairs


def _records(root):
    text = (root / "map/positions.txt").read_text("latin1")
    pattern = (r"(\d+)\s*=\s*\{\s*position\s*=\s*\{([^}]*)\}\s*"
               r"rotation\s*=\s*\{([^}]*)\}\s*height\s*=\s*\{([^}]*)\}\s*\}")
    records = {}
    for key, xy, rot, height in re.findall(pattern, re.sub(r"#.*", "", text)):
        fields = [np.fromstring(field, sep=" ") for field in (xy, rot, height)]
        if int(key) in records or [len(a) for a in fields] != [14, 7, 7]:
            raise ValueError(f"Invalid province position record {key} in {root}")
        records[int(key)] = (fields[0].reshape(7, 2), fields[1], fields[2])
    return records


def _coasts(ids, sea, excluded):
    """Index directly adjacent sea pixels, including wasteland placeholders."""
    land = np.ones(ids.max() + 1, dtype=bool)
    water = np.zeros_like(land)
    land[list(excluded)] = False
    water[list(sea)] = True
    on_land, at_sea = land[ids], water[ids]
    batches = []
    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
        ok = at_sea & np.roll(on_land, (dy, dx), axis=(0, 1))
        if dy:
            ok[0 if dy > 0 else -1] = False
        y, x = np.nonzero(ok)
        parent = ids[y - dy, (x - dx) % ids.shape[1]]
        batches.append(np.column_stack((parent, ids[y, x], y, x)))
    points = np.concatenate(batches)
    points = points[points[:, 0].argsort(kind="stable")]
    return {int(p[0, 0]): p[:, 1:]
            for p in np.split(points, np.flatnonzero(np.diff(points[:, 0])) + 1)}


def _pixel(point, ids):
    # Convert before rounding. Vanilla often puts a port on a pixel boundary.
    return int(ids.shape[0] - point[1]), int(point[0])


def _nearest_sea(coords, points, ids):
    y, x = _pixel(coords[PORT], ids)
    dx = np.abs(points[:, 2] - x)
    d = (points[:, 1] - y) ** 2 + np.minimum(dx, ids.shape[1] - dx) ** 2
    choices = np.unique(points[d == d.min(), 0])
    if len(choices) != 1:
        raise ValueError(f"Ambiguous original harbour at {x}, {y}: {choices}")
    return int(choices[0])


def _snap(point, ids, province):
    """Choose the nearest pixel center of this province, including across 180°."""
    rows, cols = np.nonzero(ids == province)
    dx = np.abs(cols + 0.5 - point[0])
    dy = ids.shape[0] - rows - 0.5 - point[1]
    i = np.argmin(np.minimum(dx, ids.shape[1] - dx) ** 2 + dy ** 2)
    return cols[i] + 0.5, ids.shape[0] - rows[i] - 0.5


def _wasteland_port(record, province, ids, candidates):
    """EU4 validates port placeholders even on impassable Arctic land."""
    coords, angles, _ = record
    y, x = _pixel(coords[PORT], ids)
    width = ids.shape[1]
    dx = np.abs(candidates[:, 2] - x)
    d = (candidates[:, 1] - y) ** 2 + np.minimum(dx, width - dx) ** 2
    _, row, col = candidates[np.argmin(d)]
    coords[PORT] = col + 0.5, ids.shape[0] - row - 0.5
    for dy, dx in ((0, -1), (0, 1), (-1, 0), (1, 0)):
        if 0 <= row + dy < ids.shape[0] and ids[row + dy, (col + dx) % width] == province:
            angles[PORT] = np.arctan2(dy, -dx)
            return
    raise ValueError(f"Missing shore for wasteland {province}")


def apply(game: Path, mercator: Path, mod: Path, ids) -> None:
    vanilla = _records(game)
    projected = _records(mercator)
    original = read_ids(game)
    active = set(np.unique(original).tolist())
    if set(np.unique(ids).tolist()) != active or not active <= vanilla.keys() <= projected.keys():
        raise ValueError("The balanced map must contain the vanilla province IDs")

    defaults = sets(game, "default.map")
    sea = defaults["sea_starts"]
    excluded = sea | defaults["lakes"]
    wasteland = sets(game, "climate.txt")["impassable"]
    before = _coasts(original, sea, excluded)
    after = _coasts(ids, sea, excluded)
    if before.keys() != after.keys():
        raise ValueError(f"Coastal status changed for {sorted(before.keys() ^ after.keys())}")

    # Finnmark was split into two provinces. Its original port opens onto
    # sea 1264, now on the coast of the western half of reunited Finnmark.
    projected[315][0][PORT] = projected[5069][0][PORT]
    projected[315][1][PORT] = projected[5069][1][PORT]
    # Restoring the 1392/1393 sea border crosses port 2154. Shift one
    # pixel up the same east-facing coast to retain its original sea.
    projected[2154][0][PORT, 1] += 1
    for i in sorted(active):
        coords = projected[i][0]
        for slot, point in enumerate(coords):
            y, x = _pixel(point, ids)
            if slot == PORT and i in after:
                target = _nearest_sea(vanilla[i][0], before[i], original)
                locations = after[i][after[i][:, 0] == target]
                if not np.any(np.all(locations == (target, y, x), axis=1)):
                    if i in wasteland and len(locations):
                        _wasteland_port(projected[i], i, ids, locations)
                        continue
                    raise ValueError(f"Port {i} must touch province {i} in sea {target}")
            elif ids[y, x] != i:
                # Includes now-inactive harbour slots on Arctic wastelands
                # and the three Mercator labels falling outside their IDs.
                coords[slot] = _snap(point, ids, i)

    def line(name, values, digits):
        return " " + name + "={ " + " ".join(f"{v:.{digits}f}" for v in values.flat) + " }\n"

    # Preserve vanilla's inactive/random-world slots. Never emit the extra
    # Arctic IDs even if the workshop input includes positions for them.
    with (mod / "map/positions.txt").open("w", encoding="ascii", newline="\n") as out:
        for i in sorted(vanilla):
            coords, rotation, height = projected[i]
            out.write(f"{i}={{\n" + line("position", coords, 3) +
                      line("rotation", rotation, 6) + line("height", height, 3) + "}\n")
