"""Lossless province lookup in the unused columns of the seasonal BC3 atlases.

Level 0 holds one local palette per 4 x 4 tile. Its shared RGB565 word is
a base address and its 16 alpha selectors encode local indices 0..5. Level
1 holds the camera field, level 2 the vanilla pixel addresses. Spacing on
both sides separates data blocks from all longitude seam samples.
"""
from pathlib import Path

import numpy as np
from PIL import Image

import visual_focus
import visual_lookup
from seasonal_atlas import SEASONS

TILES = 426*1408
FIRST = 1416
COLUMNS = 624
ENTRIES = 158*256
LAYOUT = [(0, FIRST, 962, COLUMNS), (1, 736, 512, 256), (2, 353, 256, 158)]


def region(path, level, mode="r"):
    _, start, rows, width = LAYOUT[level]
    offset = 128 + sum((8192 >> i)*(4096 >> i) for i in range(level))
    blocks = np.memmap(path, dtype="u1", offset=offset, mode=mode,
                       shape=(1024 >> level, 2048 >> level, 16))
    return blocks[:rows, start:start+width]


def solid(rgb, alpha):
    word = rgb.astype(np.uint64)
    data = np.zeros((*rgb.shape, 2), "<u8")
    data[..., 0] = alpha
    data[..., 1] = word * 65537
    return data.view("u1")


def pack(lookup, shift):
    # Encode the type in the parity of the vanilla anchor column. Moving a
    # single step left stays in the verified inscribed square.
    r, g, b, a = np.moveaxis(lookup.astype(np.int32), 2, 0)
    x, z = 32*r + b//8, 8*g + b%8
    x -= (x & 1) != (a == 255)
    code = np.where(a == 0, 0xffffff, ((x >> 8) << 19) | (z << 8) | (x & 255))
    if np.any(a[:56]) or np.any(a[1760:]):
        raise ValueError("Review polar extent")
    tiles = code[56:1760].reshape(426,4,1408,4).transpose(0,2,1,3).reshape(-1,16)
    ordered = np.sort(tiles, axis=1)
    first = np.ones_like(ordered, bool)
    first[:, 1:] = ordered[:, 1:] != ordered[:, :-1]
    sizes = first.sum(axis=1)
    if sizes.max() > 6:
        raise ValueError("A geographic tile needs more than six local entries")
    words = np.full((len(tiles), 6), -1, np.int32)
    words[np.arange(6) < sizes[:, None]] = ordered[first]
    palettes, keys = np.unique(words, axis=0, return_inverse=True)
    keys = keys.reshape(-1)
    present = palettes >= 0
    table = palettes[present]
    if len(table) > ENTRIES:
        raise ValueError("Province address book too large")
    bases = np.cumsum(present.sum(axis=1)) - present.sum(axis=1)
    selectors = np.zeros_like(tiles, dtype=np.uint8)
    for i in range(1,6):
        selectors[tiles == words[:,i,None]] = (2,3,4,5,1)[i-1]
    # BC3 with endpoints 0 and 255 produces 0,51,102,153,204,255 exactly.
    raw = np.full(962*COLUMNS, 0, dtype="<u8")
    raw[:len(tiles)] = (selectors.astype(np.uint64) @
                         (np.uint64(1) << np.arange(16,64,3,dtype=np.uint64))) | 0xff00
    rgb = np.zeros_like(raw)
    rgb[:len(tiles)] = bases[keys]*65537
    pages = np.stack((raw, rgb), axis=1).view("u1").reshape(962,COLUMNS,16)
    table = np.pad(table, (0, ENTRIES-len(table)), constant_values=0xffffff).reshape(256,158)
    dx, dy = visual_focus.encode(shift).transpose(2,1,0)
    camera = solid(dx*32+(dy >> 8), dy & 255)
    print(f"BC3: {len(tiles)} tiles, {len(palettes)} palettes, {present.sum()} entries")
    return pages, camera, solid(table >> 8, table & 255)


def unpack(mod):
    # Check the exact data read by the shader across all four seasons.
    paths = [mod/"map/terrain"/f"colormap_{season}.dds" for season in SEASONS]
    regions = [np.array(region(paths[0], i)) for i in range(3)]
    for path in paths[1:]:
        for i, data in enumerate(regions):
            if not np.array_equal(data, region(path, i)):
                raise ValueError(f"Seasonal lookup mismatch in {path} level {i}")
    pages, camera, table = regions
    def decode(data, alpha):
        size = (data.shape[1]*4, data.shape[0]*4)
        image = Image.frombytes("RGBA", size, data.tobytes(), "bcn", (3,"DXT5"))
        values = np.asarray(image).astype(np.int32)
        return (values*(31,63,31,alpha) + 127)//255

    def words(blocks):
        values = decode(blocks,255)[2::4,2::4]
        return (values @ (524288,8192,256,1)).astype(np.int32)

    # Decode with a BC3 implementation independent of the writer, reproducing
    # the shader's rounding and the palette address of every mip-zero texel.
    addresses = np.empty(pages.shape[:2]+(16,),np.int32)
    for start in range(0,len(pages),16):
        values = decode(pages[start:start+16],5)
        offset = values @ (2048,32,1,1)
        addresses[start:start+16] = offset.reshape(-1,4,COLUMNS,4).transpose(0,2,1,3).reshape(-1,COLUMNS,16)
    word = words(table).reshape(-1)[addresses.reshape(-1,16)[:TILES]]
    code = np.full((2048,5632), 0xffffff, dtype=np.int32)
    code[56:1760] = word.reshape(426,1408,4,4).transpose(0,2,1,3).reshape(1704,5632)
    field = words(camera).T
    shift = np.stack(((field >> 13)/65536.-0.046875, (field & 8191)/32768.-0.125), axis=2)
    return code, shift


def apply(game: Path, balanced: Path, mod: Path):
    data = pack(visual_lookup.make(game, balanced), visual_focus.make(game, balanced))
    for season in SEASONS:
        path = mod/"map/terrain"/f"colormap_{season}.dds"
        for level, blocks in enumerate(data):
            dst = region(path, level, "r+")
            dst[:] = blocks
            dst.flush()
