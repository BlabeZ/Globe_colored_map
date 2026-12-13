"""Build v0.3, a renderer only. Gameplay remains in vanilla EU4."""
import argparse
import filecmp
import hashlib
from pathlib import Path
from shutil import copyfile
from tempfile import TemporaryDirectory

import visual_blocks
import visual_atlas
import visual_bodies
import visual_menu
import visual_shaders
from balance_rules import check_game
from build import VISUAL_PARENTS, workshop_sources

ROOT = Path(__file__).resolve().parents[1]
NAME = "caesar_visual_globe"
DESC = '''version="0.3.6"
tags={
    "Graphics"
}
name="Caesar Globe - Vanilla Mechanics | 凯撒地球仪·原版机制版"
picture="thumbnail.png"
supported_version="1.37.*"
'''


def art_files(game, caesar, globe, balanced, out):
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
            # The atlas and shader passes write these from their own inputs.
            if rel.name.startswith("colormap_") or rel.name in (
                    "reflection.dds", "menu_earth_compat.dds", "aether_globe.fxh", "aether_materials.fxh"):
                continue
            # EU4 supplies an identical texture at the same virtual path.
            if (rel.parts[:2] == ("map", "terrain") and (game/rel).is_file()
                    and filecmp.cmp(path, game/rel, shallow=False)):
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
    caesar, globe = workshop_sources(steamapps, VISUAL_PARENTS)
    check_game(game)
    # v0.3 samples the calibrated v0.2 province grid, never raw Workshop IDs.
    if hashlib.sha256((balanced/"map/provinces.bmp").read_bytes()).hexdigest() != (
            "8f8b2ee54e3695c2d5c138bc885ec310aaa5fba4707db12a48d59f9e9feb618c"):
        raise ValueError("Review the calibrated 0.2.0 province grid before rebuilding")
    if output.exists():
        raise FileExistsError(f"Choose a new export folder: {output}")
    output.parent.mkdir(exist_ok=True, parents=True)
    with TemporaryDirectory(dir=output.parent, prefix=".visual-") as staging:
        bundle = Path(staging)/"bundle"
        mod = bundle/NAME
        art_files(game, caesar, globe, balanced, mod)
        visual_atlas.apply(game, caesar, globe, balanced, mod)
        visual_blocks.apply(game, balanced, mod)
        visual_bodies.apply(mod)
        visual_menu.apply(mod)
        copyfile(ROOT/"工坊素材/0.3.6/thumbnail.png", mod/"thumbnail.png")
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
