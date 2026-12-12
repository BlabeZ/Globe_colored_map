"""Build the standalone vanilla-balance globe from EU4 and the three local Workshop items."""
import argparse
from pathlib import Path
import re
from shutil import copyfile
from tempfile import TemporaryDirectory

NAME = "caesar_mercator_globe"
DESCRIPTOR = '''version="0.2.0"
tags={
    "Map"
    "Graphics"
}
name="Caesar Mercator Globe - Vanilla Balance | 凯撒墨卡托地球仪·原版平衡版"
supported_version="1.37.*"
'''
VISUAL_PARENTS = (("3468161156", "1.0.0"), ("3823562528", "1.2.5"))
PARENTS = VISUAL_PARENTS + (("3829497134", "1.1.0"),)
GAME_DIRS = {"gfx", "map", "music", "interface", "geography_licenses"}
PROJECTED_MAP = {
    "ambient_object.txt", "lakes", "terrain", "trees.bmp", "world_normal.bmp",
    "kiel_canal_river.bmp", "suez_canal_river.bmp", "panama_canal_river.bmp",
    "minimap_base.bmp", "heightmap.bmp", "terrain.bmp", "rivers.bmp",
}


def workshop_sources(steamapps, parents):
    workshop = steamapps / "workshop/content/236850"
    for item, version in parents:
        folder = workshop / item
        desc = (folder / "descriptor.mod").read_text(encoding="utf-8-sig")
        if not re.search(rf'(?m)^version="{re.escape(version)}"\s*$', desc):
            raise ValueError(f"Review changed Workshop input {item} (expected version {version})")
        yield folder


def copy_inputs(caesar, globe, mercator, output):
    for source in (caesar, globe, mercator):
        for file in source.rglob("*"):
            if not file.is_file():
                continue
            rel = file.relative_to(source)
            frontend = source == mercator and rel.as_posix() == "common/defines/zz_mercator_coordinates.lua"
            if rel.parts[0] not in GAME_DIRS and rel.name != "GEOGRAPHY_SOURCES.txt" and not frontend:
                continue
            if source == mercator and rel.parts[0] == "map" and rel.parts[1] not in PROJECTED_MAP:
                continue
            if file.suffix.lower() == ".tmp" or file.name.startswith("-"):
                continue
            if source == mercator and rel.parts[:2] == ("gfx", "FX") and (globe / rel).is_file():
                continue  # geometry from True Globe, Mercator shader changes are merged later
            dest = output / rel
            dest.parent.mkdir(exist_ok=True, parents=True)
            copyfile(file, dest)


def main():
    import balance_map
    import balance_rules
    import verify_balance
    import caesar_style
    import globe_projection
    import seasonal_atlas
    import terrain_colors

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--steamapps", type=Path, default=Path("E:/Steam/steamapps"))
    parser.add_argument("--output", type=Path, default=Path(__file__).resolve().parents[1]/"本地模组",
                        help="New directory for the launcher descriptor and mod folder")
    args = parser.parse_args()
    game = args.steamapps / "common/Europa Universalis IV"
    out = args.output.resolve()
    if out.exists():
        parser.error(f"Output already exists. Choose a new directory with --output: {out}")
    caesar, globe, mercator = workshop_sources(args.steamapps, PARENTS)
    if not (game/"map/terrain").is_dir():
        parser.error(f"EU4 game map missing: {game}")
    balance_rules.check_inputs(game, mercator)
    out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=out.parent, prefix=".eu4-build-") as temp:
        # Only publish a complete build. Keep all downloaded originals read-only.
        stage = Path(temp)/"result"
        mod = stage/NAME
        print("Combining map, interface and art assets", flush=True)
        copy_inputs(caesar, globe, mercator, mod)
        print("Restoring EU4 provinces, terrains, ports and routes", flush=True)
        balance_map.apply(game, mercator, mod)
        verify_balance.check(game, mod)
        print("Adapting globe projection and Caesar materials", flush=True)
        caesar_style.apply(globe, caesar, mercator, mod)
        globe_projection.apply(globe, mercator, mod)
        print("Building Mercator paper and water textures", flush=True)
        terrain_colors.apply(game, caesar, mod, mod)
        print("Packing native terrain, globe, menu and sky textures", flush=True)
        seasonal_atlas.apply(globe, mod, mod)
        (mod/"descriptor.mod").write_text(DESCRIPTOR, encoding="utf-8")
        (stage/f"{NAME}.mod").write_text(DESCRIPTOR + f'path="mod/{NAME}"\n', encoding="utf-8")
        stage.rename(out)
    print(f"Built {out / NAME}")


if __name__ == "__main__":
    main()
