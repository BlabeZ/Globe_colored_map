"""Read back the shipping lookup, compare it to both EU4 maps, guard file scope."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image

import globe_projection as geo
from balance_map import read_ids, sets
import visual_focus
import visual_blocks


def check(game, balanced, mod):
    for p in mod.rglob("*"):
        if not p.is_file():
            continue
        rel = p.relative_to(mod)
        if (rel.parts[0] == "geography_licenses" or
                (rel.parent.as_posix() == "gfx/FX" and rel.suffix in {".shader", ".fxh"}) or
                rel.as_posix() in {"descriptor.mod", "GEOGRAPHY_SOURCES.txt",
                                    "gfx/interface/aether/menu_earth_compat.dds",
                                    "interface/aether_menu.gfx", "interface/frontend.gui",
                                    "interface/assets/mapitems.gfx"}):
            continue
        if rel.parts[:2] == ("map","terrain") and p.suffix.lower() in (".bmp",".dds",".tga"):
            continue
        raise ValueError(f"Not a rendering file: {rel}")
    desc = (mod/"descriptor.mod").read_text("utf-8-sig")
    outer = mod.with_suffix(".mod").read_text("utf-8-sig")
    if ("replace_path" in desc or "dependencies" in desc or
            outer != desc + f'path="mod/{mod.name}"\n'):
        raise ValueError("Unexpected path replacement, dependency or mod location")
    print("Renderer files only. The outer descriptor loads this mod without dependencies.")
    original = read_ids(game)
    reference = read_ids(balanced)
    terrain = np.array(Image.open(balanced/"map/terrain.bmp"))
    config = sets(game,"default.map")
    water = list(config["sea_starts"] | config["lakes"])
    pixels, shift = visual_blocks.unpack(mod)
    registered = set()
    valid_count = 0
    cols = ((np.arange(5632)+0.5)*(3840/5632)).astype(int)
    for start in range(0,2048,64):
        packed = pixels[start:start+64]
        keep = packed != 0xffffff
        x = ((packed >> 19) << 8) | (packed & 255)
        z = (packed >> 8) & 2047
        a = np.where(x%2,255,128)
        if np.any(x[keep]>=5632) or np.any(z[keep]>=2048):
            raise ValueError("Out of bounds colour sample")
        ids = original[2047-z[keep],x[keep]]
        lat = (0.5-(np.arange(start,start+64)+0.5)/2048)*180
        rows = np.floor(2816-np.array([geo.latitude_to_z(float(d)) for d in lat])).astype(int)
        inside = (rows>=0) & (rows<2816)
        index = np.ix_(np.clip(rows,0,2815),cols)
        expected = reference[index]
        wet = np.isin(terrain[index],(15,17))
        active = inside[:,None] & (wet == np.isin(expected,water))
        if (not np.array_equal(keep,active) or not np.array_equal(ids,expected[keep]) or
                not np.array_equal(a[keep],np.where(wet[keep],128,255))):
            raise ValueError(f"Incorrect province, land or ocean mask in band {start}")
        registered.update(np.unique(ids))
        valid_count += ids.size
    if registered != set(np.unique(original)) or len(registered)!=3925:
        raise ValueError("Province missing on globe")
    print(f"Vanilla renderer: {len(registered)} IDs, {valid_count} valid pixels, no mismatches")
    visual_focus._check_grid(shift)
    keys, towns, _ = visual_focus._anchors(game, balanced)
    uv = np.column_stack((towns[:,0], 0.5 - (80 - towns[:,1]*140)/180))
    uv += visual_focus._sample(shift, visual_focus._taps(towns))
    packed = pixels[(uv[:,1]*2048).astype(int), (uv[:,0]*5632).astype(int) % 5632]
    cols = ((packed >> 19) << 8) | (packed & 255)
    if np.any(cols >= 5632) or not np.array_equal(original[2047-((packed >> 8) & 2047),cols],keys):
        raise ValueError("A province town maps to a different province at handoff")
    print(f"All {len(keys)} town centres tracked at the handoff in the decoded texture")
    for name in ("summer","spring","winter","autumn"):
        rel = "map/terrain/colormap_"+name+".dds"
        with (mod/rel).open("rb") as sample, (balanced/rel).open("rb") as base:
            if sample.read(128) != base.read(128):
                raise ValueError(f"Changed atlas header {name}")
            for level in range(10):
                count = (8192>>level)*(2048>>level)
                sample.seek(count,1)
                base.seek(count,1)
                geo_width = min((5632>>level)+4,8192>>level) if level < 3 else (8192>>level)
                def bands(f):
                    return np.frombuffer(f.read(count), "u1").reshape(-1,(8192>>level)*4)[:, :geo_width*4]
                if not np.array_equal(bands(sample),bands(base)):
                    raise ValueError(f"Changed world chart {name} {level}")
    print("Camera grid and seam OK. Four geographic atlas bands identical to v0.2")


if __name__=="__main__":
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game", type=Path, default=Path("E:/Steam/steamapps/common/Europa Universalis IV"))
    parser.add_argument("--balanced", type=Path, default=root/"本地模组/caesar_mercator_globe")
    parser.add_argument("--mod", type=Path, default=root/"原版机制版/caesar_visual_globe")
    args = parser.parse_args()
    check(args.game,args.balanced,args.mod)
