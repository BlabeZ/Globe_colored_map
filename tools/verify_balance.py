"""Audit the actual exported BMP, scripts, ports and routes against the installed game."""
from argparse import ArgumentParser
from collections import defaultdict
from pathlib import Path
import re

import numpy as np

from balance_map import read_ids, sets, edges
from balance_positions import _records, _coasts, _nearest_sea, _pixel, PORT
from balance_rules import CANALS, CONTROL, OVERRIDE, TRADENODES, plain, terrain_reference


def require(ok, message):
    if not ok:
        raise ValueError(message)


def content(root, filename, ignored):
    text = plain((root/filename).read_text("latin1"))
    return re.sub(r"\s+", "", re.sub(ignored, "", text))


def route_length(pairs, sea, start, goal):
    neighbors = defaultdict(set)
    for i, j in pairs:
        if i in sea and j in sea:
            neighbors[i].add(j)
            neighbors[j].add(i)
    visited, frontier, distance = set(), {start}, 0
    while frontier:
        if goal in frontier:
            return distance
        visited.update(frontier)
        frontier = {j for i in frontier for j in neighbors[i]} - visited
        distance += 1
    return None


def four_corners(ids):
    """Catch new diagonal ambiguities even when the neighbour graph matches."""
    upper, lower = ids[:-1], ids[1:]
    right, below = np.roll(upper, -1, axis=1), np.roll(lower, -1, axis=1)
    y, x = np.nonzero((upper != lower) & (upper != right) & (right != below) &
                      (lower != below) & (upper != below) & (lower != right))
    return sorted(tuple(sorted(points)) for points in
                  zip(upper[y, x], lower[y, x], right[y, x], below[y, x]))


def check_rules(game, mod):
    require(not any((mod/folder).exists() for folder in ["history", "localisation"]),
            "Unexpected province histories or name replacements")
    common = {p.relative_to(mod).as_posix() for p in (mod/"common").rglob("*") if p.is_file()}
    require(common == {TRADENODES.as_posix(), "common/defines/zz_mercator_coordinates.lua"},
            f"Unexpected gameplay override: {common}")
    defines = (mod/"common/defines/zz_mercator_coordinates.lua").read_text("latin1")
    require(all(re.fullmatch(r"NDefines\.NFrontend\.[A-Z_]+ = [-0-9.]+", line.strip())
                for line in defines.splitlines() if line.strip() and not line.startswith("--")),
            "Non-camera defines detected")
    for name in ["area.txt", "region.txt", "continent.txt", "trade_winds.txt", "provincegroup.txt"]:
        require(not (mod/"map"/name).exists(), f"{name} should come directly from EU4")
    require((mod/"map/definition.csv").read_bytes() == (game/"map/definition.csv").read_bytes(),
            "Province definitions changed")
    for filename, ignore in [
        (TRADENODES, CONTROL),
        ("map/default.map", CANALS + r"|\b(?:width|height)\s*=\s*\d+"),
        ("map/climate.txt", r"equator_y_on_province_image\s*=\s*\d+"),
        ("map/terrain.txt", OVERRIDE),
    ]:
        require(content(game, filename, ignore) == content(mod, filename, ignore),
                f"Unexpected change outside the coordinate/terrain list in {filename}")
    a, b = [[line.split(";")[:4] for line in (p/"map/adjacencies.csv").read_text("latin1")
             .splitlines()[1:-1]] for p in (game, mod)]
    require(a == b and len(b) == 110, "Special crossing(s) changed")
    t = plain((mod/"map/terrain.txt").read_text("latin1"))
    seen = {}
    reference = terrain_reference()
    playable = set.union(*reference.values())
    for name, section in re.findall(r"(?ms)^\t(\w+)\s*=\s*\{(.*?)^\t\}", t):
        match = re.search(OVERRIDE, section)
        if match and name in reference:
            for pid in map(int, match[1].split()):
                if pid not in playable:  # vanilla wasteland 2129 has two assignments
                    continue
                require(pid not in seen, f"Duplicate terrain override for province {pid}")
                seen[pid] = name
    for name, group in reference.items():
        require(all(seen.get(i) == name for i in group), f"Wrong {name} provinces")
    print("Rules OK: 3272 land terrains, 110 special crossings, vanilla trade and climate", flush=True)


def check_ports(game, mod, orig, ids, seas, excluded):
    vanilla, projected = _records(game), _records(mod)
    require(vanilla.keys() == projected.keys(), "Extra/missing marker records")
    before, after = _coasts(orig, seas, excluded), _coasts(ids, seas, excluded)
    impassable = sets(game, "climate.txt")["impassable"]
    require(before.keys() == after.keys() and len(before) == 1156 and
            len(before.keys() & impassable) == 13, "Port status mismatch")
    for i in np.unique(ids):
        for slot, xy in enumerate(projected[i][0]):
            y, x = _pixel(xy, ids)
            require(0 <= y < ids.shape[0] and 0 <= x < ids.shape[1], f"Marker {i}/{slot} off map")
            if slot == PORT and i in before:
                sea = _nearest_sea(vanilla[i][0], before[i], orig)
                require(np.any(np.all(after[i] == (sea, y, x), axis=1)), f"Port {i} misplaced")
            else:
                require(ids[y, x] == i, f"Marker {i}/{slot} outside its province")
    print("Markers OK: 1143 coastal provinces and 13 wasteland markers facing original sea zones",
          flush=True)


def check(game, mod):
    original, ids = read_ids(game), read_ids(mod)
    require(ids.shape == (2816, 3840), "Wrong projection size")
    seq = np.unique(original)
    require(len(seq) == 3925 and np.array_equal(seq, np.unique(ids)), "Province set mismatch")
    config = sets(game, "default.map")
    sea, lakes = config["sea_starts"], config["lakes"]
    require(1888 in lakes and 1888 not in sea, "Unexpected Kara Sea setting")
    old, new = edges(original), edges(ids)
    require(old == new, f"Missing physical contacts: {sorted(old-new)[:30]}. "
                        f"Extra contacts: {sorted(new-old)[:30]}")
    require(len(new) == 11461, "Unexpected vanilla adjacency count")
    require(four_corners(original) == four_corners(ids), "Four-way junction changes")
    for a, b, n in [(1263, 1444, 31), (1484, 1560, 27)]:
        require(route_length(new, sea, a, b) == n, f"Arctic shortcut from {a} to {b}")
    print("Map OK: 3925 IDs, 11461 contacts, polar sea graph distances 31/27", flush=True)
    check_rules(game, mod)
    check_ports(game, mod, original, ids, sea, sea | lakes)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--game", type=Path, default=Path("E:/Steam/steamapps/common/Europa Universalis IV"))
    parser.add_argument("--mod", type=Path, default=Path(__file__).resolve().parents[1] /
                        "本地模组/caesar_mercator_globe")
    args = parser.parse_args()
    check(args.game, args.mod)
