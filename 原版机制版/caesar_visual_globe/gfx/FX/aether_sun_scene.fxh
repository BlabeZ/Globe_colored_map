Code
[[
#ifndef AETHER_SUN_SCENE
#define AETHER_SUN_SCENE

// A compact, deliberately artistic finite-distance Sun. The surface lighting
// keeps using the same geographic direction; only the visible disc is drawn
// at a compressed distance so it remains present in ordinary globe views.
void AG_SunGeometry(float3 earthCenter,float earthRadius,float3 towardSun,
    out float3 sunCenter,out float sunRadius)
{
    float3 direction=AG_SafeNormalize(towardSun);
    // Keep the visible solar body on the same radial vector used by the
    // surface-light model, but put it far enough out to read as a star.
    // The compressed artistic scale remains deliberately non-astronomical.
    sunCenter=earthCenter+direction*(earthRadius*7.5f);
    // A remote stellar disc should not inflate like the nearby lunar body.
    // Bound its angular radius to ~5.5 degrees in the closer orbital view;
    // the far-side radius remains large enough to read above the Moon.
    float cameraDistance=length(sunCenter-vCamPos);
    sunRadius=max(min(earthRadius*0.85f,cameraDistance*0.095f),0.001f);
}

// Exact positive ray/sphere distance. The ray direction must be normalized.
bool AG_SunRaySphereHit(float3 rayOrigin,float3 rayDirection,
    float3 sphereCenter,float sphereRadius,out float hitDistance,
    out float3 hitNormal)
{
    float3 offset=rayOrigin-sphereCenter;
    float b=dot(offset,rayDirection);
    float c=dot(offset,offset)-sphereRadius*sphereRadius;
    float discriminant=b*b-c;
    if (discriminant<0.0f)
    {
        hitDistance=-1.0f;
        hitNormal=float3(0.0f,0.0f,0.0f);
        return false;
    }
    float root=sqrt(max(discriminant,0.0f));
    float nearDistance=-b-root;
    float farDistance=-b+root;
    hitDistance=nearDistance>0.0001f ? nearDistance : farDistance;
    if (hitDistance<=0.0001f)
    {
        hitDistance=-1.0f;
        hitNormal=float3(0.0f,0.0f,0.0f);
        return false;
    }
    hitNormal=AG_SafeNormalize(rayOrigin+rayDirection*hitDistance-sphereCenter);
    return true;
}

// Returns the finite solar disc and a restrained warm-white corona. The
// caller compares hitDistance with Earth and Moon distances before compositing
// so both objects correctly occult the Sun. Halo-only rays use the projected
// center distance for the same ordering test.
float4 AG_SunRay(in sampler2D atlas,float3 rayOrigin,float3 rayDirection,float3 earthCenter,
    float earthRadius,float3 towardSun,out float hitDistance)
{
    hitDistance=-1.0f;
    float3 sunCenter;
    float sunRadius;
    float3 direction=AG_SafeNormalize(towardSun);
    AG_SunGeometry(earthCenter,earthRadius,direction,sunCenter,sunRadius);

    float angularFootprint=0.0f;
#ifdef PIXEL_SHADER
    angularFootprint=max(length(ddx(rayDirection)),length(ddy(rayDirection)));
#endif
    float3 offset=rayOrigin-sunCenter;
    float along=-dot(offset,rayDirection);
    if (along<=0.0001f) return float4(0.0f,0.0f,0.0f,0.0f);
    float3 closest=offset+rayDirection*along;
    float closestSquared=dot(closest,closest);
    float radiusSquared=sunRadius*sunRadius;
    const float haloOuterScale=2.15f;
    float haloOuterSquared=radiusSquared*haloOuterScale*haloOuterScale;
    if (closestSquared>=haloOuterSquared) return float4(0.0f,0.0f,0.0f,0.0f);

    float normalizedEdge=(radiusSquared-closestSquared)/max(radiusSquared,0.000001f);
    float discCoverage=smoothstep(-0.018f,0.006f,normalizedEdge);
    float q=sqrt(max(closestSquared/radiusSquared,0.0f));
    float outside=max(q-1.0f,0.0f);
    // Soft compact white inner corona plus a fainter amber outer falloff.
    // Filaments are original low-frequency fields fixed to the solar frame.
    float3 coronaCoord=closest/max(sunRadius,0.001f);
    float filament=0.90f+0.10f*sin(dot(coronaCoord,float3(9.1f,4.7f,6.3f)))
        *sin(dot(coronaCoord,float3(-5.3f,8.1f,3.7f)));
    float haloCoverage=1.0f-smoothstep(1.65f,haloOuterScale,q);
    float haloAlpha=(0.20f*exp2(-outside*8.0f)
        +0.045f*exp2(-outside*3.2f)*filament)*haloCoverage;
    float3 hitNormal;
    float sphereDistance;
    bool sphereHit=AG_SunRaySphereHit(rayOrigin,rayDirection,sunCenter,
        sunRadius,sphereDistance,hitNormal);
    if (sphereHit) hitDistance=sphereDistance;
    else if (haloAlpha>0.0f) hitDistance=along;

    float viewFacing=sphereHit ? saturate(dot(hitNormal,-rayDirection)) : 0.0f;
    float3 haloColor=lerp(float3(1.0f,0.93f,0.79f),float3(1.0f,0.72f,0.40f),saturate(outside));
    float3 discColor=CMG_Photosphere(atlas,hitNormal,angularFootprint*along/sunRadius,viewFacing);
    float3 color=lerp(haloColor,discColor,discCoverage);
    return float4(color,max(discCoverage,haloAlpha));
}

#endif
]]
