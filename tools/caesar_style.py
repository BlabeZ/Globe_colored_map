"""Port material changes into True Globe's shader passes without replacing its projection."""

from pathlib import Path
import re


def _once(text, before, after):
    if text.count(before) != 1:
        raise ValueError(f"Shader changed upstream; expected one occurrence of {before!r}")
    return text.replace(before, after, 1)


def _lines(target, source, *prefixes):
    """Transfer complete statements in pass order. The shader files retain their own geometry."""
    for prefix in prefixes:
        pattern = re.compile(r"^[ \t]*" + re.escape(prefix) + r"[^\n]*", re.MULTILINE)
        donor = pattern.findall(source)
        matches = list(pattern.finditer(target))
        if not matches or len(matches) != len(donor):
            raise ValueError(f"Incompatible shader passes for {prefix!r}")
        for match, line in reversed(list(zip(matches, donor))):
            target = target[:match.start()] + line + target[match.end():]
    return target


def _span(text, start, stop):
    first = text.index(start)
    return text[first:text.index(stop, first + len(start))]


def _transfer(target, source, start, stop):
    return _once(target, _span(target, start, stop), _span(source, start, stop))


def _pdxmap(target, style, mercator):
    target = _lines(target, style, "static const float3 GREYIFY")
    target = _once(target, "return 0.5f * log2( d );", "return 0.6f * log2( d );")
    target = _lines(target, style, "vTileRepeat *= 0.", "float4 vMask = tex2D( OccupationMask",
                    "vOut = CalculateMapLighting( vTerrainDiffuseSample.rgb")
    target = _lines(target, mercator, "float2 vTileRepeat = Input.uv2")
    # The upper atlas holds Caesar's pale paper, including its water regions.
    # The lower atlas is the one containing the actual Mercator shelf colours.
    # Use it for the shallow bed visible through the transparent shore pixels.
    bed = _span(target, "float3 normal = normalize( tex2D( HeightNormal,Input.uv2", "\n\t\t}")
    target = _once(target, bed, """float latitude = AG_ChartLatitude(Input.prepos.z);
            float2 uv = float2(frac(Input.prepos.x / MAP_SIZE_X), 0.75f - latitude / (2.0f * AG_PI));
            float4 bed = AG_StorageSample(TerrainColorTint, uv);
            float relief = saturate(tex2D(HeightNormal, Input.uv2).b);
            return float4(bed.rgb * (0.93f + 0.07f * relief), 1.0f);""")
    # The lower atlas now includes the transformed water colormap. Do not recolour
    # its coast or overwrite it with procedural ocean colour during the handoff.
    target = _once(target, _span(target, "        color=lerp(color,AG_OceanAlbedo(flat),",
                                 "        color*=materialContour;"), "")

    # The engine's DX9 pixel shaders have tight register and instruction budgets.
    # Reuse True Globe's screen-space owner gradient in place of the style mod's
    # 24 extra bilinear province lookups. This also follows the projected border.
    helper = """float3 CaesarPoliticalColor(float3 terrain, float3 owner, float edge)
{
    float ratio = lerp(0.1f, 0.5f, saturate(vCamPos.y / 7200.0f));
    float3 desaturated = lerp(terrain, dot(terrain, GREYIFY).xxx, ratio);
    float3 fill = lerp(desaturated, owner, ratio);
    return lerp(fill, owner * (0.85f - ratio), edge);
}

"""
    target = _once(target, "float3 calculate_secondary( ", helper + "float3 calculate_secondary( ")
    old = _span(target, "\t\t\t\tfloat2 vBlend = ", "\t\t\t\tvOut = calculate_secondary(")
    target = _once(target, old, """                float3 gradient = abs(ddx(vColorMapSample.rgb)) + abs(ddy(vColorMapSample.rgb));
                float edge = smoothstep(0.015f, 0.10f, max(gradient.r, max(gradient.g, gradient.b)));
                vOut = CaesarPoliticalColor(vTerrainDiffuseSample.rgb, vColorMapSample.rgb, edge);
                vOut = CalculateMapLighting(vOut, vHeightNormalSample) * 1.32f;
""")
    target = _once(target, "vOut = calculate_secondary( Input.uv, vOut, Input.prepos.xz );",
                   "vOut = calculate_secondary( Input.uv, vOut, Input.prepos.xz ) * 1.32f;")
    target = _once(target, "vHeightNormalSample = CalcNormalForLighting(",
                   "vFoWColor *= 0.55f;\n                vHeightNormalSample = CalcNormalForLighting(")
    old = _span(target, "            float luma = dot(color", "            // Owner colour transitions")
    target = _once(target, old, "")
    target = _once(target, "materialContour=1.0-0.30*ownerEdge*political*knownLand;",
                   "color = lerp(color, CaesarPoliticalColor(color, province.rgb, ownerEdge) * 1.32f, political * knownLand);")
    # Secondary colours encode occupation and sea-zone IDs. Look up the actual
    # province once instead of interpolating its encoded colours eight times.
    old = _span(target, "            color = lerp(color,calculate_secondary(mapUV", "            float regionMix =")
    target = _once(target, old, """            float4 region = GetProvinceColor(mapUV, IndirectionMap, ProvinceColorMap, ProvinceColorMapSize, 1);
            float stripe = tex2D(OccupationMask, flat.xz / 11.0f).a;
            color = lerp(color, region.rgb, saturate(stripe * region.a) * knownLand);
""")
    target = _once(target, "region.rgb*0.65,regionMix", "region.rgb,regionMix*0.05f")
    return target


def _water(target, style, mercator):
    for sampler in ("WaterNormal", "WaterNoise", "IceDiffuse", "IceNormal"):
        start = f"\t\t{sampler} ="
        target = _transfer(target, mercator, start, "\n\t\t}")
    # Keep the engine's point lookup for identifier textures, especially sea zones.
    sea, marker, lake = target.partition("MainCode PixelShaderLake")
    style_sea, _, style_lake = style.partition(marker)
    merc_sea, _, merc_lake = mercator.partition(marker)
    passes = []
    for water, donor, cartography in ((sea, style_sea, merc_sea), (lake, style_lake, merc_lake)):
        start, stop = "float3 CalcWaterNormal(", "float4 main( VS_OUTPUT_WATER"
        water = _transfer(water, donor, start, stop)
        map_scale = next(line for line in cartography.splitlines() if "uv *= float2( MAP_SIZE_X" in line)
        water = _once(water, "\t\t\tfloat vScaleUV =", map_scale + "\n\t\t\tfloat vScaleUV =")
        # Caesar uses a black reflection cubemap. Its original 80-97% reflection
        # and 1.578x summed weights wash out the map against Globe's bright sky.
        # Keep colour, refraction and reflection weights summing to one. Reserve
        # the strongest reflections for grazing angles and a small solar glint.
        old_fresnel = _span(water, "float fresnelBias =", "float3 H =")
        water = _once(water, old_fresnel, """float grazing = 1.0f - saturate(dot(-vEyeDir, normalize(normal)));
            float fresnel = (0.035f + 0.12f * grazing * grazing) * (1.0f - vIceFade);
            """)
        mix = _span(water, "refractiveColor = lerp( refractiveColor", "float vFoW = GetFoW(")
        water = _once(water, mix, """float3 base = lerp(waterColor.rgb, refractiveColor, 0.12f * (1.0f - vIceFade));
            float3 outColor = lerp(base, reflectiveColor, fresnel);
            """)
        water = _once(water, "float vSpecMultiplier = 3.0f;", "float vSpecMultiplier = 0.10f;")
        water = _once(water, "waterColor.rgb=AG_NativeOceanTint(waterColor.rgb,Input.pos);", "")
        # HeightTexture is engine-padded. The generated WaterColor DDS and the
        # province indirection map each span the actual map, with opposite V.
        water = _once(water, "if( ( TI - 0.99f )", """float2 waterUV = Input.uv / float2(MAP_POW2_X, MAP_POW2_Y);
            if( ( TI - 0.99f )""")
        water = _once(water, "tex2D(WaterColor,Input.uv)", "tex2D(WaterColor,waterUV)")
        water = _once(water, "vTIColor.rgb,AG_OceanAlbedo(Input.pos)",
                      "vTIColor.rgb,tex2D(WaterColor,waterUV).rgb")
        water = _once(water, ",AG_OceanAlbedo(Input.pos),AG_MaterialAmount()", ",waterColor.rgb,AG_MaterialAmount()")
        passes.append(water)
    sea, lake = passes
    sea = _once(sea, "float2 flippedUV = Input.uv;", "float2 flippedUV = waterUV;")
    sea = _once(sea, "saturate( vSample.a )", "saturate( vSample.a * 0.05f )")
    lake = _lines(lake, merc_lake, "float waterHeight = Input.pos.y -")
    lake = _once(lake, "waterHeight = ( 0.9f - waterHeight ) * 1.2f;",
                 "waterHeight = ( 0.9f - waterHeight ) * 1.2f;\n            clip(0.9999f - waterHeight);")
    return sea + marker + lake


def _border(target, style, mercator):
    target = _lines(target, style, "pos.y = vClampHeight", "float4 vColor = tex2D( BorderDiffuse",
                    "float4 vData = tex2D( BorderData", "vColor.a *= lerp(", "vColor.rgb = saturate(")
    seam = _span(mercator, "// Reject only stretched connectors", "float4 vFoWColor =")
    return _once(target, "float4 vFoWColor = GetFoWColor(", seam + "float4 vFoWColor = GetFoWColor(")


def apply(globe: Path, caesar: Path, mercator: Path, output: Path):
    """Edit the staged merged mod, after the geographic shader changes are applied."""
    folder = Path("gfx/FX")
    if (globe / folder / "constants.fxh").exists():
        raise ValueError("True Globe now provides its own constants; review before merging")
    if (output / folder / "constants.fxh").read_bytes() != (caesar / folder / "constants.fxh").read_bytes():
        raise ValueError("The staged mod must supply the Caesar lighting and terrain constants")
    simple = {
        "river": ("vBottom = GetOverlay(", "float3 vColor = lerp( vBottom", "float vFoW = GetFoW("),
        "tree": ("float vHeightScaleFactor =", "Out.vShadowProj = mul(", "Out.vSeasonColumn =",
                 "float vNormalFade = saturate(", "float3 vColor = GetOverlay(", "vColor = GetOverlay( vColor, vSeasonColorMap"),
        "strait": ("float4 vColor = tex2D( DiffuseTexture", "vColor.rgb *= v.vColor.rgb"),
        "traderoute": ("Out.vScale = vInfo.y", "float2 vTexCoord = float2("),
    }
    geographic_materials = {"pdxmap": _pdxmap, "pdxwater": _water, "border": _border}
    for name in (*geographic_materials, *simple, "pdxmesh"):
        filename = folder / f"{name}.shader"
        destination = output / filename
        target = destination.read_text("latin1")
        style = (caesar / filename).read_text("latin1")
        if name in geographic_materials:
            result = geographic_materials[name](target, style, (mercator / filename).read_text("latin1"))
        elif name in simple:
            result = _lines(target, style, *simple[name])
        else:
            result = _transfer(target, style, "float4 GetAtlasColor(", "\n\t\tfloat4 main(")
            result = "## " + style.splitlines()[0].removeprefix("## ") + "\n" + result
        with destination.open("w", encoding="latin1", newline="\n") as f:
            f.write(result)
