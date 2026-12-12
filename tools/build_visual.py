"""Build v0.3, a renderer only. Gameplay remains in vanilla EU4."""
import argparse
from pathlib import Path
from shutil import copyfile
from tempfile import TemporaryDirectory

import visual_blocks
import visual_atlas
import visual_shaders
from balance_rules import check_inputs
from build import PARENTS

ROOT = Path(__file__).resolve().parents[1]
NAME = "caesar_visual_globe"
DESC = '''version="0.3.0"
tags={
    "Graphics"
}
name="Caesar Globe - Vanilla Mechanics | 凯撒地球仪·原版机制版"
supported_version="1.37.*"
'''


def art_files(caesar, globe, balanced, out):
    # Whitelist the artwork inherited from the two visual mods, with v0.2's
    # material ports. Do not inherit its custom minimap or frontend coordinates.
    for path in balanced.rglob("*"):
        if not path.is_file():
            continue
        rel = path.relative_to(balanced)
        if rel.parts[0] == "geography_licenses" or rel.name == "GEOGRAPHY_SOURCES.txt":
            pass
        elif rel.parts[0] in ("interface", "gfx") or rel.parts[:2] == ("map", "terrain"):
            if not any((source/rel).is_file() for source in (caesar, globe)):
                continue
            if rel.name.startswith("colormap_") or rel.name in (
                    "reflection.dds", "menu_earth_compat.dds"):
                continue
        else:
            continue
        dest = out/rel
        dest.parent.mkdir(exist_ok=True, parents=True)
        copyfile(path, dest)
    visual_shaders.apply(globe, caesar, out)


def build(steamapps, balanced, output):
    import verify_visual
    game = steamapps/"common/Europa Universalis IV"
    workshop = steamapps/"workshop/content/236850"
    caesar, globe, mercator = (workshop/item for item, _ in PARENTS)
    check_inputs(game, mercator)
    for item, version in PARENTS:
        if f'version="{version}"' not in (workshop/item/"descriptor.mod").read_text("utf-8-sig"):
            raise ValueError(f"Review updated Workshop input {item}")
    if output.exists():
        raise FileExistsError(f"Choose a new export folder: {output}")
    output.parent.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory(dir=output.parent, prefix=".visual-") as staging:
        bundle = Path(staging)/"bundle"
        mod = bundle/NAME
        art_files(caesar, globe, balanced, mod)
        visual_atlas.apply(game, caesar, globe, balanced, mod)
        visual_blocks.apply(game, balanced, mod)
        (mod/"descriptor.mod").write_text(DESC, encoding="utf-8")
        (bundle/f"{NAME}.mod").write_text(DESC + f'path="mod/{NAME}"\n', encoding="utf-8")
        verify_visual.check(game, balanced, mod)
        bundle.rename(output)
    print(f"Built {output/NAME}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--steamapps", type=Path, default=Path("E:/Steam/steamapps"))
    parser.add_argument("--balanced", type=Path, default=ROOT/"本地模组/caesar_mercator_globe")
    parser.add_argument("--output", type=Path, default=ROOT/"原版机制版")
    args = parser.parse_args()
    build(args.steamapps, args.balanced, args.output.resolve())
