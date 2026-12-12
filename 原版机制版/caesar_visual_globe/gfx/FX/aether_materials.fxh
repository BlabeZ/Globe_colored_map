Includes = { "aether_texture_compat.fxh" }

# The Azure Atlas: original globe materials, for EU4 1.37.5.
Code
[[
#ifndef AETHER_MATERIALS_FXH
#define AETHER_MATERIALS_FXH
// Visual identity: sapphire depths, jade shelves, pearl clouds and a thin limb.
static const float AG_CLOUD_STRENGTH = 0.64;
static const float AG_ATMOSPHERE_STRENGTH = 0.55;
static const float AG_NIGHT_FLOOR = 0.56;
// 0 = opaque unexplored cloud cover; 1 = terrain only, unknown ownership hidden.
static const float AG_SHOW_UNEXPLORED_GEOGRAPHY = 1.0;

// The water and underwater passes have different texture bindings. Their
// transition endpoint must use no seasonal/province textures at all.
float AG_SurfaceLatitude(float3 flat);
// Use camera scale for weather visibility, independent of the bend amount.
// Clouds persist through the shallow globe stages and leave close play clear.
float AG_CloudZoomVisibility()
{
    if (vCamLookAtDir.y>=-0.001f) return 0.0f;
    float t=saturate((vCamPos.y-125.0f)/370.0f);
    return t*t*t*(t*(6.0f*t-15.0f)+10.0f);
}

// Geographic illumination stays attached to the map while its geometry
// flattens. Restore local gameplay brightness over a wider camera interval.
float AG_MapLightAmount()
{
    if (vCamLookAtDir.y>=-0.001f) return 0.0f;
    float t=saturate((vCamPos.y-300.0f)/800.0f);
    return t*t*t*(t*(6.0f*t-15.0f)+10.0f);
}

float AG_GeographicDaylight(float3 flat)
{
#if AG_ENABLE_DAY_NIGHT
    float phase=frac(AG_AnimationTime()/1200.0f)*(2.0f*AG_PI)+AG_PI;
    float tilt=-18.0f*AG_DEGREES;
    float latitude=clamp(AG_ChartLatitude(flat.z),-0.5f*AG_PI,0.5f*AG_PI);
    float longitude=flat.x*(2.0f*AG_PI/MAP_SIZE_X);
    float solarDot=cos(latitude)*cos(tilt)*cos(longitude-phase)+sin(latitude)*sin(tilt);
    return smoothstep(-0.085f,0.19f,solarDot);
#else
    return 1.0f;
#endif
}

float3 AG_OceanAlbedo(float3 flat)
{
    float latitude=AG_SurfaceLatitude(flat);
    float belt=cos(latitude);
    return float3(0.040f,0.115f,0.177f)+float3(0.006f,0.011f,0.013f)*(belt*belt);
}

float3 AG_NativeOceanTint(float3 original,float3 flat)
{
    float shelf=saturate((original.g-0.09f)*1.8f);
    return AG_OceanAlbedo(flat)+float3(0.018f,0.045f,0.053f)*shelf;
}

// distance: outward native-chart distance, >=0.
// invD: inverse distance from the native crop edge to the physical pole.
// gap: missing geographic latitude, 10 degrees north or 30 degrees south.
float AG_CapLatitudeProgress(float distance, float invD, float gap)
{
    float a = AG_Amount();
    float fullScale = (AG_LATITUDE_NORTH-AG_LATITUDE_SOUTH)
        * AG_DEGREES / MAP_SIZE_Y;
    float q = fullScale * max(distance,0.0f) / gap;
    float t = saturate(max(distance,0.0f) * invD);
    if (t >= 1.0f) return 1.0f;

    // Original C1 rational continuation. At small curvature k=q/t is large,
    // so this approaches the top atlas row far too early over the whole cap.
    float original = q / max(1.0f+q-t,0.000001f);

    // At t=0 the derivative is still k, but only alpha of the geographic gap
    // is spent in the fast boundary shoulder. The rest enters nearer the pole.
    // H1 is alpha*k/(alpha+k), evaluated without constructing huge k or D.
    const float alpha = 0.08f;
    float shoulder = alpha*q / max(alpha+q,0.000001f);
    float shoulderEnd = alpha*fullScale
        / max(alpha*gap*invD+fullScale,0.000001f);
    float delayed = shoulder + (1.0f-shoulderEnd)*t*t*t;

    // Restore exactly the current full-globe chart. Both candidate curves
    // have the same derivative at the crop edge, so this blend remains C1.
    // k is native-edge latitude slope divided by the mean slope needed to
    // reach the actual pole. When k is close to one, delaying the atlas into
    // the last t^3 interval stretches shoreline tips towards the pole.
    float metricRatio=fullScale/max(gap*invD,0.000001f);
    float completion=max(1.0f-smoothstep(2.0f,4.0f,metricRatio),
        smoothstep(0.90f,1.0f,a));
    return saturate(lerp(delayed,original,completion));
}

float AG_SurfaceLatitude(float3 flat)
{
    return AG_AtlasLatitude(flat);
}

float AG_ExteriorChartBlend(float3 flat)
{
    float outside=max(0.0f,max(-flat.z,flat.z-MAP_SIZE_Y));
    return smoothstep(0.0f,32.0f,outside)
        *(1.0f-smoothstep(0.985f,1.0f,AG_Amount()));
}

// x=wrapped geographic u, y=physical latitude in radians. Used by BOTH the
// decorative polar ground/ice and polar weather; never by playable provinces.
float2 AG_PhysicalGlobeCoordinates(float3 normal)
{
    float3 local=AG_ToTangent(normal);
    float origin=AG_ViewLatitude();
    float forward=local.y*cos(origin)-local.z*sin(origin);
    float north=local.y*sin(origin)+local.z*cos(origin);
    float longitude=atan2(local.x,forward);
    float latitude=atan2(north,sqrt(max(local.x*local.x+forward*forward,0.0f)));
    return float2(frac(AG_Focus().x/MAP_SIZE_X+longitude/(2.0f*AG_PI)
        +0.5f/MAP_SIZE_X),latitude);
}

float3 AG_SamplingPosition(float3 flat,float3 normal)
{
    // Land and polar land share one chart and one longitude at every latitude.
    return flat+float3(0.5f,0.0f,0.5f);
}

float3 AG_CloudPosition(float3 flat,float3 normal)
{
    // Cloud features belong to the same geographic point as the terrain.
    // Sphere normals change with curvature and focus, so they cannot anchor UVs.
    // AG_Cloud applies the shared C1 latitude continuation exactly once.
    return AG_SamplingPosition(flat,normal);
}

float3 AG_IcePosition(float3 normal)
{
    // Frozen ocean retains the physical polar chart independently of clouds.
    float3 localNormal = AG_ToTangent(normal);
    float latitude0 = AG_ViewLatitude();
    float forward = localNormal.y*cos(latitude0)-localNormal.z*sin(latitude0);
    float north = localNormal.y*sin(latitude0)+localNormal.z*cos(latitude0);
    float longitude = atan2(localNormal.x,forward);
    float latitude = atan2(north,sqrt(max(localNormal.x*localNormal.x+forward*forward,0.0)));
    return float3(frac(AG_Focus().x/MAP_SIZE_X+longitude/(2.0*AG_PI))*MAP_SIZE_X,
        AG_WATER_LEVEL,(latitude/AG_DEGREES-AG_LATITUDE_SOUTH)*MAP_SIZE_Y/(AG_LATITUDE_NORTH-AG_LATITUDE_SOUTH));
}

float AG_SeaIceCoverage(float3 normal)
{
    float3 localNormal = AG_ToTangent(normal);
    float origin = AG_ViewLatitude();
    float north = localNormal.y*sin(origin)+localNormal.z*cos(origin);
    float physicalLatitude = asin(clamp(north,-1.0,1.0));
    float cold = smoothstep(76.0,84.0,abs(physicalLatitude)/AG_DEGREES);
    // Frozen-ocean detail becomes visible as the orbital globe is completed;
    // it must not turn a still-bending, magnified polar region into a gray disc.
    // Partial curvature compresses the native chart towards the equator.
    // Keep its missing cap oceanic outside the actual physical cold latitudes,
    // then restore the seasonal atlas exactly as the complete globe closes.
    return lerp(cold,1.0,smoothstep(0.93,1.0,AG_Amount()))
        *smoothstep(0.60,0.90,AG_Amount());
}

float AG_PolarCoverage(float3 flat)
{
    // The alpha atlas now distinguishes true land from sea ice. Do not erase
    // Greenland's northern land along the cropped map edge during the bend.
    // Southern polar land still enters gradually to avoid a large early cap.
    if (flat.z >= 0.0) return 1.0;
    float outside = max(0.0,max(-flat.z,flat.z-MAP_SIZE_Y));
    float a = AG_Amount();
    float focusZ = AG_Focus().z;
    float physicalLatitude = AG_ViewLatitude()+a*AG_ChartScale(a)*(flat.z-focusZ);
    float extent = smoothstep(72.0,86.0,abs(physicalLatitude)/AG_DEGREES);
    float exterior = lerp(1.0,extent,smoothstep(0.0,192.0,outside));
    float completion = smoothstep(0.72,1.0,a);
    return lerp(exterior,1.0,completion);
}

float AG_CloudCoverage(float3 flat)
{
    return 1.0;
}

float AG_Cloud(float3 flat, in sampler2D cloudAtlas)
{
    // Camera-uniform early out: the cloud layer is exactly invisible here.
    if (AG_CloudZoomVisibility() <= 0.0f) return 0.0f;
    // Static geographic cloud image, sharing terrain longitude and latitude.
    // Upper RGB stays vanilla; lower RGBA remains the independent globe atlas.
    float latitude = AG_SurfaceLatitude(flat);
    float2 uv = float2(frac(flat.x / MAP_SIZE_X),
        (0.5 - latitude / AG_PI) * 0.5);
    float2 gx = ddx(uv);
    float2 gy = ddy(uv);
    gx.x -= floor(gx.x + 0.5);
    gy.x -= floor(gy.x + 0.5);
    gx *= float2(AG_ATLAS_WIDTH,AG_ATLAS_HEIGHT);
    gy *= float2(AG_ATLAS_WIDTH,AG_ATLAS_HEIGHT);
    float lod = clamp(0.5 * log2(max(1.0,max(dot(gx,gx),dot(gy,gy)))),0.0,AG_ATLAS_MAX_LOD);
    float guard = exp2(ceil(lod)) * 0.5 / AG_ATLAS_HEIGHT;
    uv.y = clamp(uv.y,guard,0.5-guard);
    float density = AG_StorageLod(cloudAtlas,float4(uv,0.0,lod)).a;
    // Fade the weather image at the very poles, where longitude is undefined.
    float poleFade = 1.0-smoothstep(84.0,89.5,abs(latitude)/AG_DEGREES);
    return density * poleFade * AG_CLOUD_STRENGTH * AG_CloudZoomVisibility() * AG_CloudCoverage(flat);
}

float3 AG_SurfaceWithWeather(float3 albedo,float3 normal,float3 hit,float relief,float4 weather,float3 sun)
{
    float cloud=weather.x;
    float a=AG_Amount();
    float exposure=AG_MapLightAmount();
    float daylight=weather.w;
    float diffuse=lerp(saturate(dot(normal,AG_CameraSunDirection())),
        saturate(dot(normal,sun)),AG_DayNightBlend());
    // Match the former peak, but let the existing light direction shape the
    // daylight hemisphere. The unlit night floor and native-map endpoint stay.
    float dayPeak=lerp(1.0f,0.76f+0.46f*diffuse,a);
    float lighting=lerp(1.0f,AG_NIGHT_FLOOR+(dayPeak-AG_NIGHT_FLOOR)*daylight,exposure);
    // A restrained warm terminator; broad daylight stays warm-white.
    float twilight=4.0f*daylight*(1.0f-daylight);
    float3 sunlight=float3(0.13f,0.116f,0.085f)*diffuse
        +float3(0.10f,0.034f,0.006f)*twilight*twilight;
    float3 color=albedo*(lighting+sunlight*a)*relief;
    color*=1.0f-weather.z*exposure;
    float body=smoothstep(0.10f,0.60f,cloud);
    float cloudDay=lerp(1.0f,weather.y,exposure);
    float3 cloudColor=lerp(float3(0.73f,0.79f,0.84f),float3(1.0f,0.995f,0.97f),body)
        *(0.30f+0.70f*cloudDay)*lerp(1.0f,0.86f+0.14f*diffuse,a*daylight);
    color=lerp(color,cloudColor,cloud);
    // A restrained view-facing roll-off supplies curvature under frontal sun.
    // It only shapes lit globe terrain/clouds; night floor and labels stay.
    float side=1.0f-saturate(dot(normal,-vCamLookAtDir));
    color*=1.0f-0.18f*side*side*a*daylight;
#if AG_ENABLE_ATMOSPHERE
    color=AG_AtmosphereSurfaceDay(color,normal,hit,daylight);
#endif
    return saturate(color);
}

float3 AG_SurfaceWithSun(float3 albedo,float3 normal,float3 hit,float relief,float cloud,float3 sun)
{
    float day=AG_Daylight(normal,sun);
    return AG_SurfaceWithWeather(albedo,normal,hit,relief,float4(cloud,day,cloud*0.10f,day),sun);
}

// Keep the original call shape for materials that do not otherwise need the
// sun vector. Large pixel shaders should compute it once and pass it through.
float3 AG_Surface(float3 albedo, float3 normal, float3 hit, float relief, float cloud)
{
    return AG_SurfaceWithSun(albedo, normal, hit, relief, cloud, AG_SunDirection());
}

float3 AG_Background(float3 carrier)
{
    float a = AG_Amount();
    float atmosphereFade = smoothstep(0.0,0.02,a);
    // At the flat endpoint there is no shell. Fade its visible energy as well
    // as its geometry, so a tiny positive curvature cannot light the whole sky.
    if (a <= 0.0) return float3(0.0025,0.0045,0.010);
    float3 ray = normalize(carrier - vCamPos);
    // Dimensionless center-relative coordinates avoid constructing R/a
    // centers billions of units away near the planar endpoint.
    float curvature = a / AG_BaseRadius();
    float3 offset = AG_TangentNormal() + curvature * (vCamPos - AG_Focus());
    float along = max(0.0, -dot(offset, ray));
    float3 closest = offset + ray * along;
    float signedGap = length(closest) - 1.0;
    // An interior ray is not atmosphere. This also prevents chart failures
    // from filling a whole slice of the planet with the maximum halo color.
    float halo = step(0.0, signedGap) * exp(-max(0.0, signedGap) / 0.010);
    float3 haloNormal = closest * rsqrt(max(dot(closest, closest), 0.00000001));
    float daylight = AG_HaloDaylight(haloNormal,AG_SunDirection());
    float3 space=AG_StarfieldFast(ray);
#if AG_ENABLE_ATMOSPHERE
    return AG_AtmosphereBackground(space,carrier,AG_SunDirection());
#else
    return space + float3(0.045, 0.32, 0.56) * halo * daylight * AG_ATMOSPHERE_STRENGTH * atmosphereFade;
#endif
}

float3 AG_UnknownWithSun(float3 flat, float3 normal, float3 hit, in sampler2D cloudNoise, float3 sun)
{
    float cloud = AG_Cloud(AG_CloudPosition(flat,normal), cloudNoise) / max(AG_CLOUD_STRENGTH, 0.001);
    float3 color = lerp(float3(0.035, 0.075, 0.14), float3(0.42, 0.53, 0.66), cloud);
    return AG_SurfaceWithSun(color, normal, hit, 1.0, 0.0, sun);
}

float3 AG_Unknown(float3 flat, float3 normal, float3 hit, in sampler2D cloudNoise)
{
    return AG_UnknownWithSun(flat, normal, hit, cloudNoise, AG_SunDirection());
}
#endif
]]
