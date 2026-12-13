Code
[[
#ifndef AETHER_SCENE020_ORDER
#define AETHER_SCENE020_ORDER
#define AG_SCENE020_INTEGRATES_AURORA 1

// Gather the Moon once, evaluate aurora behind both orbital bodies, then
// depth-sort the compressed Sun and Moon over the Earth or sky color.
float3 AG_CompositeMoon(in sampler2D atlas,float3 color,float3 carrier,float earthDistance)
{
#if !AG_ENABLE_AURORA
    return AG_BaseCompositeMoon(atlas,color,carrier,earthDistance);
#else
    float fade=AG_OrbitalSceneFade();
    float auroraFade=AG_AuroraSceneFade();
    if (fade<=0.0f && auroraFade<=0.0f) return color;
    float3 ray=AG_SafeNormalize(carrier-vCamPos);
    float3 center=AG_Center();
    float radius=AG_Radius();
    float3 sun=AG_SunDirection();
    float sceneTime=AG_AnimationTime();
    float moonDistance=1.0e20f;
    float4 moon=0.0f;
    if (fade>0.0f)
        moon=AG_MoonRay(atlas,vCamPos,ray,center,radius,
            AG_GeographicAxisDirection(0.0f,0.0f),
            AG_GeographicAxisDirection(AG_PI*0.5f,5.0f*AG_DEGREES),
            CMG_SunOffset(radius,sun),1.0f,
            sceneTime+95.0f,600.0f,moonDistance);
    float moonOpacity=0.0f;
    if (moonDistance>0.0f && moonDistance<earthDistance)
        moonOpacity=moon.a*fade;
    color+=auroraFade*AG_AuroraEmission(ray,center,radius,sun,sceneTime,
        earthDistance,moonDistance,moonOpacity);
    return AG_CompositeOrbitalBodies(atlas,color,ray,earthDistance,moon,moonDistance);
#endif
}
#endif
]]
