"""Pack Moon and Sun surface fields into unused BC3 blocks of the five atlases."""
from pathlib import Path

import numpy as np
from PIL import Image

from caesar_style import _once, _span
from seasonal_atlas import SEASONS, encode_blocks

# Mips 0..2 contain the province/camera lookup. At mip 3 the chart ends
# at x=704 and the Earth band starts at y=256. Keep a four-texel gutter
# at every level for bilinear filtering over the folded sphere edges.
X, Y, SIZE = 768, 32, 192
LEVELS = range(3, 6)
PAD = 4
SOURCES = """Lunar albedo adapted from the 2025 CGI Moon Kit (lroc_color_2k.jpg).
Credit: NASA's Scientific Visualization Studio, Ernie Wright. LRO / LROC / LOLA.
https://svs.gsfc.nasa.gov/4720/
The mod maps luminance onto the Moon, with adjusted contrast and simulated lighting.
Solar granulation and spots are generated for the mod and do not depict a specific date.
"""


def _atlases(mod):
    yield mod/"gfx/interface/aether/menu_earth_compat.dds"
    for season in SEASONS:
        yield mod/f"map/terrain/colormap_{season}.dds"


def _region(path, level, mode="r"):
    scale = 1 << (level - 3)
    x, y, side = X//scale - PAD, Y//scale - PAD, SIZE//scale + 2*PAD
    if x <= (5632 >> level) + 4 or x+side > (8192 >> level)-4 or y < 0 or y+side > (2048 >> level):
        raise ValueError("Body tile overlaps Earth or atlas wrap")
    offset = 128 + sum((8192 >> i)*(4096 >> i) for i in range(level))
    blocks = np.memmap(path, "u1", mode, offset=offset, shape=(1024 >> level, 2048 >> level, 16))
    return blocks[y//4:(y+side)//4, x//4:(x+side)//4]


def _normals(side):
    # Inverse of CMG_BodyUV. The centre looks towards the Earth (+Z).
    axis = (np.arange(side) + .5) * (2/side) - 1
    x, y = np.meshgrid(axis, -axis)
    z = 1 - abs(x) - abs(y)
    n = np.stack((x + np.sign(x)*np.minimum(z, 0),
                  y + np.sign(y)*np.minimum(z, 0), z))
    return n / np.linalg.norm(n, axis=0)


def _lunar(n):
    # NASA SVS CGI Moon Kit, LROC WAC, sRGB, 0 degrees in the middle.
    with Image.open(Path(__file__).with_name("assets")/"lroc_color_2k.jpg") as data:
        albedo = np.asarray(data.convert("L"), dtype=float)
    h, w = albedo.shape
    x, y, z = n
    col = ((.5 + np.arctan2(x, z)/(2*np.pi))*w).astype(int) % w
    row = np.minimum(((.5 - np.arcsin(y)/np.pi)*h).astype(int), h-1)
    return (albedo[row, col] - 103) / 124


def _solar(n):
    # Sample a warped volume on the sphere so the filaments continue
    # over the poles. A fixed seed keeps all seasons and rebuilds in sync.
    rng = np.random.default_rng(340)

    def noise(points, frequency):
        grid = rng.standard_normal((64, 64, 64))
        p = points * frequency
        cell = np.floor(p).astype(int)
        t = p - cell
        t = t*t*(3 - 2*t)
        value = 0
        for corner in np.ndindex(2, 2, 2):
            bits = np.array(corner)[:, None, None]
            value += grid[tuple((cell + bits) % 64)] * np.prod(np.where(bits, t, 1-t), axis=0)
        return value

    flow = n + .055 * np.stack([noise(n, 5) for _ in range(3)])
    field = noise(flow, 9)
    light = (.48 + .11*noise(flow, 3) + .16*field + .18*np.exp(-30*field**2)
             + .19*noise(flow, 23) + .19*noise(n, 50))
    # Paired umbrae, penumbrae and small bright active regions.
    for lon, lat, radius in ((-26, 17, .054), (-21, 15, .027), (35, -23, .037),
                             (112, 14, .044), (-155, -17, .048), (-149, -15, .025)):
        a, b = np.radians((lon, lat))
        centre = (np.sin(a)*np.cos(b), np.sin(b), np.cos(a)*np.cos(b))
        d2 = 2*(1 - np.einsum("i,ijk->jk", centre, n)) / radius**2
        light += .13*np.exp(-d2/12) - .38*np.exp(-d2/2) - .65*np.exp(-d2/.5)
    return light


def _tile(data, side):
    # Crossing an outer edge reverses the other coordinate on the back.
    values = Image.fromarray(np.rint(255*np.clip(data, 0, 1)).astype("u1"))
    core = np.asarray(values.resize((side, side), Image.Resampling.LANCZOS))
    padded = np.pad(core, PAD, mode="symmetric")
    padded[:PAD] = padded[:PAD, ::-1]
    padded[-PAD:] = padded[-PAD:, ::-1]
    padded[:, :PAD] = padded[::-1, :PAD]
    padded[:, -PAD:] = padded[::-1, -PAD:]
    return Image.fromarray(padded)


def _surfaces():
    n = _normals(2*SIZE)
    sun, moon = _solar(n), _lunar(n)
    for level in LEVELS:
        side = SIZE >> (level-3)
        # BC3 stores alpha independently, with finer gradation for the Moon.
        raw = encode_blocks(_tile(sun, side), _tile(moon, side))
        yield level, np.frombuffer(raw, "u1").reshape((side+2*PAD)//4, -1, 16)


def check(mod):
    fx = mod/"gfx/FX"
    for shader, call in (
        ("aether_menu.shader", "CMG_Photosphere(MapTexture,"),
        ("aether_menu_intro.shader", "CMG_Photosphere(MapTexture,"),
        ("pdxmap.shader", "AG_CompositeMoon(TerrainColorTint,"),
        ("aether_moon_scene.fxh", "CMG_BodySample(atlas,localNormal,pixelSpan,facing).a"),
        ("aether_sun_scene.fxh", "CMG_Photosphere(atlas,hitNormal,"),
    ):
        if call not in (fx/shader).read_text("latin1"):
            raise ValueError(f"Missing orbital texture binding in {shader}")
    menu, *seasons = _atlases(mod)
    for level in LEVELS:
        blocks = _region(menu, level)
        for path in seasons:
            if not np.array_equal(blocks, _region(path, level)):
                raise ValueError(f"Different orbital texture in {path}, mip {level}")
        side = blocks.shape[0]*4
        rgba = Image.frombytes("RGBA", (side, side), blocks.tobytes(), "bcn", (3, "DXT5"))
        fields = np.asarray(rgba)[PAD:-PAD, PAD:-PAD, (1, 3)]
        if np.any(fields.std(axis=(0, 1)) < 20) or abs(np.corrcoef(fields.reshape(-1, 2).T)[0, 1]) > .8:
            raise ValueError(f"Missing or duplicated Sun/Moon channel in mip {level}")
    print("Sun and Moon textures verified across menu and four seasons, mips 3-5")


_SHARED = """// Physical atlas padding, outside the wrapped geographic chart.
float2 CMG_BodyUV(float3 n)
{
    n /= max(dot(abs(n),float3(1,1,1)),0.00001f);
    if (n.z<0.0f)
        n.xy=(1.0f-abs(n.yx))*(step(float2(0,0),n.xy)*2.0f-1.0f);
    return (float2(864,128)+n.xy*float2(96,-96))/float2(1024,512);
}

// Use the ray footprint rather than discontinuous derivatives across folds.
float4 CMG_BodySample(in sampler2D atlas,float3 n,float pixelSpan,float facing)
{
    float footprint=40.0f*pixelSpan/max(0.4f,facing);
    float lod=3.0f+min(2.0f,log2(max(1.0f,footprint)));
    return tex2Dlod(atlas,float4(CMG_BodyUV(n),0.0f,lod));
}

float3 CMG_Photosphere(in sampler2D atlas,float3 n,float pixelSpan,float facing)
{
    float heat=CMG_BodySample(atlas,n,pixelSpan,facing).g;
    float3 gold=lerp(float3(1.0f,0.46f,0.10f),float3(1.0f,0.97f,0.72f),heat);
    float umbra=0.55f+0.45f*smoothstep(0.0f,0.24f,heat);
    return gold*umbra*lerp(float3(0.95f,0.67f,0.45f),float3(1,1,1),sqrt(facing));
}

"""

_MOON = """    float facing=saturate(dot(surfaceNormal,-rayDirection));
    float pixelSpan=(originFootprint+angularFootprint*abs(hitDistance))/moonRadius;
    float rock=CMG_BodySample(atlas,localNormal,pixelSpan,facing).a;
    float diffuse=saturate(dot(surfaceNormal,normalize(towardSun)));
    float3 earthshine=float3(0.15f,0.18f,0.23f);
    float3 light=lerp(earthshine,float3(1.0f,0.98f,0.93f),sqrt(diffuse));
    float3 color=(0.30f+0.76f*rock)*light*(0.86f+0.14f*facing);
"""


def _shaders(fx):
    # Border and map-name passes share the geometry but bind no atlas.
    # Thread the sampler from the two GUI entry points and the terrain pass.
    def patch(name, replacements):
        path = fx/name
        text = path.read_bytes().decode("latin1")
        nl = "\r\n" if "\r\n" in text else "\n"
        text = text.replace("\r\n", "\n")
        for before, after in replacements:
            if isinstance(before, tuple):
                before = _span(text, *before)
            text = _once(text, before, after)
        path.write_bytes(text.replace("\n", nl).encode("latin1"))

    patch("aether_moon_scene.fxh", [
        ("Procedural, sampler-free lunar disc", "Textured lunar disc"),
        ("Tidal-lock the procedural markings", "Tidal-lock the lunar surface"),
        (("// A soft, bowl-shaped crater", "float4 AG_MoonRay("), _SHARED),
        ("float4 AG_MoonRay(", "float4 AG_MoonRay(in sampler2D atlas,"),
        ("float angularFootprint=0.0f;", "float angularFootprint=0.0f,originFootprint=0.0f;"),
        ("    angularFootprint=max(", "    originFootprint=max(length(ddx(rayOrigin)),length(ddy(rayOrigin)));\n    angularFootprint=max("),
        (("    // Broad, subdued lunar maria.", "    return float4( color, coverage );"), _MOON),
    ])
    patch("aether_sun_scene.fxh", [
        ("float4 AG_SunRay(", "float4 AG_SunRay(in sampler2D atlas,"),
        ("    float3 offset=rayOrigin-sunCenter;", """    float angularFootprint=0.0f;
#ifdef PIXEL_SHADER
    angularFootprint=max(length(ddx(rayDirection)),length(ddy(rayDirection)));
#endif
    float3 offset=rayOrigin-sunCenter;"""),
        (("    float3 discColor=lerp(", "    float3 color=lerp(haloColor"),
         "    float3 discColor=CMG_Photosphere(atlas,hitNormal,angularFootprint*along/sunRadius,viewFacing);\n"),
    ])
    for name in ("aether_menu.shader", "aether_menu_intro.shader"):
        patch(name, [
            ("    float disc = 1.0f - smoothstep(0.96f, 1.04f, q);",
             "    float pixelSpan=abs(ddx(p.x))/0.045f;\n            if (q>2.15f) return float3(0,0,0);\n"
             "            float disc = 1.0f - smoothstep(0.96f, 1.04f, q);"),
            (("            float3 body = lerp(", "            float3 corona=lerp("),
             "            float3 body = CMG_Photosphere(MapTexture,float3(coronaCoord,mu),pixelSpan,mu);\n"),
            ("body * disc * (0.88f + 0.12f*mu)", "body * disc"),
            ("original procedural lunar body", "textured lunar body"),
            ("AG_MoonRay(float3(p,", "AG_MoonRay(MapTexture,float3(p,"),
        ])
    moon = ("AG_MoonRay(vCamPos,", "AG_MoonRay(atlas,vCamPos,")
    compose = ("AG_CompositeOrbitalBodies(color,", "AG_CompositeOrbitalBodies(atlas,color,")
    patch("aether_orbit.fxh", [
        ("AG_CompositeOrbitalBodies(float3", "AG_CompositeOrbitalBodies(in sampler2D atlas,float3"),
        ("AG_BaseCompositeMoon(float3", "AG_BaseCompositeMoon(in sampler2D atlas,float3"),
        ("AG_SunRay(vCamPos,", "AG_SunRay(atlas,vCamPos,"), moon, compose,
    ])
    patch("aether_scene020.fxh", [
        ("AG_CompositeMoon(float3", "AG_CompositeMoon(in sampler2D atlas,float3"),
        ("AG_BaseCompositeMoon(color,", "AG_BaseCompositeMoon(atlas,color,"), moon, compose,
    ])
    patch("pdxmap.shader", [
        ("AG_CompositeMoon(surface.rgb,", "AG_CompositeMoon(TerrainColorTint,surface.rgb,"),
    ])


def apply(mod):
    _shaders(mod/"gfx/FX")
    with (mod/"GEOGRAPHY_SOURCES.txt").open("ab") as credits:
        credits.write(("\n"+SOURCES).encode("ascii"))
    for level, data in _surfaces():
        for path in _atlases(mod):
            dst = _region(path, level, "r+")
            dst[:] = data
            dst.flush()
