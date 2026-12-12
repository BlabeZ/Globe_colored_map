"""Filter live political colours on the corrected atlas, without interpolating IDs."""

NEIGHBOUR = """
#ifdef COLOR_SHADER
// A lookup in the packed atlas must hit a single province, even on a
// border. Filter the resulting live colours, never the packed addresses.
float4 CMG_Adjacent(float2 p, float3 owner, float weight)
{
    float2 uv=p/float2(5632,2048);
    float4 adjacent=CMG_Province(float2(frac(uv.x),saturate(uv.y)));
    float2 nativeUV=(adjacent.xy+0.5f)/float2(MAP_SIZE_X,MAP_SIZE_Y);
    float4 fog=GetFoWColor(float3(adjacent.x,0,adjacent.y),FoWTexture);
    float4 other=GetProvinceColor(nativeUV,IndirectionMap,ProvinceColorMap,ProvinceColorMapSize,0);
    // Unknown areas and water must contribute neither colour nor outlines.
    weight*=adjacent.w*(1.0f-GetTI(fog));
    float3 delta=other.rgb-owner;
    float edge=smoothstep(0.0002f,0.005f,dot(delta,delta));
    return float4(delta,edge)*weight;
}

float4 CMG_Border(float2 chart, float3 owner)
{
    // Derivatives estimate only the continuous pixel footprint. Reading an
    // ID gradient instead misses every transition between 2x2 raster quads.
    float2 size=float2(5632,2048);
    float2 dx=ddx(chart),dy=ddy(chart);
    dx.x-=floor(dx.x+0.5f);
    dy.x-=floor(dy.x+0.5f);
    float2 width=clamp(sqrt(dx*dx+dy*dy)*size,0.75f,4.0f);
    float2 pos=chart*size;
    float2 origin=floor(pos)+0.5f;
    float2 radius=max(1.0f,floor(width+0.5f));
    float2 nearWeight=saturate(1.0f-(radius*0.5f+pos-origin)/width);
    float2 farWeight =saturate(1.0f-(radius*0.5f+origin-pos)/width);
    float4 total=CMG_Adjacent(origin-float2(radius.x,0),owner,nearWeight.x);
    total+=CMG_Adjacent(origin+float2(radius.x,0),owner,farWeight.x);
    total+=CMG_Adjacent(origin-float2(0,radius.y),owner,nearWeight.y);
    total+=CMG_Adjacent(origin+float2(0,radius.y),owner,farWeight.y);
    float3 fill=owner+total.rgb*(0.42f/max(1.0f,total.a));
    return float4(fill,saturate(total.a));
}
#endif

"""

# Replace the whole v0.2 political pass in one operation. All lookups must
# follow the same vanilla province, including sea zones and fog of war.
POLITICAL = """    #ifdef COLOR_SHADER
        float3 slate = luma*float3(0.90f,0.98f,1.06f);
        color = lerp(color,slate,0.36f*(1.0f-land)*(1.0f-frozen));
    #endif
    float cloudStrength = 1.0;
    float4 source = CMG_Province(chart);
    float2 mapUV = (source.xy+0.5f)/float2(MAP_SIZE_X,MAP_SIZE_Y);
    float3 original = float3(source.x,flat.y,source.y);
    float4 fow = GetFoWColor(original,FoWTexture);
    float ti = lerp(1.0f,GetTI(fow),source.z);
    #ifdef COLOR_SHADER
        float4 province = GetProvinceColor(mapUV,IndirectionMap,ProvinceColorMap,ProvinceColorMapSize,0);
        #ifdef TERRAIN_SHADER
            float political = step(0.82,province.a);
        #else
            float political = 1.0;
        #endif
        float knownLand = (1.0f-ti)*land*source.w;
        float4 filtered = CMG_Border(chart,province.rgb);
        float3 ink = CaesarPoliticalColor(color,filtered.rgb,filtered.a*0.44f)*1.11f;
        ink *= 1.0f-0.49f*filtered.a;
        color = lerp(color,ink,political*knownLand);
        float4 region = GetProvinceColor(mapUV,IndirectionMap,ProvinceColorMap,ProvinceColorMapSize,1);
        float stripe = tex2D(OccupationMask,flat.xz/11.0f).a;
        color = lerp(color,region.rgb,saturate(stripe*region.a)*knownLand);
        float regionMix = saturate(region.a)*(1.0-ti)*(1.0-land)*(1.0-frozen)*source.z*AG_Amount();
        color = lerp(color,region.rgb,regionMix*0.05f);
        cloudStrength = 1.0-political*0.48*knownLand;
    #endif
    float visibility = lerp(GetFoW(original,fow,FoWDiffuse),1.0f,ti*AG_SHOW_UNEXPLORED_GEOGRAPHY);
    visibility = lerp(1.0f,visibility,source.z);
"""
