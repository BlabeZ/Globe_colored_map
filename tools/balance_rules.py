"""Use EU4's own rules. Take only projection-dependent coordinates from the reference."""
import hashlib
from pathlib import Path
import re
from shutil import copyfile

import numpy as np
from PIL import Image

from balance_map import sets

CONTROL = r"\bcontrol\s*=\s*\{[^}]*\}"
CANALS = r"\bcanal_definition\s*=\s*\{[^}]*\}"
OVERRIDE = r"\bterrain_override\s*=\s*\{([^}]*)\}"
TRADENODES = Path("common/tradenodes/00_tradenodes.txt")
TERRAIN = Path(__file__).with_name("terrain_1375.txt")


def plain(text):
    return re.sub(r"#.*", "", text)


def replace_blocks(source, reference, pattern, n):
    blocks = re.findall(pattern, reference)
    if len(blocks) != n or len(re.findall(pattern, source)) != n:
        raise ValueError(f"Expected {n} occurrences of {pattern}")
    donors = iter(blocks)
    return re.sub(pattern, lambda m: next(donors), source)


def trade_rules(game, mercator):
    original = (game/TRADENODES).read_text("latin1")
    projected = (mercator/TRADENODES).read_text("latin1")

    def routes(text):
        # Check node order, location, outgoing names and paths before pairing curves.
        text = re.sub(r"\bmembers\s*=\s*\{[^}]*\}", "", plain(text))
        return re.sub(r"\s+", "", re.sub(CONTROL, "", text))

    if routes(original) != routes(projected):
        raise ValueError("Trade routes changed, cannot pair projected control coordinates")
    return replace_blocks(original, projected, CONTROL, 159)


def connections(game, mercator):
    original, reference = [(p/"map/adjacencies.csv").read_text("latin1").splitlines()
                           for p in (game, mercator)]
    if len(original) != 112 or len(original) != len(reference):
        raise ValueError("Review new crossing table")
    out = [original[0]]
    for a, b in zip(original[1:-1], reference[1:-1]):
        u, v = a.split(";"), b.split(";")
        if u[:4] != v[:4]:
            raise ValueError(f"Special connection changed: {u[:4]} vs {v[:4]}")
        u[4:8] = v[4:8]
        out.append(";".join(u))
    return "\n".join(out + [original[-1], ""])


def terrain_reference():
    """Province terrain observed in a vanilla 1444 start, before moving any coast."""
    rows = re.findall(r"(\w+) = \{ ([\d ]+) \}", TERRAIN.read_text("ascii"))
    return {k: set(map(int, v.split())) for k, v in rows}


def terrain_rules(game, original):
    # The unlabelled provinces depend on terrain.bmp, tree coverage and coastlines.
    # Record the final classification, including vanilla's resolution of duplicates.
    observed = terrain_reference()
    types = sets(game, "default.map")
    land = (set(np.unique(original)) - types["lakes"] - types["sea_starts"]
            - sets(game, "climate.txt")["impassable"])
    if set.union(*observed.values()) != land or sum(map(len, observed.values())) != 3272:
        raise ValueError("Terrain observation does not cover this version's playable land")
    src = (game/"map/terrain.txt").read_text("latin1")
    # In the vanilla graphics 17 denotes inland sea. Mercator instead marks
    # all sea as 15 and reserves 17 for lakes. Restore the vanilla assignment
    # without converting real seas into lake provinces.
    with Image.open(game/"map/terrain.bmp") as im:
        marked = np.asarray(im) == 17
    counts = np.bincount(original.ravel())
    inland = np.bincount(original[marked], minlength=len(counts))
    observed["inland_ocean"] = {i for i in types["sea_starts"] if inland[i] * 2 > counts[i]}
    for cat, ids in observed.items():
        block = re.search(r"(?ms)^\t" + cat + r"\s*=\s*\{.*?^\t\}", src)
        if not block:
            raise ValueError(f"Missing terrain category {cat}")
        match = re.search(OVERRIDE, block[0])
        if not match:
            raise ValueError(f"No override for {cat}")
        ids.update(set(map(int, re.findall(r"\b\d+\b", plain(match[1])))) - land)
        groups = sorted(ids)
        lines = ["\t\t\t" + " ".join(map(str, groups[i:i+16])) for i in range(0, len(groups), 16)]
        start, end = block.start() + match.start(1), block.start() + match.end(1)
        src = src[:start] + "\n" + "\n".join(lines) + "\n\t\t" + src[end:]
    return src


def check_game(game):
    expected = {
        "map/provinces.bmp": "40348545baf1886009eb46d8ffba0a76684061e44faa64ec788c756ce607e5c8",
        "map/terrain.txt": "26100dfca9ffe6d27fc12d8792c49bbb22d372032cf98e4e6984f8815da78e96",
        "map/terrain.bmp": "516b52ef99567666e6a9966bc20b9bb2c40d4e6c98b22f50698a8f6f7a30a054",
        "map/trees.bmp": "b67c97490c675d0e0a3d804386542cbca14afc3038a09221eb21bbf908cbe652",
    }
    for path, digest in expected.items():
        if hashlib.sha256((game/path).read_bytes()).hexdigest() != digest:
            raise ValueError(f"Recheck EU4 terrain and boundaries after update to {path}")


def check_inputs(game, mercator):
    check_game(game)
    if hashlib.sha256((mercator/"map/provinces.bmp").read_bytes()).hexdigest() != (
            "ea362141b66ce2a761aa2db3af4fbfb5a761194b9613d12b4c8f1b87ff23ba9a"):
        raise ValueError("Recheck projection and coastline corrections for updated reference")
    if len(sets(mercator, "default.map")["lakes"]) != 132:
        raise ValueError("Expected Mercator 1.1.0 lake identifiers")


def apply(game, mercator, mod, original):
    # Do not ship any alternate province histories, names, areas, colonial regions
    # or trade companies. EU4 resolves those directly from the player's base game.
    src, ref, dst = (p/"map" for p in (game, mercator, mod))
    dst.mkdir(parents=True, exist_ok=True)
    default = (src/"default.map").read_text("latin1")
    projected = (ref/"default.map").read_text("latin1")
    default = replace_blocks(default, projected, CANALS, 3)
    for key in ("width", "height"):
        pattern = rf"(?m)^{key}\s*=\s*\d+"
        default = replace_blocks(default, projected, pattern, 1)
    climate = replace_blocks((src/"climate.txt").read_text("latin1"),
                             (ref/"climate.txt").read_text("latin1"),
                             r"equator_y_on_province_image\s*=\s*\d+", 1)
    copyfile(src/"definition.csv", dst/"definition.csv")
    (dst/"default.map").write_text(default, encoding="latin1")
    (dst/"climate.txt").write_text(climate, encoding="latin1")
    (dst/"terrain.txt").write_text(terrain_rules(game, original), encoding="latin1")
    (dst/"adjacencies.csv").write_text(connections(game, mercator), encoding="latin1")
    (mod/TRADENODES).parent.mkdir(parents=True, exist_ok=True)
    (mod/TRADENODES).write_text(trade_rules(game, mercator), encoding="latin1")
