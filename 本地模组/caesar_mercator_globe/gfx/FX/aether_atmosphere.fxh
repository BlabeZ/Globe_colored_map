# 0.2.0 analytic atmosphere layer for Aether Globe.
# Include after aether_globe.fxh and aether_materials.fxh. The caller replaces
# the legacy material rim and legacy background halo to avoid double layering.
Code
[[
#ifndef AETHER_ATMOSPHERE_FXH
#define AETHER_ATMOSPHERE_FXH

#ifndef AG_ENABLE_ATMOSPHERE
#define AG_ENABLE_ATMOSPHERE 1
#endif

// Keep the shell thin in normalized curvature coordinates. The surface path
// grows toward the limb; the background path approximates a tangent traverse
// through the same shell. These are dimensionless constants, independent of
// map units and zoom.
static const float AG_ATMOSPHERE_SHELL_DEPTH = 0.010f;
static const float AG_ATMOSPHERE_TANGENT_PATH = 0.260f;
static const float AG_ATMOSPHERE_EXTINCTION = 1.10f;
static const float AG_ATMOSPHERE_INV_LN2 = 1.442695f;
static const float AG_ATMOSPHERE_INV_SHELL = 144.2695f;

float AG_AtmosphereZoomFade()
{
#if AG_ENABLE_ATMOSPHERE
    // The atmosphere vanishes smoothly as the view approaches the flat map.
    // This also ensures an exact zero contribution at a == 0.
    return smoothstep(0.04f, 0.32f, AG_Amount())*AG_OrbitalAppearanceAmount();
#else
    return 0.0f;
#endif
}

float3 AG_AtmosphereScatterDay(float day)
{
    float twilight = saturate(4.0f * day * (1.0f - day));
    twilight=twilight*twilight*(3.0f-2.0f*twilight);
    float3 nightScatter = float3(0.035f, 0.075f, 0.145f);
    float3 dayScatter = float3(0.095f, 0.32f, 0.72f);
    float3 dawnScatter = float3(0.95f, 0.31f, 0.055f);
    float3 scatter = lerp(nightScatter, dayScatter, day);
    return lerp(scatter, dawnScatter, twilight * 0.54f);
}

float3 AG_AtmosphereScatterColor(float3 normal, float3 sun)
{
    return AG_AtmosphereScatterDay(AG_Daylight(normal, sun));
}

float AG_AtmosphereOpacity(float pathLength)
{
    return 1.0f - exp2(-AG_ATMOSPHERE_EXTINCTION * AG_ATMOSPHERE_INV_LN2
                        * max(pathLength, 0.0f));
}

float3 AG_AtmosphereSurfaceDay(float3 color, float3 normal, float3 hit, float day)
{
#if AG_ENABLE_ATMOSPHERE
    float fade = AG_AtmosphereZoomFade();
    if (fade <= 0.0f) return color;

    float3 view = AG_SafeNormalize(vCamPos - hit);
    float facing = saturate(dot(normal, view));
    // A short vertical path becomes longer near the visible limb. The cap
    // avoids a bright ring from grazing-angle precision noise.
    float path = min(0.16f, AG_ATMOSPHERE_SHELL_DEPTH / max(facing, 0.075f));
    float opacity = AG_AtmosphereOpacity(path) * fade;
    float limb = smoothstep(0.58f,0.93f,1.0f-facing);
    opacity = saturate(opacity*0.16f + limb*limb*0.24f*fade);
    float3 scatter = AG_AtmosphereScatterDay(day);
    scatter=lerp(scatter,float3(0.09f,0.36f,0.72f),limb*0.22f);
    // A small blue lift only in the outermost ~7 degrees of the silhouette.
    float edge=1.0f-smoothstep(0.025f,0.13f,facing);
    float3 edgeLight=float3(0.004f,0.020f,0.050f)*edge*fade*(0.40f+0.60f*day);
    return color * (1.0f - opacity) + scatter * opacity + edgeLight;
#else
    return color;
#endif
}

float3 AG_AtmosphereSurface(float3 color, float3 normal, float3 hit, float3 sun)
{
    return AG_AtmosphereSurfaceDay(color, normal, hit, AG_Daylight(normal, sun));
}

float3 AG_AtmosphereBackground(float3 color, float3 carrier, float3 sun)
{
#if AG_ENABLE_ATMOSPHERE
    float a = AG_Amount();
    float fade = AG_AtmosphereZoomFade();
    if (a <= 0.0f || fade <= 0.0f) return color;

    // Work in unit-radius curvature coordinates. This stays finite as the
    // globe flattens and matches the carrier geometry used by AG_Background.
    float curvature = a / max(AG_BaseRadius(), 0.00001f);
    float3 offset = AG_TangentNormal() + curvature * (vCamPos - AG_Focus());
    float3 ray = AG_SafeNormalize(carrier - vCamPos);
    float along = max(0.0f, -dot(offset, ray));
    if (along<=0.0f) return color;
    float3 closest = offset + ray * along;
    float signedGap = length(closest) - 1.0f;
    if (signedGap < 0.0f) return color;

    float3 shellNormal = AG_SafeNormalize(closest);
    float shellDensity = exp2(-signedGap * AG_ATMOSPHERE_INV_SHELL);
    // Tangent paths cross more of the same thin shell than radial paths.
    float path = AG_ATMOSPHERE_TANGENT_PATH * shellDensity;
    float opacity = AG_AtmosphereOpacity(path) * fade;
    float3 scatter = AG_AtmosphereScatterColor(shellNormal, sun);
    float rimCore=exp(-signedGap*128.0f);
    scatter*=1.0f+0.18f*rimCore;
    opacity=saturate(opacity*0.82f);
    // Matching narrow exterior blue core; no wider haze over land or labels.
    float edge=exp2(-signedGap*480.0f)*fade;
    float day=AG_Daylight(shellNormal,sun);
    float3 edgeLight=float3(0.003f,0.015f,0.035f)*edge*(0.40f+0.60f*day);
    return color * (1.0f - opacity) + scatter * opacity + edgeLight;
#else
    return color;
#endif
}

#endif
]]
