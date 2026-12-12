
Code
[[
#ifndef AETHER_OCEAN_020
#define AETHER_OCEAN_020
#ifndef AG_ENABLE_OCEAN
#define AG_ENABLE_OCEAN 1
#endif
#ifndef AG_OCEAN_MICRODETAIL
#define AG_OCEAN_MICRODETAIL 1
#endif

float3 AG_RefinedOceanAlbedo(float3 flat,float3 shelfTint)
{
    float latitude=AG_SurfaceLatitude(flat);
    float shelf=1.0f-smoothstep(60.0f,73.0f,abs(latitude)/AG_DEGREES);
    return AG_OceanAlbedo(flat)+clamp(shelfTint,0.0f,0.12f)*float3(0.25f,0.38f,0.42f)*shelf;
}

float AG_OceanRoughness(float3 flat)
{
#if AG_OCEAN_MICRODETAIL
    float longitude=flat.x*(2.0f*AG_PI/MAP_SIZE_X);
    float latitude=AG_SurfaceLatitude(flat);
    float phase=frac(AG_AnimationTime()/240.0f)*(2.0f*AG_PI);
    float ripple=sin(19.0f*longitude+7.0f*latitude+phase)
        *sin(11.0f*longitude-13.0f*latitude-phase);
    return 0.067f+0.009f*ripple*cos(latitude)*cos(latitude);
#else
    return 0.055f;
#endif
}

float AG_RoughOceanSolar(float3 normal,float3 view,float3 sun,float roughness)
{
    float halfway=saturate(dot(normal,AG_SafeNormalize(view+sun)));
    float fresnel=0.02f+0.98f*pow(1.0f-saturate(dot(view,normal)),5.0f);
    float exponent=clamp(1.0f/max(roughness*roughness,0.002f),140.0f,320.0f);
    // A tighter white core and a faint surrounding reflection footprint.
    float reflection=pow(halfway,exponent)*0.27f
        +pow(halfway,exponent*0.22f)*0.042f;
    return reflection*(0.70f+fresnel*0.30f)*smoothstep(0.0f,0.2f,dot(normal,sun));
}

float3 AG_RefinedOceanReflectionGain(float3 flat,float3 normal,float3 view,float3 sun,float daylight,float waveGain)
{
#if !AG_ENABLE_OCEAN
    return float3(0.92f,0.86f,0.72f)*AG_OceanGlint(normal,view,sun)*AG_Amount();
#else
    float roughness=AG_OceanRoughness(flat);
    float reflection=AG_RoughOceanSolar(normal,view,sun,roughness);
    float blend=AG_DayNightBlend();
    if (blend>0.0f && blend<1.0f)
        reflection=lerp(AG_RoughOceanSolar(normal,view,AG_CameraSunDirection(),roughness),reflection,blend);
    reflection*=waveGain;
    float fresnel=pow(1.0f-saturate(dot(normal,view)),5.0f);
    float3 reflectedSky=float3(0.010f,0.045f,0.070f)*fresnel*daylight;
    return (float3(1.0f,0.965f,0.88f)*reflection+reflectedSky)*AG_Amount();
#endif
}

float3 AG_RefinedOceanReflectionDay(float3 flat,float3 normal,float3 view,float3 sun,float daylight)
{
    float longitude=flat.x*(2.0f*AG_PI/MAP_SIZE_X);
    float latitude=AG_SurfaceLatitude(flat);
    float phase=frac(AG_AnimationTime()/240.0f)*(2.0f*AG_PI);
    float waves=sin(17.0f*longitude+9.0f*latitude+phase)
        *sin(11.0f*longitude-7.0f*latitude-phase);
    return AG_RefinedOceanReflectionGain(flat,normal,view,sun,daylight,0.96f+0.04f*waves);
}

float3 AG_StaticOceanReflection(float3 flat,float3 normal,float3 view,float3 sun)
{
    return AG_RefinedOceanReflectionGain(flat,normal,view,sun,AG_Daylight(normal,sun),1.0f);
}

float3 AG_RefinedOceanReflection(float3 flat,float3 normal,float3 view,float3 sun)
{
    return AG_RefinedOceanReflectionDay(flat,normal,view,sun,AG_Daylight(normal,sun));
}
#endif
]]
