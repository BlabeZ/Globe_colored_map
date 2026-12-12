"""Draw the corrected globe while EU4 always simulates the unmodified vanilla map."""
from caesar_style import _once, _span
import visual_edges
import visual_names


# The three data regions are in the unused right margins of BC3 mipmaps.
HELPERS = """
float4 CMG_Bits(float2 cell,float mip)
{
    float4 texel = tex2Dlod(TerrainColorTint,float4(cell,0,mip));
    return floor(texel*float4(31,63,31,255)+0.5f);
}
float2 CMG_Tap(float2 cell)
{
    float2 at = float2(736.0f+clamp(cell.y,0.0f,255.0f),frac(cell.x/512.0f)*512.0f);
    float4 b = CMG_Bits((at+0.5f)/float2(1024,512),1.0f);
    return float2(b.r*64.0f+b.g,b.b*256.0f+b.a);
}
float2 CMG_Displacement(float2 nativeXZ)
{
    float2 p = float2(frac(nativeXZ.x / MAP_SIZE_X), saturate(1.0f - nativeXZ.y / MAP_SIZE_Y));
    float2 q = p*float2(512,256)-0.5f;
    float2 ij = floor(q), t = frac(q);
    float2 a = lerp(CMG_Tap(ij),CMG_Tap(ij+float2(1,0)),t.x);
    float2 b = lerp(CMG_Tap(ij+float2(0,1)),CMG_Tap(ij+1.0f),t.x);
    return lerp(a,b,t.y)/float2(65536,32768) - float2(0.046875f,0.125f);
}

// At handoff keep the focus near its own province. Gradually remove all
// local distortion. At full curvature only a rotation in longitude remains.
float2 CMG_Chart(float3 groundPoint,float latitude)
{
    float2 focus = AG_Focus().xz;
    float2 shift = CMG_Displacement(focus);
    float2 nearby = CMG_Displacement(groundPoint.xz);
    float t = smoothstep(0.0f, 0.86f, AG_Amount());
    float2 uv=float2(groundPoint.x/MAP_SIZE_X, 0.5f - latitude/AG_PI);
    float2 d=lerp(nearby,shift,t);
    d.y*=1.0f-smoothstep(0.35f,1.0f,AG_Amount());
    return float2(frac(uv.x+d.x), saturate(uv.y+d.y));
}

float4 CMG_Province(float2 chart)
{
    float2 cell = min(floor(chart*float2(5632,2048)),float2(5631,2047));
    cell.y=clamp(cell.y-56.0f,0.0f,1703.0f);
    float2 tile = floor(cell*0.25f);
    float index = tile.y*1408.0f+tile.x;
    float row = floor((index+0.5f)/624.0f);
    float2 at = float2(1416.0f+index-624.0f*row,row)*4.0f+cell-tile*4.0f;
    float4 page = tex2Dlod(TerrainColorTint,float4((at+0.5f)/float2(8192,4096),0,0));
    float address = dot(floor(page*float4(31,63,31,5)+0.5f),float4(2048,32,1,1));
    float refRow = floor((address+0.5f)/158.0f);
    float2 cursor = float2(353.0f+address-158.0f*refRow,refRow);
    float4 b = CMG_Bits((cursor+0.5f)/float2(512,256),2.0f);
    float x = b.r*256.0f+b.a;
    return float4(x, b.g*32.0f+b.b, step(x,5631.0f), frac(x*0.5f)*2.0f*step(x,5631.0f));
}

"""


_POLITICAL_FILL = """#ifdef COLOR_SHADER
// Accumulate only a scalar. A neighbour's colour must never tint this side
// of the line. Hidden neighbours cannot reveal a change of ownership.
float CMG_Different(float2 uv, float3 owner)
{
    uv = float2(frac(uv.x), saturate(uv.y));
    float3 d = GetProvinceColor(uv,IndirectionMap,ProvinceColorMap,ProvinceColorMapSize,0).rgb - owner;
    float known = 1.0f-GetTI(tex2D(FoWTexture,uv*float2(FOW_POW2_X,FOW_POW2_Y)));
    return smoothstep(0.0004f,0.0080f,dot(d,d))*known;
}

float CMG_Wash(float2 uv, float3 owner)
{
    // Two rotated crosses give four distances along a straight border.
    // Keep the width in map units so the band stays attached during zoom.
    float2 stepUV = lerp(0.54f,1.0f,smoothstep(160.0f,800.0f,vCamPos.y))
                    /float2(MAP_SIZE_X,MAP_SIZE_Y);
    float2 a=stepUV*float2(1,2), b=stepUV*float2(-2,1);
    float inner=CMG_Different(uv+a,owner)+CMG_Different(uv-a,owner)
               +CMG_Different(uv+b,owner)+CMG_Different(uv-b,owner);
    float2 c=stepUV*float2(3,-5), d=stepUV*float2(5,3);
    float outer=CMG_Different(uv+c,owner)+CMG_Different(uv-c,owner)
               +CMG_Different(uv+d,owner)+CMG_Different(uv-d,owner);
    return min(0.78f, inner*0.23f + outer*0.105f);
}

float3 CaesarPoliticalColor(float3 terrain, float3 owner, float edge)
{
    // Modulate the pigment as well as the paper. Keep hue legible on
    // shadowed slopes and preserve the brightness order of pale countries.
    float overview = smoothstep(220.0f, 860.0f, vCamPos.y);
    float tone = dot(terrain, GREYIFY);
    float relief = clamp(tone-0.50f,-0.14f,0.14f);
    float3 paper = lerp(terrain,tone.xxx,0.56f+0.15f*overview) + 0.48f*relief;
    // A gentle S curve separates neighbouring midtones without clipping
    // the endpoints or assigning fixed colours to particular countries.
    float3 dye = lerp(owner,owner*owner*(3.0f-2.0f*owner),0.58f);
    float3 ink = dye*(1.0f + 0.76f*relief);
    float3 fill = lerp(paper,ink,lerp(0.29f,0.45f,overview));
    return lerp(fill,ink*0.62f + paper*0.06f,edge);
}
#endif

"""


def _map(text, style):
    text = _once(text, _span(text, "float3 CaesarPoliticalColor(", "float3 calculate_secondary("),
                 _POLITICAL_FILL)
    # The atlas already covers the poles. Keep one surface pass and let
    # the caller blend its result with native terrain, including at sea.
    text = _once(text, _span(text, "bool GetFoWAndTI(", "float3 CalcNormalForLighting("), "")
    text = _once(text, _span(text, "float4 AG_UnifiedPoleChart(", "// Continue the same geographic"), "")
    text = _once(text, _span(text, "// Retain the material helper entry", "#endif"), "")
    text = _once(text, _span(text, "float4 AG_SurfacePixel(", "\n{"),
                 HELPERS + visual_edges.NEIGHBOUR + "float4 AG_SurfacePixel(float3 flat, float3 normal, float3 hit)")
    text = _once(text, "AG_SurfacePixel(flat,normal,hit,nativeRGB,1.0f-agBlend)",
                 "AG_SurfacePixel(flat,normal,hit)")
    bed = _span(text, "float latitude = AG_ChartLatitude(Input.prepos.z);", "\n\t\t}")
    text = _once(text, bed, _span(style, "float3 normal = normalize( tex2D( HeightNormal,Input.uv2", "\n\t\t}"))
    # Use one geographic coordinate for surface, coverage and political lookup.
    text = _once(text, _span(text, "    float atlasV = clamp(", "    float4 surface = lerp("),
                 """    float2 chart = CMG_Chart(samplingPosition,latitude);
    latitude = (0.5f-chart.y)*AG_PI;
    float2 atlasUV = float2(chart.x,0.5f+chart.y*0.5f);
""")
    text = _once(text, _span(text, "    // Approximate anisotropic longitude", "    float frozen="),
                 "    float land=saturate(surface.a);\n")
    text = _once(text, "1.0f-actualLand", "1.0f-land")
    text = _once(text, _span(text, "    // Ice brightness is already", "    float3 sun=AG_SunDirection();"),
                 visual_edges.POLITICAL)
    text = _once(text, "AG_GeographicDaylight(AG_SamplingPosition(flat,normal))",
                 "AG_GeographicDaylight(samplingPosition)")
    text = _once(text, "AG_SurfaceWithWeather(color,normal,hit,relief,weather,sun)",
                 "AG_SurfaceWithWeather(color,normal,hit,1.0f,weather,sun)")
    # During the flat handoff the water pass still covers the seabed. Draw
    # the geographic surface behind it so fading water reveals the new coast
    # rather than clipping the seabed or exposing an unpainted background.
    text = _once(text, "float agBlend=AG_MaterialAmount();",
                 """float agBlend=AG_MaterialAmount();
        #ifndef MAP_IGNORE_CLIP_HEIGHT
            if (agBlend>0.0f && Input.prepos.y+TERRAIN_WATER_CLIP_HEIGHT<WATER_HEIGHT)
                agBlend=1.0f;
        #endif""")
    # The game still draws the sharp centre line. Add a broader wash below it.
    # Apply exposure before the secondary pass to leave occupation stripes alone.
    text = _once(text, _span(text, "float3 gradient = abs(ddx(vColorMapSample.rgb))",
                             "vOut = calculate_secondary( Input.uv, vOut, Input.prepos.xz )"),
                 """float edge = CMG_Wash(Input.uv,vColorMapSample.rgb);
                float grain = tex2D(FoWDiffuse,(Input.prepos.xz+0.5f)/184.0f).r-0.5f;
                float3 ground = vTerrainDiffuseSample.rgb + 0.058f*grain;
                vOut = CaesarPoliticalColor(ground,vColorMapSample.rgb,edge);
                // Keep the short ramp linear to fit the DX9 register budget.
                float exposure = 1.09f+0.20f*saturate((560.0f-vCamPos.y)/280.0f);
                vOut = CalculateMapLighting(vOut,vHeightNormalSample)*exposure;
                """)
    return text


def _water(text):
    # The Caesar water map is half size and BC1-compressed. Its 4x4 blocks
    # span a dozen screen pixels at the opening camera. Filter the pigment
    # only, keeping coast coverage, winter ice and sea zones at full detail.
    marker = "float3 AG_NativeSeaWeather("
    text = _once(text, marker, """#ifdef PIXEL_SHADER
float4 CMG_WaterPigment(in sampler2D pigment, float2 uv)
{
    float2 tap = float2(1.8f,1.8f)/float2(2816.0f,1024.0f);
    float2 crossTap = float2(tap.x,-tap.y);
    float4 a = tex2Dlod(pigment,float4(uv+tap,0,1.30f));
    float4 b = tex2Dlod(pigment,float4(uv-tap,0,1.30f));
    float4 c = tex2Dlod(pigment,float4(uv+crossTap,0,1.30f));
    float4 d = tex2Dlod(pigment,float4(uv-crossTap,0,1.30f));
    float4 water = (a+b+c+d)*0.25f;
    // Cool slate offshore, a lighter and less saturated shelf at the coast.
    float depthTone = dot(water.rgb,float3(0.20f,0.68f,0.12f));
    water.rgb = lerp(water.rgb,depthTone.xxx,0.33f)*0.55f + float3(0.055f,0.100f,0.122f);
    water.rgb += (tex2D(FoWDiffuse,uv*float2(24.0f,9.0f)).r-0.5f)*0.025f;
    return water;
}
#endif

""" + marker)
    # Cover both the early unexplored return and the normal sea/lake paths.
    for old, new, count in (
        ("tex2D(WaterColor,waterUV)", "CMG_WaterPigment(WaterColor,waterUV)", 4),
        ("refractiveColor, 0.12f *", "refractiveColor, 0.035f *", 2),
        (",1.0f-waterHeight);", ",(1.0f-waterHeight)*(1.0f-AG_MaterialAmount()));", 4),
    ):
        if text.count(old) != count:
            raise ValueError(f"Check native sea and lake shaders around {old}")
        text = text.replace(old, new)
    return text


def apply(globe, caesar, output):
    dest = output/"gfx/FX"
    source = globe/"gfx/FX"
    # The native camera, UV scale and chart are stock True Globe on 5632x2048.
    core = (source/"aether_globe.fxh").read_text("utf-8-sig")
    # EU4 1.37.5 starts country selection at 900. Keep the detailed political
    # map through that view, then hand over the surface before bending it.
    core = _once(core, "AG_ZOOM_START = 400.0f", "AG_ZOOM_START = 1200.0f")
    core = _once(core, "AG_ZOOM_END = 1460.0f", "AG_ZOOM_END = 2200.0f")
    core = _once(core, "(vCamPos.y-340.0f)/(AG_ZOOM_START-340.0f)",
                 "(vCamPos.y-1030.0f)/(AG_ZOOM_START-1030.0f)")
    core = _once(core, "return 1.0f-smoothstep(0.12f,0.68f,AG_Amount());",
                 "return 1.0f-AG_MaterialAmount();")
    core = _once(core, "float2 AG_UpperAtlasUV(", "float2 AG_UpperAtlasNormalizedUV(")
    core = _once(core, "return uv;\n}", """return uv;
}
float2 AG_UpperAtlasUV(float2 paddedUV)
{
    return AG_UpperAtlasNormalizedUV(paddedUV / float2(MAP_POW2_X,MAP_POW2_Y));
}""")
    (dest/"aether_globe.fxh").write_text(core, encoding="utf-8")
    materials = (source/"aether_materials.fxh").read_text("latin1")
    # Use the same lighting curve over land and water. Give the player a
    # clear country view and reserve the stronger atmospheric effects for orbit.
    materials = _once(materials, "(vCamPos.y-125.0f)/370.0f", "(vCamPos.y-800.0f)/650.0f")
    materials = _once(materials, "(vCamPos.y-300.0f)/800.0f", "(vCamPos.y-920.0f)/630.0f")
    # Seasonal maps already contain both caps, frozen water and sea colours.
    # Weather and sunlight still use the common latitude and cloud functions.
    materials = _once(materials, _span(materials, "// The water and underwater passes",
                                        "// Use camera scale for weather"), "")
    materials = _once(materials, _span(materials, "float3 AG_OceanAlbedo(",
                                        "float AG_ExteriorChartBlend("),
                      """float AG_SurfaceLatitude(float3 flat)
{
    return AG_AtlasLatitude(flat);
}

""")
    materials = _once(materials, _span(materials, "float3 AG_IcePosition(", "float AG_CloudCoverage("), "")
    materials = _once(materials, _span(materials, "// Keep the original call shape", "float3 AG_Background("), "")
    materials = _once(materials, _span(materials, "float3 AG_Unknown(", "#endif"), "")
    (dest/"aether_materials.fxh").write_text(materials, encoding="latin1")
    ocean = (dest/"aether_ocean.fxh").read_text("latin1")
    ocean = _once(ocean, _span(ocean, "float3 AG_RefinedOceanAlbedo(", "float AG_OceanRoughness("), "")
    ocean = _once(ocean, _span(ocean, "float3 AG_RefinedOceanReflection(", "#endif"), "")
    (dest/"aether_ocean.fxh").write_text(ocean, encoding="latin1")
    # Keep route arrows on the native map. Labels have their own projection.
    for name in ("mapname", "arrow", "pdxmap", "pdxwater", "sky"):
        file = dest/(name+".shader")
        text = file.read_text("latin1")
        if name == "pdxmap":
            text = _map(text, (caesar/"gfx/FX/pdxmap.shader").read_text("latin1"))
        elif name == "pdxwater":
            text = _water(text)
        elif name == "sky":
            # The fallback globe already covers both caps in a single chart.
            # Avoid keeping two sets of cloud and earth directions live on SM3.
            text = _once(text, _span(text, "// Match AG_SurfacePixel", "float3 cloudPosition = "), "")
            text = _once(text, _span(text, "// Clouds and ground share", "float actualLand = "), "")
        elif name == "mapname":
            text = visual_names.patch(text)
        elif name == "arrow":
            marker = "float agRim = lerp("
            text = _once(text, marker, "float agRim = AG_DetailVisibility()*lerp(")
        with file.open("w", encoding="latin1", newline="\n") as f:
            f.write(text)
