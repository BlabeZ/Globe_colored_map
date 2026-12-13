"""Read back the shipping lookup, compare it to both EU4 maps, guard file scope."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image

import globe_projection as geo
from balance_map import read_ids, sets
import visual_focus
import visual_blocks
import visual_bodies
import visual_menu
import visual_names


def check_names(mod, towns, displacement):
    """Measure name placement against the shipped chart, in native map units."""
    shader = (mod/"gfx/FX/mapname.shader").read_text("latin1")
    if (visual_names._fit_code() not in shader or "AG_DetailVisibility()" in shader
            or "vPos.xyz = CMG_NamePosition(vPos.xyz);" not in shader):
        raise ValueError("Missing globe label projection or names still follow the detail fade")
    if visual_names._MASK not in shader or visual_names._INK not in shader:
        raise ValueError("Rebuild mapname.shader with the current globe font and outline masks")

    # CPU equivalent of CMG_NameShift. A common longitudinal offset cancels
    # when rendering relative to the focus. Latitude has no such freedom.
    def smooth(u):
        t = np.clip(u, 0, 1)
        return t*t*(3 - 2*t)

    x, y = towns.T
    west = smooth((x-.003-.075*y)*11) * smooth((.458-x)*12)
    h = y-.35
    poly = np.column_stack((np.ones_like(h), h, h*h, h*h*h))
    trend = np.column_stack((poly, poly*west[:, None])) @ np.array(visual_names._TREND)
    regions = np.array(visual_names._REGIONS)
    delta = (towns[:, None, :] - regions[:, :2]) / regions[:, 2:4]
    fit = trend + np.exp2(-np.sum(delta**2, axis=2)) @ regions[:, 4:]
    target = displacement * (5632, -2048*180/140) + (188, 0)
    error = np.linalg.norm(fit - target, axis=1)
    median, p95, worst = np.percentile(error, [50, 95, 100])
    if not (median < 2.5 and p95 < 7 and worst < 32):
        raise ValueError("Review the label projection against the current geography")
    print(f"Label offset fit in map units: median {median:.2f}, p95 {p95:.2f}, max {worst:.2f}")


def check(game, balanced, mod):
    for p in mod.rglob("*"):
        if not p.is_file():
            continue
        rel = p.relative_to(mod)
        if (rel.parts[0] == "geography_licenses" or
                (rel.parent.as_posix() == "gfx/FX" and rel.suffix in {".shader", ".fxh"}) or
                rel.as_posix() in {"descriptor.mod", "thumbnail.png", "GEOGRAPHY_SOURCES.txt",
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
    cover = mod/"thumbnail.png"
    if desc.splitlines().count('picture="thumbnail.png"') != 1 or cover.stat().st_size >= 1_000_000:
        raise ValueError("Check the cover reference and thumbnail file size")
    with Image.open(cover) as preview:
        if preview.format != "PNG" or preview.width != preview.height:
            raise ValueError("Expected a square PNG thumbnail")
        preview.verify()
    visual_bodies.check(mod)
    visual_menu.check(mod)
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
    displacement = visual_focus._sample(shift, visual_focus._taps(towns))
    check_names(mod, towns, displacement)
    uv += displacement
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
