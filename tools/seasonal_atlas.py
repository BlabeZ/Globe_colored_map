"""Build True Globe's native/planet atlas and replace its sky globe cubemap tile."""
from io import BytesIO
from pathlib import Path
from shutil import copyfile
import struct

import numpy as np
from PIL import Image, ImageChops

import globe_projection as projection
import polar_caps

WIDTH, BAND = 5632, 2048
STORAGE_WIDTH = 8192
SEASONS = ("summer", "spring", "autumn", "winter")
BOX = Image.Resampling.BOX
LINEAR = Image.Resampling.BILINEAR


def encode_blocks(rgb, alpha):
    image = rgb.convert("RGBA")
    image.putalpha(alpha)
    encoded = BytesIO()
    image.save(encoded, "DDS", pixel_format="DXT5")
    return encoded.getvalue()[128:]


def wrap_padding(image):
    # The hardware sampler wraps at 8192. Give both sides of the logical
    # [0,5632) seam their proper neighbours under bilinear filtering.
    padded = Image.new(image.mode, (STORAGE_WIDTH, image.height))
    extra = (STORAGE_WIDTH - WIDTH) // 2
    padded.paste(image)
    padded.paste(image.crop((0, 0, extra, image.height)), (WIDTH, 0))
    padded.paste(image.crop((WIDTH-extra, 0, WIDTH, image.height)), (WIDTH+extra, 0))
    return padded


def write_atlas(path, header, upper, clouds, lower, coverage):
    rgb = Image.new("RGB", (WIDTH, BAND * 2))
    rgb.paste(upper)
    rgb.paste(lower, (0, BAND))
    alpha = Image.new("L", rgb.size)
    alpha.paste(clouds)
    alpha.paste(coverage, (0, BAND))
    rgb, alpha = wrap_padding(rgb), wrap_padding(alpha)
    with path.open("wb") as f:
        f.write(header)
        while True:
            f.write(encode_blocks(rgb, alpha))
            if rgb.size == (1, 1):
                break
            size = (max(1, rgb.width // 2), max(1, rgb.height // 2))
            # Both channels hold independent data. Premultiplying BC3 alpha
            # would turn the sea black and bake cloud silhouettes into land.
            rgb, alpha = rgb.resize(size, BOX), alpha.resize(size, BOX)


def planetary_rows(source, cap, northing):
    """Resample Mercator parallels to equal angular spacing on the sphere."""
    src = np.asarray(source.resize((WIDTH, source.height), LINEAR))
    out = np.array(cap)
    for row, (z_top, z_bottom) in enumerate(zip(northing[:-1], northing[1:])):
        if max(z_top, z_bottom) <= 0 or min(z_top, z_bottom) >= projection.HEIGHT:
            continue
        top, bottom = np.clip(1 - np.array([z_top, z_bottom]) / projection.HEIGHT, 0, 1) * len(src)
        if bottom - top > 1:
            # Area-filter the strongly compressed northern Mercator rows.
            indices = np.arange(int(top), min(int(np.ceil(bottom)), len(src)))
            weights = np.minimum(indices+1, bottom) - np.maximum(indices, top)
            values = np.average(src[indices], axis=0, weights=weights)
        else:
            y = np.clip((top+bottom) / 2 - 0.5, 0, len(src)-1)
            i = int(y)
            values = src[i] * (1 - (y-i)) + src[min(i+1, len(src)-1)] * (y-i)
        out[row] = values.round().astype("uint8")
    return Image.fromarray(out)


def cube_tile(earth, face, side):
    """Inverse of AG_CubeFaceUV. Longitude zero is map column zero."""
    u, v = np.meshgrid((np.arange(side)+0.5) * (2/side) - 1,
                       (np.arange(side)+0.5) * (2/side) - 1)
    one = np.ones_like(u)
    x, y, z = ((one,-v,-u), (-one,-v,u), (u,one,v), (u,-one,-v),
               (u,-v,one), (-u,-v,-one))[face]
    px = (np.arctan2(z,x) / (2*np.pi) * WIDTH - 0.5) % WIDTH
    py = np.clip((0.5 - np.arctan2(y,np.hypot(x,z)) / np.pi) * BAND - 0.5, 0, BAND-1)
    ix, iy = px.astype(int), py.astype(int)
    nx, ny = (ix+1) % WIDTH, np.minimum(iy+1,BAND-1)
    fx, fy = (px-ix)[...,None], (py-iy)[...,None]
    pixels = ((earth[iy,ix]*(1-fx) + earth[iy,nx]*fx)*(1-fy)
              + (earth[ny,ix]*(1-fx) + earth[ny,nx]*fx)*fy)
    return Image.fromarray(pixels.round().astype("uint8"))


def update_sky(path, lower, coverage):
    pixels = np.dstack((np.asarray(lower), np.asarray(coverage)))
    data = bytearray(path.read_bytes())
    if (data[84:88] != b"DXT5" or struct.unpack_from("<II", data, 12) != (2048,2048)
            or struct.unpack_from("<I", data, 112)[0] & 0xfe00 != 0xfe00):
        raise ValueError("Unsupported True Globe reflection cubemap")
    offset = 128
    for face in range(6):
        tile = cube_tile(pixels, face, 1024)
        rgb, alpha = tile.convert("RGB"), tile.getchannel("A")
        for mip in range(12):
            face_side = max(1, 2048 >> mip)
            pitch = max(1, (face_side+3)//4) * 16
            if mip <= 8:  # AG_SamplePackedEarth clamps to 8, where tile size is 4.
                blocks = encode_blocks(rgb, alpha)
                row_size = pitch // 2
                for row in range(len(blocks)//row_size):
                    pos = offset + (face_side//8 + row)*pitch + row_size
                    data[pos:pos+row_size] = blocks[row*row_size:(row+1)*row_size]
                size = (rgb.width//2, rgb.height//2)
                rgb, alpha = rgb.resize(size,BOX), alpha.resize(size,BOX)
            offset += max(1,(face_side+3)//4) * pitch
    if offset != len(data):
        raise ValueError("Incomplete cubemap or unexpected mip count")
    path.write_bytes(data)


def apply(globe: Path, mercator: Path, output: Path):
    terrain = output / "map/terrain"
    water = Image.open(terrain/"colormap_water.dds").convert("RGB")
    # Palette 15 is ocean, 17 covers inland water including high lakes.
    terrain_ids = np.array(Image.open(mercator/"map/terrain.bmp"))
    land = Image.fromarray((~np.isin(terrain_ids, (15,17))).astype("uint8") * 255)
    edges = np.linspace(90, -90, BAND+1).clip(-89.9999, 89.9999)
    northing = [projection.latitude_to_z(float(lat)) for lat in edges]
    # True Globe's exterior polar plate is in geographic longitude (-180..180).
    # Place its antimeridian at the corresponding column of the new map.
    shift = round((projection.GREENWICH_X / projection.WIDTH - 0.5) * WIDTH)
    for season in SEASONS:
        name = f"colormap_{season}.dds"
        path = terrain / name
        stock = globe / "map/terrain" / name
        with stock.open("rb") as f:
            header = f.read(128)
        if (header[84:88] != b"DXT5" or struct.unpack_from("<II",header,12) != (2*BAND,STORAGE_WIDTH)
                or struct.unpack_from("<I",header,28)[0] != 14):
            raise ValueError(f"Unsupported atlas layout: {stock}")
        with Image.open(stock) as atlas:
            clouds = atlas.crop((0,0,WIDTH,BAND)).getchannel("A")
            polar = ImageChops.offset(atlas.crop((0,BAND,WIDTH,BAND*2)), shift, 0)
        with Image.open(path) as texture:
            native = texture.convert("RGB")
        # Compose at the actual province resolution before generating the
        # coverage mips, so shoreline RGB and country-fill alpha coincide.
        ground = Image.composite(native.resize(land.size,LINEAR), water.resize(land.size,LINEAR), land)
        polar = polar_caps.prepare(polar, northing, ground, land, water)
        lower = planetary_rows(ground, polar.convert("RGB"), northing)
        coverage = planetary_rows(land, polar.getchannel("A"), northing)
        write_atlas(path, header, native.resize((WIDTH,BAND),LINEAR), clouds, lower, coverage)
        if season == "summer":
            copyfile(path, output / "gfx/interface/aether/menu_earth_compat.dds")
            update_sky(terrain / "reflection.dds", lower, coverage)
