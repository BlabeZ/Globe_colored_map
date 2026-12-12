"""Draw the corrected globe while EU4 always simulates the unmodified vanilla map."""
from caesar_style import _once, _span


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


def _map(text, style):
    sig = "float4 AG_SurfacePixel(float3 flat, float3 normal, float3 hit,float3 nativeRGB,float nativeWeight)"
    text = _once(text, sig, HELPERS + sig)
    bed = _span(text, "float latitude = AG_ChartLatitude(Input.prepos.z);", "\n\t\t}")
    text = _once(text, bed, _span(style, "float3 normal = normalize( tex2D( HeightNormal,Input.uv2", "\n\t\t}"))
    # Use one geographic coordinate for surface, coverage and political lookup.
    text = _once(text, _span(text, "    float atlasV = clamp(", "    float2 gradX = ddx(atlasUV);"),
                 """    float2 chart = CMG_Chart(samplingPosition,latitude);
    latitude = (0.5f-chart.y)*AG_PI;
    float2 atlasUV = float2(chart.x,0.5f+chart.y*0.5f);
""")
    # The atlas already covers the poles. Extra derivative taps push the
    # DX9 colour shader above its temporary register limit on some compilers.
    text = _once(text, _span(text, "    float2 gradX = ddx(atlasUV);", "    float4 surface = lerp("), "")
    text = _once(text, _span(text, "    // Approximate anisotropic longitude", "    // RGB is precomposed"), "")
    text = _once(text, _span(text, "    float inside = step(0.0,flat.z)", "        float materialContour=1.0f;"),
                 """    float4 source = CMG_Province(chart);
    // Runtime indirection, primary/secondary colour and unknown-territory
    // data must all refer to the same vanilla pixel. No ownership is baked in.
    float2 mapUV = (source.xy+0.5f)/float2(MAP_SIZE_X,MAP_SIZE_Y);
    float3 original = float3(source.x,flat.y,source.y);
    float4 fow = GetFoWColor(original,FoWTexture);
    ti = lerp(1.0f,GetTI(fow),source.z);
    float boundaryBlend = source.z;
    {
""")
    text = _once(text, _span(text, "            float4 province = AG_GetProvinceColorSampled(mapUV,",
                             "            #ifdef TERRAIN_SHADER"),
                 """            float4 province = GetProvinceColor(mapUV,IndirectionMap,ProvinceColorMap,ProvinceColorMapSize,0);
""")
    text = _once(text, "float knownLand = (1.0-ti)*land*boundaryBlend;",
                 "float knownLand = (1.0f-ti)*land*source.w;")
    text = _once(text, "float3 knownOwner=province.rgb*(1.0-ti);",
                 "float3 knownOwner=province.rgb*(1.0-ti)*source.w;")
    # Don't reuse native position-based lighting or blend shifted land twice.
    text = _once(text, _span(text, "        // Blend the two materials first", "    // The coastline comes"),
                 """        color*=materialContour;
        visibility = lerp(GetFoW(original,fow,FoWDiffuse),1.0f,ti*AG_SHOW_UNEXPLORED_GEOGRAPHY);
        visibility = lerp(1.0f,visibility,source.z);
    }
""")
    # New material handoff includes corrected shorelines, not a translucent
    # overlay on top of the original continent.
    return text


def apply(globe, caesar, output):
    dest = output/"gfx/FX"
    source = globe/"gfx/FX"
    # The native camera, UV scale and chart are stock True Globe on 5632x2048.
    core = (source/"aether_globe.fxh").read_text("utf-8-sig")
    core = _once(core, "AG_ZOOM_START = 400.0f", "AG_ZOOM_START = 620.0f")
    core = _once(core, "AG_ZOOM_END = 1460.0f", "AG_ZOOM_END = 1800.0f")
    core = _once(core, "(vCamPos.y-340.0f)/(AG_ZOOM_START-340.0f)",
                 "(vCamPos.y-510.0f)/(AG_ZOOM_START-510.0f)")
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
    materials = _once(materials, _span(materials, "float AG_SurfaceLatitude(float3 flat)\n{",
                                        "float AG_ExteriorChartBlend("),
                      """float AG_SurfaceLatitude(float3 flat)
{
    return AG_AtlasLatitude(flat);
}

""")
    (dest/"aether_materials.fxh").write_text(materials, encoding="latin1")
    # Names, route arrows and unit meshes use vanilla vertex coordinates.
    # Fade those with native gameplay detail before the new geography appears.
    for name in ("mapname", "arrow", "pdxmap", "sky"):
        file = dest/(name+".shader")
        text = file.read_text("latin1")
        if name == "pdxmap":
            text = _map(text, (caesar/"gfx/FX/pdxmap.shader").read_text("latin1"))
        elif name == "sky":
            # The fallback globe already covers both caps in a single chart.
            # Avoid keeping two sets of cloud and earth directions live on SM3.
            text = _once(text, _span(text, "// Match AG_SurfacePixel", "float3 cloudPosition = "), "")
            text = _once(text, _span(text, "// Clouds and ground share", "float actualLand = "), "")
        else:
            marker = "float agRim = lerp("
            text = _once(text, marker, "float agRim = AG_DetailVisibility()*lerp(")
        with file.open("w", encoding="latin1", newline="\n") as f:
            f.write(text)
