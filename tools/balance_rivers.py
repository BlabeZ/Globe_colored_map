"""Conservative repairs to Mercator 1.1.0's one-pixel river network.

Do not reroute a river across a border, remove a source or cut off a tributary.
Skip uncertain cases instead of drawing new river courses.
"""
from pathlib import Path

import numpy as np
from PIL import Image

from balance_map import _write_layer


# Mercator 1.1.0 graphics.log circular river reports converted to image
# coordinates (log x, log y - 1). Never touch a loop outside these systems.
LOOPS = (
    (1018, 2437), (1005, 2351), (3650, 2369), (1030, 2354), (1993, 2279),
    (1047, 2266), (2132, 2203), (3034, 2168), (2285, 2174), (1292, 2137),
    (3214, 2069), (3337, 1964), (3314, 1972), (941, 1954), (2110, 1940),
    (2128, 1890), (981, 1877), (2128, 1889), (967, 1849), (2203, 1818),
    (1820, 1834), (1708, 1805), (1725, 1829), (1890, 1771), (861, 1755),
    (876, 1752), (846, 1710), (2569, 1637), (2566, 1619), (620, 1571),
    (1711, 1564), (899, 1537), (3136, 1510), (3263, 1496), (2294, 1491),
    (1693, 1477), (1759, 1451), (2260, 1420), (943, 1409), (889, 1404),
    (2268, 1397), (3321, 1400), (1052, 1383), (961, 1313), (1915, 1310),
    (1009, 1286), (1953, 1292), (1094, 1249), (2659, 1229), (568, 1250),
    (1710, 1246), (1715, 1243), (743, 1210), (522, 1168), (470, 1025),
    (155, 1025), (3496, 1013), (1974, 1037), (3313, 955), (1998, 973),
    (1959, 928), (3331, 916), (2030, 933), (2138, 880), (3135, 771),
    (2149, 2166), (954, 1822), (849, 1546), (1732, 1527), (1732, 1484),
    (986, 1379), (1883, 1370), (1801, 1361),
)


def _around(p):
    x, y = p
    return (x - 1, y), (x, y - 1), (x + 1, y), (x, y + 1)


def _system(start, river):
    group = {start}
    pending = [start]
    while pending:
        for point in _around(pending.pop()):
            if point in river and point not in group:
                group.add(point)
                pending.append(point)
    return group


def _inside(p, ids, pixels):
    x, y = p
    provinces = ids[y-1:y+2, x-1:x+2]
    return (provinces.shape == (3, 3) and np.all(provinces == ids[y, x])
            and not np.any(pixels[y-1:y+2, x-1:x+2] == 255))


def _loops(group, river, ids, pixels):
    # In a connected network, each edge beyond a spanning tree makes a
    # cycle. Only discard a redundant corner of a solid blue 2x2 square.
    # The two other neighbours stay connected through the opposite corner.
    edges = sum(q in group for p in group for q in _around(p)) // 2
    count = edges - len(group) + 1
    corners = sorted((river[p], p) for p in group if river[p] >= 3
                     and sum(q in group for q in _around(p)) >= 2
                     and _inside(p, ids, pixels))
    current = group.copy()
    while count:
        for _, p in corners:
            if p not in current:
                continue
            adjacent = [q for q in _around(p) if q in current]
            if len(adjacent) != 2 or min(river[q] for q in adjacent) < 3:
                continue
            a, b = adjacent
            opposite = a[0] + b[0] - p[0], a[1] + b[1] - p[1]
            if opposite == p or opposite not in current or river[opposite] < 3:
                continue
            current.remove(p)
            count -= 1
            break
        else:
            return set()  # no partial edits to an unresolved system
    return group - current


def _bridge(source, river, ids, pixels):
    # Join a detached green source (alone or with one blue pixel) to an
    # unbranched, unmarked river fragment in this same province. A single
    # missing pixel must suffice and it must touch exactly the two ends.
    head = _system(source, river)
    if len(head) > 2:
        return
    tip = next(iter(head - {source}), source)
    for gap in _around(tip):
        if gap in river or not _inside(gap, ids, pixels):
            continue
        others = [q for q in _around(gap) if q in river and q != tip]
        if len(others) != 1 or others[0] in head:
            continue
        end = others[0]
        tail = _system(end, river)
        if len(head) + len(tail) < 3 or sum(q in tail for q in _around(end)) > 1:
            continue
        if any(river[p] < 3 or sum(q in tail for q in _around(p)) > 2 for p in tail):
            continue
        if all(ids[y, x] == ids[source[1], source[0]] for x, y in head | tail):
            return gap, river[end]


def apply(mercator: Path, mod: Path, ids) -> None:
    path = mod / "map/rivers.bmp"
    pixels = np.array(Image.open(path))
    original = np.asarray(Image.open(mercator / "map/rivers.bmp"))
    if pixels.shape != ids.shape or np.any((original < 254) & (original != pixels)):
        raise ValueError("Unexpected river layout before inland repairs")
    river = {(int(x), int(y)): int(pixels[y, x]) for y, x in zip(*np.nonzero(pixels < 254))}
    visited = set()
    corners = set()
    for point in LOOPS:
        if point not in visited and point in river:
            group = _system(point, river)
            visited.update(group)
            corners.update(_loops(group, river, ids, pixels))
    for x, y in corners:
        pixels[y, x] = 254
        del river[x, y]
    joined = 0
    for source in [p for p, value in river.items() if value == 0]:
        fix = _bridge(source, river, ids, pixels)
        if fix:
            (x, y), width = fix
            pixels[y, x] = river[x, y] = width
            joined += 1
    _write_layer(path, pixels)
    print(f"River repairs inside provinces: {len(corners)} redundant corners, "
          f"{joined} one-pixel source connections", flush=True)
