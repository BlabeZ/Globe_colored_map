"""Place Caesar's paper and water colours on the playable Mercator coastlines."""

import hashlib
import re
import shutil
import struct
from io import BytesIO
from pathlib import Path

import numpy as np
from PIL import Image


SEASONS = ("summer", "autumn", "winter", "spring")


def _land_mask(root: Path) -> Image.Image:
    """Use province membership so islands and elevated inland lakes match gameplay."""
    folder = root / "map"
    config = re.sub(r"#.*", "", (folder / "default.map").read_text("latin1"))
    water_ids = set()
    for key in ("sea_starts", "lakes"):
        block = re.search(rf"\b{key}\s*=\s*\{{([^}}]+)\}}", config)
        if not block:
            raise ValueError(f"Missing {key} in {folder / 'default.map'}")
        water_ids.update(map(int, block.group(1).split()))
    colors = np.full((256, 256, 256), 255, dtype=np.uint8)
    for line in (folder / "definition.csv").read_text("latin1").splitlines():
        cells = line.split(";")
        if cells[0].strip().isdigit() and int(cells[0]) in water_ids:
            colors[tuple(map(int, cells[1:4]))] = 0
    with Image.open(folder / "provinces.bmp") as im:
        rgb = np.asarray(im.convert("RGB"))
    return Image.fromarray(colors[rgb[..., 0], rgb[..., 1], rgb[..., 2]])


def _paper_patch(paper: Image.Image, mask: Image.Image, land: bool) -> np.ndarray:
    """Extract the largest pure square without borrowing a coastline or an island."""
    # Each coarse cell qualifies only when every input pixel qualifies.
    cell = 16
    usable = np.asarray(mask) == (255 if land else 0)
    rows, cols = usable.shape[0] // cell, usable.shape[1] // cell
    solid = usable[:rows * cell, :cols * cell].reshape(rows, cell, cols, cell).all(axis=(1, 3))
    previous = np.zeros(cols + 1, dtype=int)
    size = 0
    for y, row in enumerate(solid, 1):
        current = np.zeros_like(previous)
        for x in np.flatnonzero(row) + 1:
            current[x] = 1 + min(current[x - 1], previous[x], previous[x - 1])
        best = int(current.argmax())
        if current[best] > size:
            size, right, bottom = current[best], best, y
        previous = current
    if size < 5:
        raise ValueError("Could not find clean interior paper in the Caesar colour map")
    # Trim one cell to remove the painted shoreline fringe around the original coast.
    box = ((right - size + 1) * cell, (bottom - size + 1) * cell,
           (right - 1) * cell, (bottom - 1) * cell)
    return np.asarray(paper.crop(box)).astype(np.float32)


def _seamless_paper(tile: np.ndarray, size: tuple) -> Image.Image:
    # Blend overlapping strips; texture and its horizontal wrap meet continuously.
    for axis in (0, 1):
        strip = np.swapaxes(tile, 0, axis)
        overlap = strip.shape[0] // 5
        t = (0.5 - 0.5 * np.cos(np.linspace(0, np.pi, overlap)))[:, None, None]
        strip[:overlap] = strip[-overlap:] * (1 - t) + strip[:overlap] * t
        tile = np.swapaxes(strip[:-overlap], 0, axis)
    width, height = size
    tile = np.rint(tile).astype(np.uint8)
    # Caesar's textures are full map resolution, the Mercator colour map is half-size.
    scaled = Image.fromarray(tile).resize(
        (max(1, tile.shape[1] // 2), max(1, tile.shape[0] // 2)), Image.Resampling.LANCZOS
    )
    repeats = max(1, round(width / scaled.width))
    long_row = Image.new("RGB", (scaled.width * repeats, scaled.height))
    for i in range(repeats):
        long_row.paste(scaled, (i * scaled.width, 0))
    long_row = long_row.resize((width, scaled.height), Image.Resampling.BILINEAR)
    result = Image.new("RGB", size)
    for y in range(0, height, long_row.height):
        result.paste(long_row, (0, y))
    return result


def _position_rows(root: Path, map_height: int) -> dict:
    text = (root / "map/positions.txt").read_text("latin1")
    coordinates = re.findall(r"(?m)^\s*(\d+)\s*=\s*\{\s*position\s*=\s*\{\s*"
                             r"([\d.]+)\s+([\d.]+)", text)
    return {int(i): 1 - float(y) / map_height for i, x, y in coordinates
            if float(x) > 0 and 0 < float(y) < map_height}


def _latitude_rows(game: Path, mercator: Path, old_height: int, new_height: int, rows: int):
    """Locate matching painted latitude bands using shared province positions."""
    old = _position_rows(game, old_height)
    new = _position_rows(mercator, new_height)
    common = sorted(old.keys() & new.keys())
    source = np.array([old[i] for i in common])
    target = np.array([new[i] for i in common])
    fit_x, fit_y = [], []
    for center in np.arange(0.0125, 1, 0.025):
        selected = abs(target - center) < 0.0125
        if np.count_nonzero(selected) >= 6:
            fit_x.append(np.median(target[selected]))
            fit_y.append(np.median(source[selected]))
    if len(fit_x) < 3:
        raise ValueError("Insufficient shared positions to register the water colour bands")
    image_y = (np.arange(rows) + 0.5) / rows
    return np.interp(image_y, fit_x, np.maximum.accumulate(fit_y))


def _water_map(game: Path, caesar: Path, mercator: Path, land: Image.Image, target_land: Image.Image):
    size = target_land.size
    with Image.open(caesar / "map/terrain/colormap_water.dds") as im:
        rgb = np.asarray(im.convert("RGB"))
        source_size = im.size
    original_land = np.asarray(land.resize(source_size, Image.Resampling.BOX))
    with Image.open(game / "map/heightmap.bmp") as im:
        old_height = im.height
        src_depth = np.asarray(im.resize(source_size, Image.Resampling.BOX))
    with Image.open(mercator / "map/heightmap.bmp") as im:
        new_height = im.height
        dst_depth = np.asarray(im.resize(size, Image.Resampling.BOX))

    # Bin actual Caesar ocean colours by water depth and north/south position.
    # Smooth interpolation across these bins transfers its bathymetric shading to
    # Mercator's own continental shelves, even where the source continents moved.
    # EU4's ocean surface is at heightmap byte 95. Elevated lake beds would
    # otherwise skew the coastal colour in latitude bands with only a few lakes.
    bands, levels = 28, 48
    table = np.zeros((bands, levels, 3))
    inland = np.zeros((bands, 3))
    depth_bins = np.minimum(src_depth // 2, levels - 1)
    for b, indices in enumerate(np.array_split(np.arange(source_size[1]), bands)):
        sl = slice(indices[0], indices[-1] + 1)
        selected = (original_land[sl] < 8) & (src_depth[sl] <= 95)
        mainland = rgb[sl][original_land[sl] > 247]
        if not mainland.size:
            raise ValueError("No reference land colours in a Caesar latitude band")
        inland[b] = np.median(mainland, axis=0)
        keys = depth_bins[sl][selected]
        count = np.bincount(keys, minlength=levels)
        populated = count >= 8
        if not populated.any():
            raise ValueError("No reference sea colours in a Caesar latitude band")
        for c in range(3):
            sums = np.bincount(keys, weights=rgb[sl, :, c][selected], minlength=levels)
            table[b, :, c] = np.interp(np.arange(levels), np.flatnonzero(populated),
                                       sums[populated] / count[populated])
    y = _latitude_rows(game, mercator, old_height, new_height, size[1])
    y = np.clip(y * bands - 0.5, 0, bands - 1)[:, None]
    z = np.clip((dst_depth.astype(np.float32) - 0.5) / 2, 0, levels - 1)
    y0, z0 = y.astype(int), z.astype(int)
    y1, z1 = np.minimum(y0 + 1, bands - 1), np.minimum(z0 + 1, levels - 1)
    fy, fz = (y - y0)[..., None], (z - z0)[..., None]
    a = table[y0, z0] * (1 - fz) + table[y0, z1] * fz
    b = table[y1, z0] * (1 - fz) + table[y1, z1] * fz
    ocean = Image.fromarray(np.rint(a * (1 - fy) + b * fy).astype(np.uint8))
    submerged = np.rint(inland[y0] * (1 - fy) + inland[y1] * fy).astype(np.uint8)
    land_underlay = Image.fromarray(submerged).resize(size, Image.Resampling.NEAREST)
    return Image.composite(land_underlay, ocean, target_land)


def _save_bc1(image: Image.Image, path: Path):
    """Write a legacy DXT1 DDS including all mip levels down to 1×1."""
    width, height = image.size
    mip_count = max(width, height).bit_length()
    with path.open("wb") as stream:
        for level in range(mip_count):
            data = BytesIO()
            image.save(data, format="DDS", pixel_format="DXT1")
            block = data.getvalue()
            if level == 0:
                header = bytearray(block[:128])
                struct.pack_into("<I", header, 8, 0xA1007)   # LINEARSIZE, MIPMAPCOUNT
                struct.pack_into("<I", header, 20, len(block) - 128)
                struct.pack_into("<I", header, 28, mip_count)
                struct.pack_into("<I", header, 108, 0x401008)  # TEXTURE, COMPLEX, MIPMAP
                stream.write(header)
            stream.write(block[128:])
            if level + 1 < mip_count:
                image = image.resize((max(1, image.width // 2), max(1, image.height // 2)),
                                     Image.Resampling.BOX)


def apply(game: Path, caesar: Path, mercator: Path, output: Path):
    """Generate ordinary Mercator-layout seasonal/water DDS before globe atlas packing."""
    folder = Path("map/terrain")
    target = output / folder
    target.mkdir(parents=True, exist_ok=True)
    source_land = _land_mask(game)
    with Image.open(mercator / folder / "colormap_summer.dds") as im:
        size = im.size
    # Unnavigable polar ice is covered by vanilla impassable IDs, but the
    # coast, paper and ocean colours follow the physical land mask.
    with Image.open(output / "map/terrain.bmp") as image:
        solid = ~np.isin(np.asarray(image), (15, 17))
    target_land = Image.fromarray(solid.astype(np.uint8) * 255).resize(size, Image.Resampling.BOX)
    completed = {}
    for season in SEASONS:
        name = f"colormap_{season}.dds"
        reference = caesar / folder / name
        with reference.open("rb") as stream:
            digest = hashlib.sha256()
            for chunk in iter(lambda: stream.read(1 << 20), b""):
                digest.update(chunk)
        key = digest.digest()
        if key in completed:
            shutil.copyfile(completed[key], target / name)
            continue
        with Image.open(reference) as im:
            paper = im.convert("RGB")
        mask = source_land.resize(paper.size, Image.Resampling.BOX)
        land = _seamless_paper(_paper_patch(paper, mask, True), size)
        water = _seamless_paper(_paper_patch(paper, mask, False), size)
        _save_bc1(Image.composite(land, water, target_land), target / name)
        completed[key] = target / name
    _save_bc1(_water_map(game, caesar, mercator, source_land, target_land), target / "colormap_water.dds")
