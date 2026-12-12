Includes = { "aether_texture_compat.fxh" }

Code
[[
#ifndef AETHER_WEATHER_020
#define AETHER_WEATHER_020
#ifndef AG_ENABLE_WEATHER
#define AG_ENABLE_WEATHER 1
#endif
#ifndef AG_CLOUD_SHADOW_LOD_BIAS
#define AG_CLOUD_SHADOW_LOD_BIAS 2.0f
#endif

// Geographic longitude and latitude plus the visual clock are the only inputs.
// One wrapped drift, with a small smooth local warp, has no phase reset blend.
void AG_CloudGeographicCoordinates(float longitude,float latitude,float sceneTime,out float2 uv0,out float2 uv1,
    out float weight,out float modulation)
{
    float drift=frac(sceneTime/1440.0f)*(2.0f*AG_PI);
    float localPhase=frac(sceneTime/600.0f)*(2.0f*AG_PI);
    float lambda=longitude-drift;
    float polar=cos(latitude);polar*=polar;
    float warp=0.018f*polar*sin(3.0f*lambda+2.0f*latitude+localPhase);
    uv0=float2(frac((lambda+warp)/(2.0f*AG_PI)),0.25f-latitude/(2.0f*AG_PI));
    uv1=uv0;
    weight=1.0f;
    modulation=1.0f+0.05f*polar*sin(frac(sceneTime/900.0f)*(2.0f*AG_PI)+2.0f*lambda);
}

void AG_CloudCoordinates(float3 flat,float sceneTime,out float2 uv0,out float2 uv1,
    out float weight,out float modulation)
{
    AG_CloudGeographicCoordinates(frac(flat.x/MAP_SIZE_X)*(2.0f*AG_PI),
        AG_SurfaceLatitude(flat),sceneTime,uv0,uv1,weight,modulation);
}


#ifdef PIXEL_SHADER
float AG_WeatherDensity(float3 flat,in sampler2D atlas,float sceneTime,float lod)
{
    float2 uv,unused;float weight,modulation;
    AG_CloudCoordinates(flat,sceneTime,uv,unused,weight,modulation);
    float guard=exp2(ceil(lod))*0.5f/AG_ATLAS_HEIGHT;
    uv.y=clamp(uv.y,guard,0.5f-guard);
    return saturate(AG_StorageLod(atlas,float4(uv,0,lod)).a*modulation);
}

// x coverage, y cloud-top light, z bounded surface shadow, w surface daylight.
// One alpha read on playable ground; an extra read only in the missing
// polar extension blends the same physical chart as the ground. World derivatives
// give a soft relief and short shadow without another shell or displaced UV.
float4 AG_WeatherAtTime(float3 flat,float3 normal,float3 hit,float3 sun,
    in sampler2D atlas,float sceneTime)
{
#if !AG_ENABLE_WEATHER
    float cloud=AG_Cloud(flat,atlas);
    float day=AG_Daylight(normal,sun);
    return float4(cloud,day,cloud*0.10f,day);
#else
    if (AG_CloudZoomVisibility()<=0.0f)
        return float4(0,0,0,AG_Daylight(normal,sun));
    float2 uv,unused;float weight,modulation;
    AG_CloudCoordinates(flat,sceneTime,uv,unused,weight,modulation);
    float2 dx=ddx(uv),dy=ddy(uv);
    dx.x-=floor(dx.x+0.5f);dy.x-=floor(dy.x+0.5f);
    float2 mx=dx*float2(AG_ATLAS_WIDTH,AG_ATLAS_HEIGHT),my=dy*float2(AG_ATLAS_WIDTH,AG_ATLAS_HEIGHT);
    float lod=clamp(0.5f*log2(max(1.0f,max(dot(mx,mx),dot(my,my)))),0.0f,AG_ATLAS_MAX_LOD);
    float guard=exp2(ceil(lod))*0.5f/AG_ATLAS_HEIGHT;
    uv.y=clamp(uv.y,guard,0.5f-guard);
    float density=saturate(AG_StorageLod(atlas,float4(uv,0,lod)).a*modulation);
    float latitude=AG_SurfaceLatitude(flat);
    // The caller's flat is already offset by half a native world pixel.
    // Recover raw crop ownership, matching the ground chart exactly.
    float poleBlend=AG_ExteriorChartBlend(flat-float3(0.5f,0,0.5f));
    [branch] if (poleBlend>0.0f)
    {
        float2 geo=AG_PhysicalGlobeCoordinates(normal);
        float2 pu,pUnused;float pWeight,pModulation;
        AG_CloudGeographicCoordinates(geo.x*(2.0f*AG_PI),latitude,sceneTime,
            pu,pUnused,pWeight,pModulation);
        pu.y=clamp(pu.y,guard,0.5f-guard);
        float polarDensity=saturate(AG_StorageLod(atlas,float4(pu,0,lod)).a*pModulation);
        density=lerp(density,polarDensity,poleBlend);
        // Ground and clouds keep the identical geographic C1 latitude.
    }
    // Derivatives are taken after the explicit-LOD branch has reconverged.
    float2 gradient=float2(ddx(density),ddy(density));
    float3 px=ddx(hit),py=ddy(hit);
    float fade=(1.0f-smoothstep(84.0f,89.5f,abs(latitude)/AG_DEGREES))
        *AG_CloudZoomVisibility();
    float coverage=density*AG_CLOUD_STRENGTH*fade;
    float baseDay=AG_Daylight(normal,sun);
    float shadowBlend=AG_DayNightBlend();
    if (baseDay<=0.0001f)
        return float4(coverage,0.0f,coverage*0.10f*(1.0f-shadowBlend),baseDay);
    float3 rx=cross(py,normal),ry=cross(normal,px);
    float det=dot(px,rx);
    float inverse=det/(det*det+0.000001f);
    float2 solarGradient=float2(dot(rx,sun),dot(ry,sun))*inverse;
    float slope=dot(gradient,solarGradient);
    if (shadowBlend>0.0f && shadowBlend<1.0f)
    {
        float3 fixed=AG_CameraSunDirection();
        float2 fixedGradient=float2(dot(rx,fixed),dot(ry,fixed))*inverse;
        slope=lerp(dot(gradient,fixedGradient),slope,shadowBlend);
    }
    float cloudDay=saturate(baseDay*(1.0f-clamp(slope*1.6f,-0.22f,0.22f)*0.55f));
    float delta=clamp(dot(gradient,solarGradient)*3.0f/max(0.30f,dot(normal,sun)),-0.25f,0.25f);
    float shadow=saturate(density+delta*exp2(-0.25f*AG_CLOUD_SHADOW_LOD_BIAS));
    return float4(coverage,cloudDay,lerp(coverage*0.10f,
        min(0.15f,shadow*0.15f*fade*baseDay),shadowBlend),baseDay);
#endif
}

float4 AG_Weather(float3 flat,float3 normal,float3 hit,float3 sun,in sampler2D atlas)
{
    return AG_WeatherAtTime(flat,normal,hit,sun,atlas,AG_AnimationTime());
}
#endif
#endif
]]
