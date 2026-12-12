"""Combine native Caesar terrain with the calibrated 0.2.0 orbital textures.

Both images span 5632 logical columns. Their X coordinates intentionally
differ: the near layer uses EU4's province grid, the distant layer uses the
0.2.0 chart (-167.5 degrees at column zero). Keep the latter in phase with
the polar caps, cloud mask, packed sky globe and menu. Conversion between
the two coordinate systems belongs in the renderer, not in this atlas.
"""

import re
from pathlib import Path
from shutil import copyfile
import struct

import numpy as np
from PIL import Image

from seasonal_atlas import BAND, SEASONS, STORAGE_WIDTH, WIDTH, encode_blocks


def _read_dds(path, width, height, levels, fourcc):
    data = path.read_bytes()
    block_size = 8 if fourcc == b"DXT1" else 16
    size = 128 + sum(
        max(1, ((width >> level) + 3) // 4)
        * max(1, ((height >> level) + 3) // 4) * block_size
        for level in range(levels)
    )
    if (len(data) != size or data[:4] != b"DDS " or data[84:88] != fourcc
            or struct.unpack_from("<II", data, 12) != (height, width)
            or struct.unpack_from("<I", data, 28)[0] != levels):
        raise ValueError(f"Unexpected texture layout: {path}")
    return data


def _upper_rgb(native, atlas):
    # BC2 (Caesar) and BC3 (globe) store different alpha in their first
    # eight bytes, but the second eight encode RGB identically. Replacing
    # just the RGB words avoids a second compression pass over either map.
    src_pos = dst_pos = 128
    for level in range(10):  # AG_ATLAS_MAX_LOD = 9. Higher mips share bands.
        width, height = WIDTH >> level, BAND >> level
        rows = height // 4
        src_cols, dst_cols = (width + 3) // 4, (STORAGE_WIDTH >> level) // 4
        src = np.frombuffer(native, "<u8", rows * src_cols * 2, src_pos).reshape(rows, src_cols, 2)
        dst = np.frombuffer(atlas, "<u8", rows * dst_cols * 2, dst_pos).reshape(rows, dst_cols, 2)
        full = width // 4
        dst[:, :full, 1] = src[:, :full, 1]
        if width % 4 == 0:
            # Wrap logical neighbours on each side of the unused columns.
            left = (dst_cols - full) // 2
            right = dst_cols - full - left
            dst[:, full:full + left, 1] = src[:, :left, 1]
            dst[:, -right:, 1] = src[:, -right:, 1]
        else:
            # Only the 22x8 and 11x4 mips cut through a compression block.
            # Re-encode just these boundary blocks and their wrap padding.
            tile = Image.frombytes("RGBA", (width, height), src.tobytes(), "bcn", (2, "DXT3"))
            pad = dst_cols * 4 - width
            indices = np.r_[0:width, 0:pad // 2, width - (pad - pad // 2):width]
            rgb = Image.fromarray(np.asarray(tile)[:, indices, :3])
            blocks = encode_blocks(rgb, Image.new("L", rgb.size, 255))
            dst[:, full:, 1] = np.frombuffer(blocks, "<u8").reshape(dst.shape)[:, full:, 1]
        src_pos += src.nbytes
        dst_pos += 2 * dst.nbytes


def apply(game: Path, caesar: Path, globe: Path, balanced: Path, output: Path):
    """Write the visual-only textures into a fresh staged mod directory."""
    if output.resolve() in {p.resolve() for p in (game, caesar, globe, balanced)}:
        raise ValueError("A separate output directory is required for the visual atlas")
    dimensions = (game / "map/default.map").read_text(encoding="latin1")
    sizes = dict(re.findall(r"(?m)^\s*(width|height)\s*=\s*(\d+)", dimensions))
    if sizes != {"width": str(WIDTH), "height": str(BAND)}:
        raise ValueError("Atlas requires the native 5632 x 2048 EU4 world")
    descriptor = (balanced / "descriptor.mod").read_text(encoding="utf-8-sig")
    if not re.search(r'(?m)^version\s*=\s*"0\.2\.0"\s*$', descriptor):
        raise ValueError("The geographic source must be the calibrated 0.2.0 build")
    sampling = (globe / "gfx/FX/aether_sampling.fxh").read_text(encoding="utf-8-sig")
    if "#define AG_ATLAS_MAX_LOD 9.0f" not in sampling:
        raise ValueError("Check sampling levels against the current True Globe shaders")

    terrain = Path("map/terrain")
    (output / terrain).mkdir(parents=True, exist_ok=True)
    for season in SEASONS:
        rel = terrain / f"colormap_{season}.dds"
        native = _read_dds(caesar / rel, WIDTH, BAND, 13, b"DXT3")
        atlas = bytearray(_read_dds(balanced / rel, STORAGE_WIDTH, 2 * BAND, 14, b"DXT5"))
        _upper_rgb(native, atlas)
        (output / rel).write_bytes(atlas)

    water = terrain / "colormap_water.dds"
    (output / water).write_bytes(_read_dds(caesar / water, WIDTH // 2, BAND // 2, 12, b"DXT1"))
    for rel in (terrain / "reflection.dds", Path("gfx/interface/aether/menu_earth_compat.dds")):
        (output / rel).parent.mkdir(parents=True, exist_ok=True)
        copyfile(balanced / rel, output / rel)
